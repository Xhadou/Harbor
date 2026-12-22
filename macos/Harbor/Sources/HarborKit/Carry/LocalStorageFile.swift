import Foundation
import SQLite3

/// The web view's local storage, where the app before this one kept most of what it knew: one
/// SQLite file per origin, with every value as UTF-16.
///
/// The file is that app's and may be open in it. It is never opened here: it is copied, with the
/// log of what isn't in it yet, and the copy is read.
public enum LocalStorageFile {
    public enum Failure: Error, Equatable { case changing, unreadable(String) }

    /// The app's own page's storage under `library` (~/Library); nil when it never ran on this Mac.
    /// Pages of other origins (a trailer's player) have folders beside it.
    public static func find(library: URL, bundleId: String) -> URL? {
        let root = library.appending(path: "WebKit/\(bundleId)/WebsiteData/Default", directoryHint: .isDirectory)
        let files = FileManager.default
        func folders(_ url: URL) -> [URL] {
            ((try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []).filter(\.hasDirectoryPath)
        }
        return folders(root).flatMap(folders).compactMap { place -> URL? in
            guard let origin = try? Data(contentsOf: place.appending(path: "origin")), origin.range(of: Data("tauri".utf8)) != nil else { return nil }
            let file = place.appending(path: "LocalStorage/localstorage.sqlite3")
            return files.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
        }.max { changed($0) < changed($1) }
    }

    private static func changed(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }

    /// Every value whose key `wanted` asks for.
    public static func read(_ file: URL, wanted: (String) -> Bool) throws -> [String: String] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "carry-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        // The app may move its log into the file between the two copies; a copy made while either
        // changed is thrown away.
        for _ in 0..<5 {
            let before = stamp(file)
            let copy = folder.appending(path: "copy.sqlite3")
            for tail in ["", "-wal"] {
                let to = URL(filePath: copy.path(percentEncoded: false) + tail)
                try? FileManager.default.removeItem(at: to)
                let from = URL(filePath: file.path(percentEncoded: false) + tail)
                if tail.isEmpty || FileManager.default.fileExists(atPath: from.path(percentEncoded: false)) { try FileManager.default.copyItem(at: from, to: to) }
            }
            if stamp(file) == before { return try rows(copy, wanted) }
        }
        throw Failure.changing
    }

    private static func stamp(_ file: URL) -> [String] {
        ["", "-wal"].map { tail in
            let of = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false) + tail)
            return "\(of?[.size] ?? "")/\((of?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        }
    }

    private static func rows(_ copy: URL, _ wanted: (String) -> Bool) throws -> [String: String] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(copy.path(percentEncoded: false), &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { throw problem(db) }
        var keys: OpaquePointer?
        defer { sqlite3_finalize(keys) }
        guard sqlite3_prepare_v2(db, "SELECT rowid, key FROM ItemTable", -1, &keys, nil) == SQLITE_OK else { throw problem(db) }
        var value: OpaquePointer?
        defer { sqlite3_finalize(value) }
        guard sqlite3_prepare_v2(db, "SELECT value FROM ItemTable WHERE rowid = ?", -1, &value, nil) == SQLITE_OK else { throw problem(db) }
        var out: [String: String] = [:]
        while true {
            let step = sqlite3_step(keys)
            if step == SQLITE_DONE { return out }
            guard step == SQLITE_ROW else { throw problem(db) }
            guard let text = sqlite3_column_text(keys, 1) else { continue }
            let key = String(cString: text)
            // Most of the store is caches: their values are left where they are.
            guard wanted(key) else { continue }
            sqlite3_reset(value)
            sqlite3_bind_int64(value, 1, sqlite3_column_int64(keys, 0))
            guard sqlite3_step(value) == SQLITE_ROW else { throw problem(db) }
            let size = Int(sqlite3_column_bytes(value, 0))
            let bytes = sqlite3_column_blob(value, 0).map { Data(bytes: $0, count: size) } ?? Data()
            out[key] = String(data: bytes, encoding: .utf16LittleEndian)
        }
    }

    private static func problem(_ db: OpaquePointer?) -> Failure { .unreadable(String(cString: sqlite3_errmsg(db))) }
}
