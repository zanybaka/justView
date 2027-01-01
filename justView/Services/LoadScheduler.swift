import Foundation

final class LoadScheduler: @unchecked Sendable {
    private struct DecodeKey: Hashable {
        let url: URL
        let full: Bool
    }

    private let currentQueue = OperationQueue()
    private let prefetchQueue = OperationQueue()
    private let cache: ImageCache
    private weak var session: SessionController?
    private var currentURL: URL?
    private var inFlight = Set<DecodeKey>()
    private var decodeGeneration: UInt64 = 0
    private let flightLock = NSLock()

    init(cache: ImageCache, session: SessionController) {
        self.cache = cache
        self.session = session
        currentQueue.maxConcurrentOperationCount = 1
        currentQueue.qualityOfService = .userInitiated
        prefetchQueue.maxConcurrentOperationCount = 1
        prefetchQueue.qualityOfService = .utility
    }

    /// Drops queued decodes after the current file is gone (e.g. moved to Trash).
    func abandonCurrentFile() {
        flightLock.lock()
        currentURL = nil
        decodeGeneration &+= 1
        flightLock.unlock()
        currentQueue.cancelAllOperations()
        prefetchQueue.cancelAllOperations()
    }

    /// Call on every file switch, including cache hits: pending current-file work for other files is dropped.
    func makeCurrent(_ url: URL) {
        flightLock.lock()
        let changed = currentURL != url
        if changed {
            currentURL = url
            decodeGeneration &+= 1
        }
        flightLock.unlock()
        if changed { currentQueue.cancelAllOperations() }
    }

    func scheduleCurrent(url: URL, maxDisplayPixels: Int, upgradeToFull: Bool) {
        makeCurrent(url)
        let gen = currentGeneration()
        currentQueue.cancelAllOperations()
        let op = BlockOperation { [weak self] in
            guard let self else { return }
            self.decodeCurrent(
                url: url,
                generation: gen,
                maxDisplayPixels: maxDisplayPixels,
                upgradeToFull: upgradeToFull
            )
        }
        currentQueue.addOperation(op)
    }

    func scheduleFullUpgrade(url: URL) {
        let op = BlockOperation { [weak self] in
            guard let self, !self.cache.hasFull(for: url) else { return }
            self.decodeFull(url: url)
        }
        currentQueue.addOperation(op)
    }

    func prefetch(urls: [URL], maxDisplayPixels: Int, fullResURL: URL?, byteLimit: Int) {
        // Queued prefetch from earlier positions is stale; the running one finishes.
        prefetchQueue.cancelAllOperations()
        let op = BlockOperation()
        op.addExecutionBlock { [weak self, weak op] in
            guard let self else { return }
            for url in urls {
                if op?.isCancelled == true { return }
                if self.cache.bestImage(for: url, preferFull: false) != nil { continue }
                if self.shouldSkipPrefetch(url: url, byteLimit: byteLimit) { continue }
                self.decodeDisplay(url: url, maxDisplayPixels: maxDisplayPixels)
            }
            if op?.isCancelled == true { return }
            if let fullResURL, !self.cache.hasFull(for: fullResURL) {
                if !self.shouldSkipPrefetch(url: fullResURL, byteLimit: byteLimit) {
                    self.decodeFull(url: fullResURL)
                }
            }
        }
        prefetchQueue.addOperation(op)
    }

    private func decodeCurrent(
        url: URL,
        generation: UInt64,
        maxDisplayPixels: Int,
        upgradeToFull: Bool
    ) {
        guard isCurrent(generation: generation, url: url) else { return }
        do {
            let display = try ImageDecoder.decodeDisplay(url: url, maxPixelSize: maxDisplayPixels)
            guard isCurrent(generation: generation, url: url) else { return }
            cache.insert(display, for: url)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isCurrent(generation: generation, url: url) else { return }
                self.session?.applyDecoded(display, for: url, stage: .display)
            }
            if upgradeToFull, !display.isDisplayAlreadyAtSourceResolution {
                decodeFull(url: url)
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isCurrent(generation: generation, url: url) else { return }
                self.session?.reportDecodeError(error.localizedDescription, for: url)
            }
        }
    }

    private func decodeDisplay(url: URL, maxDisplayPixels: Int) {
        let key = DecodeKey(url: url, full: false)
        guard begin(key) else { return }
        defer { end(key) }
        guard let display = try? ImageDecoder.decodeDisplay(url: url, maxPixelSize: maxDisplayPixels) else { return }
        cache.insert(display, for: url)
        deliver(display, for: url, stage: .display)
    }

    private func decodeFull(url: URL) {
        let key = DecodeKey(url: url, full: true)
        guard begin(key) else { return }
        defer { end(key) }
        guard let full = try? ImageDecoder.decodeFull(url: url) else { return }
        cache.insert(full, for: url)
        deliver(full, for: url, stage: .full)
    }

    /// The session drops results for any file other than the current one, so a prefetch
    /// that finishes after the user has arrived on its file still reaches the screen.
    private func deliver(_ image: DecodedImage, for url: URL, stage: DecodeStage) {
        DispatchQueue.main.async { [weak self] in
            self?.session?.applyDecoded(image, for: url, stage: stage)
        }
    }

    private func shouldSkipPrefetch(url: URL, byteLimit: Int) -> Bool {
        // An SVG has no full-canvas bitmap. Avoid parsing it twice to estimate one.
        if SupportedTypeRegistry.isSVG(url: url) { return false }
        guard byteLimit > 0,
              let props = try? ImageDecoder.metadata(url: url)
        else { return false }
        let estimate = props.pixelWidth * props.pixelHeight * 4
        return estimate > byteLimit / 2
    }

    private func currentGeneration() -> UInt64 {
        flightLock.lock()
        defer { flightLock.unlock() }
        return decodeGeneration
    }

    private func isCurrent(generation: UInt64, url: URL) -> Bool {
        flightLock.lock()
        defer { flightLock.unlock() }
        return decodeGeneration == generation && currentURL == url
    }

    private func begin(_ key: DecodeKey) -> Bool {
        flightLock.lock()
        defer { flightLock.unlock() }
        return inFlight.insert(key).inserted
    }

    private func end(_ key: DecodeKey) {
        flightLock.lock()
        inFlight.remove(key)
        flightLock.unlock()
    }
}
