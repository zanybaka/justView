import AVFoundation
import AppKit
import ImageIO

struct AudioTags: Sendable {
    var title: String?
    var artist: String?
    var duration: Double = 0
    var art: CGImage?

    static func read(_ url: URL, artwork: Bool) async -> Self {
        let asset = AVURLAsset(url: url)
        var tags = Self()
        if let n = try? await asset.load(.duration).seconds, n.isFinite { tags.duration = n }
        for item in (try? await asset.load(.commonMetadata)) ?? [] {
            if Task.isCancelled { break }
            switch item.commonKey {
            case .commonKeyTitle: tags.title = try? await item.load(.stringValue)
            case .commonKeyArtist: tags.artist = try? await item.load(.stringValue)
            case .commonKeyArtwork where artwork:
                if let data = try? await item.load(.dataValue),
                    let source = CGImageSourceCreateWithData(data as CFData, nil)
                {
                    let options =
                        [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: 900,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                        ] as CFDictionary
                    tags.art = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
                }
            default: break
            }
        }
        return tags
    }

}

@MainActor
final class AudioPlayback {
    let player = AVPlayer()
    private(set) var queue: AudioQueue?
    private(set) var playing = false
    private(set) var rate: Float = 1
    private(set) var tags = AudioTags()
    private(set) var levels = [CGFloat]()
    private(set) var visualReady = false
    private(set) var revision = 0
    var onChange: (() -> Void)?
    var onMessage: ((String) -> Void)?
    var onSource: ((AudioSource) -> Void)?
    var onProgress: ((Double, Double) -> Void)?
    private var listing: Task<Void, Never>?
    private var artwork: Task<Void, Never>?
    private var endObserver: NSObjectProtocol?
    private var timer: Any?
    private var status: NSKeyValueObservation?
    private(set) var loading = false
    private var generation = 0
    private var atEnd = false

    init() {
        timer = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, time.seconds.isFinite else { return }
                self.onProgress?(time.seconds, self.duration)
            }
        }
    }

    var duration: Double {
        if let n = player.currentItem?.duration.seconds, n.isFinite { return n }
        return tags.duration
    }

    func open(_ url: URL) {
        listing?.cancel()
        generation += 1
        let request = generation
        loading = true
        let immediate = AudioSource.isTrack(url)
        if immediate {
            queue = AudioQueue(
                AudioSource(name: url.deletingLastPathComponent().lastPathComponent, urls: [url], start: 0))
            playCurrent(true)
        } else {
            queue = nil
            playCurrent(false)
        }
        let work = Task.detached(priority: .userInitiated) { try AudioSource.load(url) }
        listing = Task { [weak self] in
            do {
                let source = try await withTaskCancellationHandler(
                    operation: { try await work.value }, onCancel: { work.cancel() })
                guard let self, request == self.generation, !Task.isCancelled else { return }
                self.loading = false
                self.queue = AudioQueue(source)
                self.onSource?(source)
                if !immediate { self.playCurrent(!source.urls.isEmpty) } else { self.onChange?() }
                if source.urls.isEmpty {
                    self.onMessage?("No playable audio in this source")
                } else if source.skipped > 0 {
                    self.onMessage?("Skipped \(source.skipped) unavailable entries")
                }
            } catch {
                guard let self, !Task.isCancelled, request == self.generation else { return }
                self.loading = false
                if self.queue == nil { self.visualReady = true }
                self.onChange?()
                self.onMessage?("Could not read \(url.lastPathComponent)")
            }
        }
    }

    func close() {
        generation += 1
        listing?.cancel()
        queue = nil
        onChange = nil
        playCurrent(false)
        if let timer {
            player.removeTimeObserver(timer)
            self.timer = nil
        }
    }

    func edit(_ change: (inout AudioQueue) -> Void) {
        guard !loading, var q = queue else { return }
        let old = q.current
        change(&q)
        queue = q
        if q.current != old { playCurrent(playing) } else { onChange?() }
    }

    func select(_ id: Int) {
        guard var q = queue, q.visible.contains(id) else { return }
        q.select(id)
        queue = q
        playCurrent(true)
    }

    func step(_ delta: Int, automatic: Bool = false) {
        guard var q = queue else { return }
        if q.step(delta, wrap: !automatic) {
            queue = q
            playCurrent(automatic || playing)
        } else if automatic {
            atEnd = true
            playing = false
            onChange?()
        }
    }

    private func playCurrent(_ play: Bool) {
        revision &+= 1
        visualReady = false
        artwork?.cancel()
        status = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player.pause()
        tags = AudioTags()
        levels = []
        atEnd = false
        playing = false
        onProgress?(0, 0)
        guard let url = queue?.url else {
            visualReady = !loading
            player.replaceCurrentItem(with: nil)
            onChange?()
            return
        }
        let item = AVPlayerItem(url: url)
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self, weak item] _ in
            MainActor.assumeIsolated {
                guard let self, let item, self.player.currentItem === item else { return }
                self.step(1, automatic: true)
            }
        }
        status = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === item else { return }
                self.playing = false
                self.onChange?()
                self.onMessage?("Could not play \(url.lastPathComponent)")
            }
        }
        player.replaceCurrentItem(with: item)
        if play {
            playing = true
            player.playImmediately(atRate: rate)
        }
        onChange?()
        artwork = Task { [weak self] in
            let tags = await AudioTags.read(url, artwork: true)
            guard !Task.isCancelled else { return }
            let levels = tags.art == nil ? await AudioSignal.overview(url) : []
            guard !Task.isCancelled, let self else { return }
            self.tags = tags
            self.levels = levels
            self.visualReady = true
            self.onChange?()
        }
    }

    func toggle() {
        guard let item = player.currentItem else { return }
        if item.status == .failed {
            playCurrent(true)
            return
        }
        if atEnd { seek(0) }
        playing.toggle()
        if playing { player.playImmediately(atRate: rate) } else { player.pause() }
        onChange?()
    }

    func setRate(_ value: Float) {
        rate = value
        if playing { player.rate = value }
        onChange?()
    }

    func seek(_ seconds: Double) {
        guard seconds.isFinite, duration > 0 else { return }
        atEnd = false

        player.seek(
            to: CMTime(seconds: min(max(0, seconds), duration), preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero)
    }
}
