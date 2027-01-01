import AVFoundation

/// A still overview of the recording. Sample one window per bar on the generic
/// executor. Long files cost at most 90 reads and playback never drives a second decoder.
enum AudioSignal {
    static func overview(_ url: URL) async -> [CGFloat] {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
        let length = file.length
        let format = file.processingFormat
        let count = 90
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096),
            let channels = buffer.floatChannelData, format.channelCount > 0
        else { return [] }
        var values = [CGFloat]()
        for index in 0..<count {
            guard !Task.isCancelled else { return [] }
            let start = length * Int64(index) / Int64(count)
            let end = length * Int64(index + 1) / Int64(count)
            let frames = min(Int64(buffer.frameCapacity), max(1, end - start))
            let position = start + max(0, end - start - frames) / 2
            if file.framePosition != position { file.framePosition = position }
            do {
                try file.read(into: buffer, frameCount: AVAudioFrameCount(frames))
            } catch { return [] }
            var energy = 0.0
            for channel in 0..<Int(format.channelCount) {
                for frame in 0..<Int(buffer.frameLength) {
                    let sample = Double(channels[channel][frame])
                    energy += sample * sample
                }
            }
            let samples = max(1, Int(buffer.frameLength) * Int(format.channelCount))
            values.append(energy.isFinite ? CGFloat(sqrt(energy / Double(samples))) : 0)
        }
        let peak = max(values.max() ?? 0, 0.00001)
        return values.map { $0 / peak }
    }
}
