import Foundation
import SQLite3

/// No library singleton on the viewer path. Each audio window owns its connection.
@MainActor
final class AudioLibrary {
    private var db: OpaquePointer?
    private(set) var failed = false
    var onFailure: (() -> Void)?

    static func defaultPath() -> String {
        let env = ProcessInfo.processInfo.environment
        if let path = env["JV_LIBRARY_PATH"] { return path }
        if env["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil
            || env["JUSTVIEW_TTFP_MARKER"] == "1"
        {
            return ":memory:"
        }
        let root = URL.applicationSupportDirectory.appendingPathComponent("justView", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("Library.sqlite3").path
    }

    init(path: String? = nil) {
        let path = path ?? Self.defaultPath()
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            fail()
            return
        }
        sqlite3_busy_timeout(db, 100)
        guard (Int(rows("PRAGMA user_version").first?.first ?? "0") ?? 0) <= 1 else {
            fail()
            return
        }
        let schema = """
            PRAGMA journal_mode=WAL;
            BEGIN;
            CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS files(id TEXT PRIMARY KEY, path TEXT NOT NULL, bookmark TEXT,
                liked REAL, seconds REAL NOT NULL DEFAULT 0);
            CREATE TABLE IF NOT EXISTS exclusions(source TEXT, track TEXT, occurrence INTEGER,
                PRIMARY KEY(source, track, occurrence));
            CREATE TABLE IF NOT EXISTS recent(source TEXT PRIMARY KEY, track TEXT, occurrence INTEGER, opened REAL);
            CREATE INDEX IF NOT EXISTS favourites ON files(liked) WHERE liked IS NOT NULL;
            PRAGMA user_version=1;
            COMMIT;
            """
        if sqlite3_exec(db, schema, nil, nil, nil) != SQLITE_OK { fail() }
    }

    deinit { sqlite3_close(db) }

    private func fail() {
        failed = true
        sqlite3_close_v2(db)
        db = nil
        onFailure?()
    }

    @discardableResult
    private func rows(_ sql: String, _ args: [String] = []) -> [[String]] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            fail()
            return []
        }
        defer { sqlite3_finalize(stmt) }
        for (i, text) in args.enumerated() {
            guard
                sqlite3_bind_text(
                    stmt, Int32(i + 1), text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                    == SQLITE_OK
            else {
                fail()
                return []
            }
        }
        var records = [[String]]()
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            records.append(
                (0..<sqlite3_column_count(stmt)).map { i in
                    sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
                })
            rc = sqlite3_step(stmt)
        }
        if rc != SQLITE_DONE { fail() }
        return records
    }

    func setting(_ key: String) -> String? {
        rows("SELECT value FROM settings WHERE key=?", [key]).first?.first
    }

    func set(_ key: String, _ value: String) {
        rows("INSERT OR REPLACE INTO settings VALUES(?,?)", [key, value])
    }

    // A rename on the same volume keeps the file number and birth time.
    nonisolated static func identity(_ url: URL) -> String {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return url.standardizedFileURL.path }
        let birth = info.st_birthtimespec
        let volume =
            (try? url.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString ?? String(info.st_dev)
        return "\(volume):\(info.st_ino):\(birth.tv_sec):\(birth.tv_nsec)"
    }

    struct Link: Sendable {
        let id: String
        let path: String
        let bookmark: String

        func resolve() -> URL? {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path), AudioLibrary.identity(url) == id { return url }
            var stale = false
            guard let data = Data(base64Encoded: bookmark),
                let moved = try? URL(
                    resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                    relativeTo: nil, bookmarkDataIsStale: &stale), AudioLibrary.identity(moved) == id
            else { return nil }
            return moved
        }
    }

    private func remember(_ url: URL, id: String) {
        if rows("SELECT path FROM files WHERE id=?", [id]).first?.first == url.path { return }
        let bookmark = (try? url.bookmarkData(options: [.minimalBookmark]))?.base64EncodedString() ?? ""
        rows(
            """
            INSERT INTO files(id,path,bookmark) VALUES(?,?,?)
            ON CONFLICT(id) DO UPDATE SET path=excluded.path,bookmark=excluded.bookmark
            """, [id, url.path, bookmark])
    }

    func history() -> [URL] {
        rows(
            """
            SELECT f.id,f.path,f.bookmark FROM recent r JOIN files f ON f.id=r.source
            ORDER BY r.opened DESC LIMIT 20
            """
        ).compactMap { Link(id: $0[0], path: $0[1], bookmark: $0[2]).resolve() }
    }

    func likes() -> [Link] {
        rows("SELECT id,path,bookmark FROM files WHERE liked IS NOT NULL ORDER BY liked").map {
            Link(id: $0[0], path: $0[1], bookmark: $0[2])
        }
    }

    func position(_ id: String) -> Double {
        Double(rows("SELECT seconds FROM files WHERE id=?", [id]).first?.first ?? "") ?? 0
    }

    func checkpoint(track: String, seconds: Double) {
        guard seconds.isFinite else { return }
        rows("UPDATE files SET seconds=? WHERE id=?", [String(max(0, seconds)), track])
    }

    func selected(_ queue: AudioQueue) {
        guard let id = queue.current, let url = queue.url, let origin = queue.origin else { return }
        let entry = queue.entries[id]
        let external = id >= queue.localCount
        let source = external ? entry.key : queue.sourceKey
        rows("BEGIN IMMEDIATE")
        remember(url, id: entry.key)
        if !external { remember(origin, id: source) }
        rows(
            "INSERT OR REPLACE INTO recent VALUES(?,?,?,?)",
            [source, entry.key, String(entry.occurrence), String(Date().timeIntervalSince1970)])
        rows("COMMIT")
    }

    func restore(_ queue: inout AudioQueue, explicit: Bool) {
        let excluded = Set(
            rows("SELECT track,occurrence FROM exclusions WHERE source=?", [queue.sourceKey])
                .map { QueueEntry(key: $0[0], occurrence: Int($0[1]) ?? 0) })
        let last = rows("SELECT track,occurrence FROM recent WHERE source=?", [queue.sourceKey]).first
        let saved = last.map { QueueEntry(key: $0[0], occurrence: Int($0[1]) ?? 0) }
        queue.restoreState(excluded: excluded, selected: explicit ? nil : saved, explicit: explicit)
    }

    func saveChanges(from old: AudioQueue, to new: AudioQueue) {
        let before = Set(old.favourites)
        let after = Set(new.favourites)
        let diff = old.excluded.symmetricDifference(new.excluded)
        guard !diff.isEmpty || before != after else { return }
        rows("BEGIN IMMEDIATE")
        for id in before.symmetricDifference(after) {
            let key = new.entries[id].key
            if after.contains(id) {
                remember(new.source.urls[id], id: key)
                rows("UPDATE files SET liked=? WHERE id=?", [String(Date().timeIntervalSince1970), key])
            } else {
                rows("UPDATE files SET liked=NULL WHERE id=?", [key])
            }
        }
        for id in diff {
            let item = new.entries[id]
            let args = [new.sourceKey, item.key, String(item.occurrence)]
            if new.excluded.contains(id) {
                rows("INSERT OR IGNORE INTO exclusions VALUES(?,?,?)", args)
            } else {
                rows("DELETE FROM exclusions WHERE source=? AND track=? AND occurrence=?", args)
            }
        }
        rows("COMMIT")
    }
}
