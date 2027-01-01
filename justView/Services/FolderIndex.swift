import Foundation
import UniformTypeIdentifiers

enum VideoDirection: Int {
    case previous = -1, next = 1
}

struct FolderIndex: Sendable {
    let urls: [URL]
    let currentIndex: Int
    // Keep an explicitly opened file visible even when the filter excludes it.
    private(set) var currentIsException = false

    var count: Int { urls.count }
    var isEmpty: Bool { urls.isEmpty }

    var currentURL: URL? {
        guard currentIndex >= 0, currentIndex < urls.count else { return nil }
        return urls[currentIndex]
    }

    func index(at offset: Int) -> Int? {
        guard !urls.isEmpty else { return nil }
        let count = urls.count
        let next = (currentIndex + offset % count + count) % count
        return next
    }

    func url(offset: Int) -> URL? {
        guard let idx = index(at: offset) else { return nil }
        return urls[idx]
    }

    /// Automatic playback ends at the last movie. Only manual navigation wraps.
    var nextVideoIndex: Int? {
        urls.indices.dropFirst(currentIndex + 1).first { SupportedTypeRegistry.isVideo(url: urls[$0]) }
    }

    /// Manual video navigation wraps once and never returns the playing item.
    func adjacentVideoIndex(_ direction: VideoDirection) -> Int? {
        guard count > 1, !currentIsException else { return nil }
        for distance in 1..<count {
            if let candidate = index(at: distance * direction.rawValue),
               SupportedTypeRegistry.isVideo(url: urls[candidate]) { return candidate }
        }
        return nil
    }

    /// Visit the next photo in the direction of travel first. Avoid scanning the
    /// entire folder (or decoding a neighboring movie) on every arrow press.
    func photoNeighbors(radius: Int, direction: Int) -> [URL] {
        guard count > 1, radius > 0 else { return [] }
        var result: [URL] = []
        for distance in 1...min(radius, count - 1) {
            for offset in [distance * direction, -distance * direction] {
                guard let neighbor = url(offset: offset), !SupportedTypeRegistry.isVideo(url: neighbor),
                      !result.contains(neighbor) else { continue }
                result.append(neighbor)
            }
        }
        return result
    }

    func withCurrentIndex(_ newIndex: Int) -> FolderIndex {
        guard newIndex != currentIndex else { return self }
        guard currentIsException else { return FolderIndex(urls: urls, currentIndex: newIndex) }
        var matches = urls
        matches.remove(at: currentIndex)
        return FolderIndex(urls: matches, currentIndex: newIndex > currentIndex ? newIndex - 1 : newIndex)
    }

    func filtered(by mode: FolderBrowsingMode, openedVideo: Bool) -> FolderIndex {
        guard mode != .all, let current = currentURL else { return self }
        let matches = urls.filter { mode.includes($0, openedVideo: openedVideo) || $0 == current }
        var index = FolderIndex(urls: matches, currentIndex: matches.firstIndex(of: current) ?? 0)
        index.currentIsException = !mode.includes(current, openedVideo: openedVideo)
        return index
    }

    static func build(
        openedFile: URL,
        sortOrder: NameSortOrder
    ) throws -> FolderIndex {
        let folder = openedFile.deletingLastPathComponent()
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        var urls = children.filter { url in
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                && SupportedTypeRegistry.isSupported(url: url)
        }
        let opened = openedFile.standardizedFileURL
        if !SupportedTypeRegistry.isSupported(url: openedFile)
            || !urls.contains(where: { $0.standardizedFileURL == opened }) {
            urls.append(openedFile)
        }
        urls = urls.map(\.standardizedFileURL)
        urls.sort { a, b in
            let cmp = sortOrder.compare(a.lastPathComponent, b.lastPathComponent)
            if cmp == .orderedSame { return a.path < b.path }
            return cmp == .orderedAscending
        }
        let idx = urls.firstIndex(where: { $0.standardizedFileURL == opened }) ?? 0
        return FolderIndex(urls: urls, currentIndex: idx)
    }

    /// Merge additional files from the same multi-open gesture (same folder).
    static func merging(
        batch extras: [URL],
        into index: FolderIndex,
        openedFile: URL,
        sortOrder: NameSortOrder
    ) -> FolderIndex {
        let folder = openedFile.deletingLastPathComponent().standardizedFileURL
        var urls = index.urls
        for url in extras {
            let std = url.standardizedFileURL
            guard std.deletingLastPathComponent() == folder,
                  SupportedTypeRegistry.isSupported(url: std),
                  !urls.contains(where: { $0.standardizedFileURL == std })
            else { continue }
            urls.append(std)
        }
        guard urls.count != index.urls.count else { return index }
        let opened = openedFile.standardizedFileURL
        urls.sort { a, b in
            let cmp = sortOrder.compare(a.lastPathComponent, b.lastPathComponent)
            if cmp == .orderedSame { return a.path < b.path }
            return cmp == .orderedAscending
        }
        let idx = urls.firstIndex(where: { $0.standardizedFileURL == opened }) ?? index.currentIndex
        return FolderIndex(urls: urls, currentIndex: idx)
    }

    /// Removes the entry at `index`; `nil` if the list becomes empty. New cursor prefers the next file, or the previous if the last item was removed.
    func removingEntry(at index: Int) -> FolderIndex? {
        guard index >= 0, index < urls.count else { return nil }
        var newUrls = urls
        newUrls.remove(at: index)
        guard !newUrls.isEmpty else { return nil }
        let newIdx = min(index, newUrls.count - 1)
        return FolderIndex(urls: newUrls, currentIndex: newIdx)
    }

    func resort(sortOrder: NameSortOrder) -> FolderIndex {
        var sorted = urls
        sorted.sort { a, b in
            let cmp = sortOrder.compare(a.lastPathComponent, b.lastPathComponent)
            if cmp == .orderedSame { return a.path < b.path }
            return cmp == .orderedAscending
        }
        guard let current = currentURL else {
            return FolderIndex(urls: sorted, currentIndex: 0)
        }
        let idx = sorted.firstIndex(of: current) ?? 0
        return FolderIndex(urls: sorted, currentIndex: idx, currentIsException: currentIsException)
    }
}
