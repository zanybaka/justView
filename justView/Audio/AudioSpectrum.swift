import AVFoundation
import Accelerate
import MediaToolbox

enum AudioMotion: String, CaseIterable {
    case still = "Still"
    case live = "Live spectrum"
    case ambient = "Ambient"
}

/// Preserve AVPlayer's audio buffers. Only copy PCM to a bounded ring. The audio
/// callback never waits for a redraw, performs an FFT, or allocates a new array.
final class AudioSpectrum: @unchecked Sendable {
    private static let size = 2048
    private static let capacity = 1 << 17
    private static let mask = capacity - 1
    private let lock = NSLock()
    private var pcm = [SIMD2<Float>](repeating: .zero, count: capacity)
    private var stamps = [Int](repeating: -1, count: capacity)
    private var rate: Double = 0
    private var format = AudioStreamBasicDescription()
    private let window = vDSP.window(
        ofType: Float.self, usingSequence: .hanningDenormalized,
        count: size, isHalfWindow: false)
    private let fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))

    deinit { if let fft { vDSP_destroy_fftsetup(fft) } }

    func mix(track: AVAssetTrack) -> AVAudioMix? {
        let handle = Unmanaged.passRetained(self)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: handle.toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in
                Unmanaged<AudioSpectrum>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, description in
                let spectrum = Unmanaged<AudioSpectrum>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue()
                spectrum.format = description.pointee
            }, unprepare: nil,
            process: { tap, frames, _, buffers, output, flags in
                var time = CMTimeRange.invalid
                let result = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flags, &time, output)
                guard result == noErr else {
                    output.pointee = 0
                    return
                }
                let spectrum = Unmanaged<AudioSpectrum>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue()
                spectrum.capture(buffers, frames: output.pointee, start: time.start.seconds)
            })
        var tap: MTAudioProcessingTap?
        guard
            MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
                == noErr,
            let tap
        else {
            handle.release()
            return nil
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }

    private func capture(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, start: Double) {
        let hz = format.mSampleRate
        guard frames > 0, hz > 0, start.isFinite, abs(start * hz) < 1e16,
            format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
            lock.try()
        else { return }
        defer { lock.unlock() }
        rate = hz
        let base = Int((start * hz).rounded())
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        guard !buffers.isEmpty else { return }
        let first = buffers[0]
        let stride = max(1, Int(first.mNumberChannels))
        guard let left = first.mData?.assumingMemoryBound(to: Float.self),
            frames * stride * 4 <= Int(first.mDataByteSize)
        else { return }
        let right =
            buffers.count > 1 && Int(buffers[1].mDataByteSize) >= frames * 4
            ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
        for i in 0..<frames {
            let slot = (base + i) & Self.mask
            let l = left[i * stride]
            let r = right?[i] ?? (stride > 1 ? left[i * stride + 1] : l)
            pcm[slot] = SIMD2(l, r)
            stamps[slot] = base + i
        }
    }

    /// The tap can run ahead. End the FFT window at the displayed media time.
    func bands(at seconds: Double) -> [CGFloat]? {
        var real = [Float](repeating: 0, count: Self.size)
        var imag = [Float](repeating: 0, count: Self.size)
        lock.lock()
        let hz = rate
        guard hz > 0, seconds.isFinite, abs(hz * seconds) < 1e16 else {
            lock.unlock()
            return nil
        }
        let base = Int(seconds * hz) - Self.size
        var filled = 0
        for i in real.indices {
            let slot = (base + i) & Self.mask
            if stamps[slot] == base + i {
                real[i] = pcm[slot].x
                imag[i] = pcm[slot].y
                filled += 1
            }
        }
        lock.unlock()
        guard filled > Self.size / 3, let fft else { return nil }
        // Pack left and right into one complex transform. Averaging the power
        // of opposite bins cancels cross terms, including for anti-phase stereo.
        vDSP.multiply(real, window, result: &real)
        vDSP.multiply(imag, window, result: &imag)
        real.withUnsafeMutableBufferPointer { a in
            imag.withUnsafeMutableBufferPointer { b in
                var split = DSPSplitComplex(realp: a.baseAddress!, imagp: b.baseAddress!)
                vDSP_fft_zip(fft, &split, 1, 11, FFTDirection(FFT_FORWARD))
            }
        }
        let top = min(16000, hz / 2)
        func bin(_ i: Int) -> Int {
            min(Self.size / 2 - 1, max(1, Int(45 * pow(top / 45, Double(i) / 48) * Double(Self.size) / hz)))
        }
        return (0..<48).map { i in
            let first = bin(i)
            var peak: Float = 0
            for j in first..<max(first + 1, bin(i + 1)) {
                let k = Self.size - j
                let positive = real[j] * real[j] + imag[j] * imag[j]
                let negative = real[k] * real[k] + imag[k] * imag[k]
                peak = max(peak, (positive + negative) * 0.25)
            }
            let db = 10 * log10(max(1e-12, peak / (512 * 512)))
            return CGFloat(max(0, min(1, (db + 64) / 64)))
        }
    }
}
