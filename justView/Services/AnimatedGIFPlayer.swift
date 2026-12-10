import AppKit
import ImageIO

/// Thread-confined ImageIO session — one `CGImageSource` per GIF, decoded on a serial queue.
private final class GIFDecodeSession: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.zanybaka.justView.gif-decode", qos: .userInitiated)
    private var source: CGImageSource?
    private(set) var frameCount = 0
    private var generation = 0

    func frameDelay(index: Int) -> TimeInterval {
        queue.sync {
            let props = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, index, nil) as? [CFString: Any] }
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            return AnimatedGIFPlayer.delay(
                unclamped: gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double,
                clamped: gif?[kCGImagePropertyGIFDelayTime] as? Double
            )
        }
    }

    func prepare(url: URL, maxFrames: Int, maxFramePixels: Int) -> CGImage? {
        queue.sync {
            generation += 1
            source = nil
            frameCount = 0
            let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let src = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary) else {
                return nil
            }
            let total = CGImageSourceGetCount(src)
            guard total > 0, let first = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                return nil
            }
            if first.width * first.height > maxFramePixels {
                frameCount = 1
            } else {
                frameCount = min(total, maxFrames)
            }
            if frameCount > 1 {
                source = src
            }
            return first
        }
    }

    func decodeFrame(index: Int, generation: Int, maxFramePixels: Int) -> CGImage? {
        queue.sync {
            guard generation == self.generation, let source else { return nil }
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
                  image.width * image.height <= maxFramePixels
            else { return nil }
            return image
        }
    }

    func invalidate() {
        queue.sync {
            generation += 1
            source = nil
            frameCount = 0
        }
    }

    var playbackGeneration: Int {
        queue.sync { generation }
    }
}

@MainActor
final class AnimatedGIFPlayer {
    private static let maxFrames = 60
    private static let maxFramePixels = 16_777_216

    private let session = GIFDecodeSession()
    private var frameCount = 0
    private var frameIndex = 0
    private var playbackGeneration = 0
    private weak var layer: CALayer?
    private var isPlaying = false
    /// Bumped on every start so a timer from before a pause cannot run a second loop.
    private var run = 0

    /// Seconds a frame stays on screen. Missing or near-zero delays play at 10 fps, as browsers do.
    nonisolated static func delay(unclamped: Double?, clamped: Double?) -> TimeInterval {
        let value = unclamped.flatMap { $0 > 0 ? $0 : nil } ?? clamped ?? 0
        return value < 0.02 ? 0.1 : value
    }

    func loadFirstFrame(url: URL) -> CGImage? {
        stop()
        guard let frame = session.prepare(
            url: url,
            maxFrames: Self.maxFrames,
            maxFramePixels: Self.maxFramePixels
        ) else {
            return nil
        }
        playbackGeneration = session.playbackGeneration
        frameCount = session.frameCount
        frameIndex = 0
        return frame
    }

    func attach(to layer: CALayer) {
        self.layer = layer
    }

    func start() {
        guard frameCount > 1, !isPlaying else { return }
        isPlaying = true
        run += 1
        scheduleNextFrame()
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        session.invalidate()
        playbackGeneration = session.playbackGeneration
        frameCount = 0
        isPlaying = false
    }

    private func scheduleNextFrame() {
        guard isPlaying else { return }
        let generation = playbackGeneration
        let currentRun = run
        DispatchQueue.main.asyncAfter(deadline: .now() + session.frameDelay(index: frameIndex)) { [weak self] in
            guard let self, self.isPlaying, currentRun == self.run, generation == self.playbackGeneration else { return }
            let nextIndex = (self.frameIndex + 1) % self.frameCount
            self.decodeFrame(index: nextIndex, generation: generation, run: currentRun)
        }
    }

    private func decodeFrame(index: Int, generation: Int, run: Int) {
        let maxPixels = Self.maxFramePixels
        DispatchQueue.global(qos: .userInitiated).async { [weak self, session] in
            let image = session.decodeFrame(
                index: index,
                generation: generation,
                maxFramePixels: maxPixels
            )
            DispatchQueue.main.async {
                guard let self, let image, self.isPlaying, run == self.run,
                      generation == self.playbackGeneration
                else { return }
                self.frameIndex = index
                self.layer?.contents = image
                self.scheduleNextFrame()
            }
        }
    }
}
