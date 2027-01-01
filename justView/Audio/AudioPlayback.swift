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
    private var attachingTap: Task<Void, Never>?
    private(set) var spectrum: AudioSpectrum?
    private(set) var motion: AudioMotion = .still
    private var landscape = false

    func configureVisual(motion: AudioMotion, landscape: Bool) {
        let changed = self.motion != motion
        guard changed || self.landscape != landscape else { return }
        self.motion = motion
        self.landscape = landscape
        if changed { configureTap() }
        if let item = player.currentItem { loadVisual(item) }
    }

    private func configureTap() {
        attachingTap?.cancel()
        spectrum = nil
        guard let item = player.currentItem else { return }
        if motion == .still {
            if item.audioMix != nil { item.audioMix = nil }
            return
        }
        attachingTap = Task { [weak self, weak item] in
            guard let item, let track = try? await item.asset.loadTracks(withMediaType: .audio).first,
                !Task.isCancelled, let self, self.player.currentItem === item
            else { return }
            let analyser = AudioSpectrum()
            guard let mix = analyser.mix(track: track) else {
                self.onMessage?("Spectrum unavailable")
                return
            }
            self.spectrum = analyser
            item.audioMix = mix
        }
    }

    private func loadVisual(_ item: AVPlayerItem) {
        guard let url = (item.asset as? AVURLAsset)?.url else { return }
        artwork?.cancel()
        let overview = !landscape && motion == .still
        artwork = Task { [weak self] in
            let tags = await AudioTags.read(url, artwork: true)
            guard !Task.isCancelled else { return }
            let levels = overview && tags.art == nil ? await AudioSignal.overview(url) : []
            guard !Task.isCancelled, let self, self.player.currentItem === item else { return }
            self.tags = tags
            self.levels = levels
            self.visualReady = true
            self.onChange?()
        }
    }
    private var endObserver: NSObjectProtocol?
    private var timer: Any?
    private var status: NSKeyValueObservation?
    private(set) var loading = false
    private var generation = 0
    private var atEnd = false

    let library: AudioLibrary
    private var trackKey: String?
    private var pendingPosition: Double?
    private var lastSave = Date.distantPast
    private var seekSerial = 0

    init(library: AudioLibrary? = nil) {
        let storage = library ?? AudioLibrary()
        self.library = storage
        if let n = Float(storage.setting("rate") ?? ""), (0.5...2).contains(n) { rate = n }
        if let n = Float(storage.setting("volume") ?? ""), (0...1).contains(n) { player.volume = n }
        storage.onFailure = { [weak self] in self?.onMessage?("Could not save your audio library") }
        timer = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, time.seconds.isFinite else { return }
                self.onProgress?(time.seconds, self.duration)
                if self.playing && Date().timeIntervalSince(self.lastSave) >= 5 { self.checkpoint() }
            }
        }
    }

    var duration: Double {
        if let n = player.currentItem?.duration.seconds, n.isFinite { return n }
        return tags.duration
    }

    func checkpoint(completed: Bool = false) {
        guard let trackKey else { return }
        let seconds = pendingPosition ?? player.currentTime().seconds
        if completed || atEnd || seconds.isFinite {
            library.checkpoint(track: trackKey, seconds: (completed || atEnd) ? 0 : seconds)
        }
        lastSave = Date()
    }

    func setVolume(_ value: Float) {
        guard value.isFinite else { return }
        player.volume = min(1, max(0, value))
        library.set("volume", String(player.volume))
    }

    func open(_ url: URL) {
        checkpoint()
        listing?.cancel()
        generation += 1
        let request = generation
        loading = true
        let immediate = AudioSource.isTrack(url)
        let origin = immediate ? url.deletingLastPathComponent() : url
        if immediate {
            queue = AudioQueue(
                AudioSource(name: origin.lastPathComponent, urls: [url], start: 0), origin: origin)
            playCurrent(true, resume: true)
            if let queue { library.selected(queue) }
        } else {
            queue = nil
            playCurrent(false)
        }
        let likes = library.likes()
        let work = Task.detached(priority: .userInitiated) {
            let input = try AudioSource.load(url)
            let result = AudioQueue(input, origin: origin, likes: likes)
            try Task.checkCancellation()
            return result
        }
        listing = Task { [weak self] in
            do {
                var ready = try await withTaskCancellationHandler(
                    operation: { try await work.value }, onCancel: { work.cancel() })
                guard let self, request == self.generation, !Task.isCancelled else { return }
                self.loading = false
                self.library.restore(&ready, explicit: immediate)
                self.queue = ready
                self.onSource?(ready.source)
                if !immediate {
                    self.playCurrent(ready.url != nil, resume: true)
                } else {
                    self.onChange?()
                }
                if self.library.failed {
                    self.onMessage?("Audio library unavailable. Changes are temporary.")
                } else if ready.localCount == 0 {
                    self.onMessage?("No playable audio in this source")
                } else if ready.source.skipped > 0 {
                    self.onMessage?("Skipped \(ready.source.skipped) unavailable entries")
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
        checkpoint()
        library.set("volume", String(player.volume))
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
        let before = q
        let old = q.current
        change(&q)
        library.saveChanges(from: before, to: q)
        if q.current != old { checkpoint() }
        queue = q
        if q.current != old { playCurrent(playing) } else { onChange?() }
    }

    func select(_ id: Int) {
        guard var q = queue, q.visible.contains(id) else { return }
        checkpoint()
        q.select(id)
        queue = q
        playCurrent(true)
    }

    func step(_ delta: Int, automatic: Bool = false) {
        guard var q = queue else { return }
        checkpoint(completed: automatic)
        if q.step(delta, wrap: !automatic) {
            queue = q
            playCurrent(automatic || playing)
        } else if automatic {
            atEnd = true
            playing = false
            onChange?()
        }
    }

    private func playCurrent(_ play: Bool, resume: Bool = false) {
        trackKey = nil
        pendingPosition = nil
        seekSerial &+= 1
        lastSave = Date()
        attachingTap?.cancel()
        spectrum = nil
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
        guard let queue, let index = queue.current else { return }
        let key = queue.entries[index].key
        trackKey = key
        if !loading { library.selected(queue) }
        let start = resume ? library.position(key) : 0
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
        if start > 0 { seekTo(start) }
        if play {
            playing = true
            player.playImmediately(atRate: rate)
        }
        onChange?()
        if motion != .still { configureTap() }
        loadVisual(item)
    }

    func toggle() {
        guard let item = player.currentItem else { return }
        if item.status == .failed {
            playCurrent(true)
            return
        }
        if atEnd { seek(0) }
        playing.toggle()
        if playing {
            player.playImmediately(atRate: rate)
        } else {
            player.pause()
            checkpoint()
        }
        onChange?()
    }

    func setRate(_ value: Float) {
        guard (0.5...2).contains(value) else { return }
        rate = value
        library.set("rate", String(value))
        if playing { player.rate = value }
        onChange?()
    }

    func seek(_ seconds: Double) {
        guard seconds.isFinite, duration > 0 else { return }
        atEnd = false

        seekTo(min(max(0, seconds), duration))
    }

    private func seekTo(_ seconds: Double) {
        seekSerial &+= 1
        let serial = seekSerial
        pendingPosition = seconds
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekSerial == serial else { return }
                self.pendingPosition = nil
                self.checkpoint()
            }
        }
    }
}
