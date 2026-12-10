import Foundation
import UniformTypeIdentifiers

struct FolderIndex: Sendable {
    let urls: [URL]
    let currentIndex: Int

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

    func withCurrentIndex(_ newIndex: Int) -> FolderIndex {
        FolderIndex(urls: urls, currentIndex: newIndex)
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
        return FolderIndex(urls: sorted, currentIndex: idx)
    }
}