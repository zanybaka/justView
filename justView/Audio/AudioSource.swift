import Foundation

/// Deliberately separate from FolderIndex: a movie or photo never visits an audio entry.
struct AudioSource {
    static let extensions: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aiff", "aif", "caf"]
    static let playlists: Set<String> = ["m3u", "m3u8"]
    let name: String
    let urls: [URL]
    let start: Int
    var playlist = false
    var skipped = 0

    static func canOpen(_ url: URL) -> Bool {
        guard url.isFileURL,
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
        else { return false }
        let ext = url.pathExtension.lowercased()
        return values.isDirectory == true
            || (values.isRegularFile == true && (extensions.contains(ext) || playlists.contains(ext)))
    }

    static func isTrack(_ url: URL) -> Bool {
        guard url.isFileURL, extensions.contains(url.pathExtension.lowercased()) else { return false }
        return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            && FileManager.default.isReadableFile(atPath: url.path)
    }

    static func load(_ url: URL) throws -> Self {
        guard canOpen(url) else { throw CocoaError(.fileReadUnsupportedScheme) }
        if try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            return Self(name: url.lastPathComponent, urls: try neighbours(in: url), start: 0)
        }
        let folder = url.deletingLastPathComponent()
        if playlists.contains(url.pathExtension.lowercased()) {
            let text = try String(contentsOf: url, encoding: .utf8)
            var urls: [URL] = []
            var skipped = 0
            for line in text.split(whereSeparator: \.isNewline) {
                try Task.checkCancellation()
                let path = line.trimmingCharacters(
                    in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
                if path.isEmpty || path.hasPrefix("#") { continue }
                guard let track = localURL(path, in: folder), isTrack(track) else {
                    skipped += 1
                    continue
                }
                urls.append(track)
            }
            return Self(
                name: url.lastPathComponent, urls: urls, start: 0, playlist: true, skipped: skipped)
        }
        guard isTrack(url) else { throw CocoaError(.fileReadNoPermission) }
        // A readable file can live in a directory that isn't listable.
        var list = (try? neighbours(in: folder)) ?? []
        let index = list.firstIndex { $0.lastPathComponent == url.lastPathComponent }
        if index == nil { list.insert(url, at: 0) }
        return Self(name: folder.lastPathComponent, urls: list, start: index ?? 0)
    }

    private static func localURL(_ path: String, in folder: URL) -> URL? {
        guard !path.hasPrefix("//") else { return nil }
        if let parsed = URL(string: path), parsed.scheme != nil {
            guard parsed.isFileURL, parsed.host?.isEmpty != false else { return nil }
            return parsed.standardizedFileURL
        }
        return URL(fileURLWithPath: path, relativeTo: folder).absoluteURL.standardizedFileURL
    }

    private static func neighbours(in folder: URL) throws -> [URL] {
        let entries = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        return try entries.filter {
            try Task.checkCancellation()
            return isTrack($0)
        }.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
}

/// Indices are stable within an open source. Two occurrences of one playlist URL stay independent.
struct AudioQueue {
    let source: AudioSource
    private(set) var current: Int?
    private(set) var hidden = Set<Int>()
    private(set) var favourites = [Int]()
    private(set) var showingFavourites = false
    private var removed = Set<Int>()
    private var trashed = Set<Int>()
    private var savedCurrent: Int?
    private var undoEdit: (id: Int, position: Int)?
    var isPlaylist: Bool { source.playlist || showingFavourites }
    var name: String { showingFavourites ? "Favourites" : source.name }
    var visible: [Int] {
        if showingFavourites { return favourites }
        return source.urls.indices.filter {
            !hidden.contains($0) && !removed.contains($0) && !trashed.contains($0)
        }
    }
    var url: URL? { current.map { source.urls[$0] } }
    var canUndo: Bool { undoEdit != nil }

    init(_ source: AudioSource) {
        self.source = source
        current = source.urls.indices.contains(source.start) ? source.start : nil
    }

    mutating func select(_ id: Int) {
        if visible.contains(id) { current = id }
    }

    mutating func step(_ delta: Int, wrap: Bool) -> Bool {
        let ids = visible
        guard let current, let pos = ids.firstIndex(of: current) else { return false }
        let next = pos + delta
        guard wrap || ids.indices.contains(next) else { return false }
        self.current = ids[(next + ids.count) % ids.count]
        return true
    }

    func isFavourite(_ id: Int) -> Bool { favourites.contains(id) }

    mutating func toggleFavourite(_ id: Int) {
        guard source.urls.indices.contains(id), !trashed.contains(id) else { return }
        if showingFavourites {
            dismiss(id)
            return
        }
        if isFavourite(id) { favourites.removeAll { $0 == id } } else { favourites.append(id) }
    }

    mutating func toggleFavourites() {
        if !showingFavourites && favourites.isEmpty { return }
        if !showingFavourites { savedCurrent = current }
        showingFavourites.toggle()
        undoEdit = nil
        let preferred = showingFavourites ? current : savedCurrent
        current = preferred.flatMap { visible.contains($0) ? $0 : nil } ?? visible.first
    }

    mutating func dismiss(_ id: Int, trashedFile: Bool = false) {
        guard let pos = visible.firstIndex(of: id) else { return }
        undoEdit = trashedFile ? nil : (id, pos)
        if trashedFile {
            trashed.insert(id)
            favourites.removeAll { $0 == id }
        } else if showingFavourites {
            favourites.removeAll { $0 == id }
        } else if source.playlist {
            removed.insert(id)
        } else {
            hidden.insert(id)
        }
        if current == id {
            let list = visible
            current = list.isEmpty ? nil : list[min(pos, list.count - 1)]
        }
    }

    mutating func restore(_ id: Int) {
        guard hidden.remove(id) != nil else { return }
        if undoEdit?.id == id { undoEdit = nil }
        if current == nil { current = id }
    }

    mutating func undo() {
        guard let edit = undoEdit else { return }
        undoEdit = nil
        if showingFavourites {
            favourites.insert(edit.id, at: min(edit.position, favourites.count))
        } else if source.playlist {
            removed.remove(edit.id)
        } else {
            hidden.remove(edit.id)
        }
        if current == nil { current = edit.id }
    }
}
