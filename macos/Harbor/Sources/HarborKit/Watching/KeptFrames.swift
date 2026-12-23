import Foundation

/// The frame a title was left at, kept so its Continue Watching card looks like the spot
/// (lib/snapshots.ts): one per title and profile, for as many days as Settings say, 80 at most.
public final class KeptFrames: @unchecked Sendable {
    public static let most = 80, standardDays = 30
    public static let choices = [0, 7, 30, 90, 180, 365]
    /// A frame is taken again only after this long, unless the player is closing.
    public static let restMs = 300_000

    private struct Entry: Codable { var file: String; var at: Int }
    private let folder: URL
    private let lock = NSLock()
    private var index: [String: Entry]

    public init(folder: URL) {
        self.folder = folder
        index = (try? Data(contentsOf: folder.appending(path: "index.json"))).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// The days to keep a frame; none are taken at 0.
    public static func days(_ settings: JSON.Object?) -> Int { max(0, settings?.int("cwSnapshotRetentionDays") ?? standardDays) }

    /// Past this share a title is as good as over: its last frame would be the credits.
    public static func worthTaking(atMs: Int, of durationMs: Int) -> Bool { atMs > 0 && durationMs > 0 && Double(atMs) < Double(durationMs) * 0.97 }

    public static func key(profile: String, title: String) -> String { "\(profile)|\(title)" }

    public func file(_ key: String) -> URL? { lock.withLock { index[key].map { folder.appending(path: $0.file) } } }

    public func isDue(_ key: String, now: Int) -> Bool { lock.withLock { (index[key].map { now - $0.at } ?? .max) >= Self.restMs } }

    /// Takes over a picture: the title's older one goes, and the oldest past `most`.
    public func keep(_ key: String, _ data: Data, now: Int) {
        lock.withLock {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A name of its own each time, so nothing that has the old picture in memory shows it again.
            let file = UUID().uuidString + ".jpg"
            guard (try? data.write(to: folder.appending(path: file), options: .atomic)) != nil else { return }
            drop(key)
            index[key] = Entry(file: file, at: now)
            for (k, _) in index.sorted(by: { $0.value.at > $1.value.at }).dropFirst(Self.most) { drop(k) }
            save()
        }
    }

    public func forget(_ keys: [String]) { lock.withLock { keys.forEach(drop); save() } }

    /// Those past their days go; all of them when none are to be kept.
    public func tidy(days: Int, now: Int) {
        lock.withLock {
            let late = index.filter { now - $0.value.at > days * 86_400_000 || days == 0 }.map(\.key)
            guard !late.isEmpty else { return }
            late.forEach(drop)
            save()
        }
    }

    public func clear() { lock.withLock { index.keys.forEach(drop); save() } }
    public var count: Int { lock.withLock { index.count } }

    private func drop(_ key: String) {
        if let e = index.removeValue(forKey: key) { try? FileManager.default.removeItem(at: folder.appending(path: e.file)) }
    }

    private func save() { try? JSONEncoder().encode(index).write(to: folder.appending(path: "index.json"), options: .atomic) }
}
