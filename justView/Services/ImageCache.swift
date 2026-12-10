import Foundation

final class ImageCache: @unchecked Sendable {
    private struct Frames {
        var display: DecodedImage?
        var full: DecodedImage?
        var lastUsed: UInt64
    }

    private var storage: [URL: Frames] = [:]
    private var order: [URL] = []
    private var tick: UInt64 = 0
    private let lock = NSLock()
    private(set) var byteLimit: Int

    init(byteLimit: Int) {
        self.byteLimit = byteLimit
    }

    func setByteLimit(_ newLimit: Int) {
        lock.lock()
        byteLimit = newLimit
        if newLimit == 0 {
            storage.removeAll()
            order.removeAll()
        } else {
            evictWhileLocked()
        }
        lock.unlock()
    }

    func insert(_ image: DecodedImage, for url: URL) {
        guard byteLimit > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        tick &+= 1
        var frames = storage[url] ?? Frames(display: nil, full: nil, lastUsed: tick)
        if image.isFullResolution {
            frames.full = image
        } else {
            frames.display = image
        }
        frames.lastUsed = tick
        storage[url] = frames
        touchLocked(url)
        evictWhileLocked()
    }

    func bestImage(for url: URL, preferFull: Bool) -> DecodedImage? {
        lock.lock()
        defer { lock.unlock() }
        guard var frames = storage[url] else { return nil }
        tick &+= 1
        frames.lastUsed = tick
        storage[url] = frames
        touchLocked(url)
        if preferFull, let full = frames.full { return full }
        return frames.display ?? frames.full
    }

    func hasFull(for url: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage[url]?.full != nil
    }

    func removeAll() {
        lock.lock()
        storage.removeAll()
        order.removeAll()
        lock.unlock()
    }

    func remove(for url: URL) {
        lock.lock()
        storage.removeValue(forKey: url)
        if let idx = order.firstIndex(of: url) {
            order.remove(at: idx)
        }
        lock.unlock()
    }

    private func touchLocked(_ url: URL) {
        if let idx = order.firstIndex(of: url) {
            order.remove(at: idx)
        }
        order.append(url)
    }

    private func byteCostLocked(_ frames: Frames) -> Int {
        var total = 0
        if let d = frames.display { total += d.byteCost }
        if let f = frames.full { total += f.byteCost }
        return total
    }

    /// Full-resolution bitmaps go first, then whole entries, each pass oldest first.
    /// Dropping a bitmap does not count as a use, so the LRU order is left alone.
    private func evictWhileLocked() {
        var total = storage.reduce(0) { $0 + byteCostLocked($1.value) }
        for url in order where total > byteLimit {
            guard let full = storage[url]?.full else { continue }
            total -= full.byteCost
            storage[url]?.full = nil
        }
        order.removeAll { url in
            guard let frames = storage[url] else { return true }
            let isEmpty = frames.display == nil && frames.full == nil
            guard isEmpty || total > byteLimit else { return false }
            total -= byteCostLocked(frames)
            storage.removeValue(forKey: url)
            return true
        }
    }

    func totalBytesForTesting() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.values.reduce(0) { $0 + byteCostLocked($1) }
    }
}