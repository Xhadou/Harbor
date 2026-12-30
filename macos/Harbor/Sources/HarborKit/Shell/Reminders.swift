import Foundation

/// A show the profile wants to hear about, in the released app's own form (reminders.ts).
public struct Reminder: Codable, Hashable, Sendable, Identifiable {
    public enum Tone: String, Codable, CaseIterable, Sendable { case chime, pulse, silent }

    public var id: String
    public var name: String
    public var poster: String?
    public var type = "series"
    public var episodes: Bool
    public var seasons: Bool
    public var tone: Tone
    public var lastNotifiedAt: Int
    public var createdAt: Int
    /// The episodes out when it last looked, "season×episode"; nil before the first look.
    public var seenKeys: [String]?

    public init(id: String, name: String, poster: String? = nil, episodes: Bool = true, seasons: Bool = true, tone: Tone = .chime, now: Int = nowMs()) {
        self.id = id; self.name = name; self.poster = poster; self.episodes = episodes; self.seasons = seasons
        self.tone = tone; lastNotifiedAt = now; createdAt = now
    }

    public enum News: Hashable, Sendable { case season(Int), episode(Int, Int), episodes(Int) }

    /// Older than this it isn't news any more: Harbor was closed that day.
    static let fresh = 36 * 60 * 60 * 1000
    static let kept = 800

    /// Takes in what is out now, and says what there is to tell (reminders-runner.tsx).
    public mutating func look(at videos: [Video], now: Int = nowMs(), zone: TimeZone = .current) -> News? {
        let out = videos.compactMap { v in EpisodeDates.out(v, zone).flatMap { $0 <= now ? (v, $0) : nil } }.sorted { $0.1 < $1.1 }
        guard !out.isEmpty else { return nil }
        let key = { (v: Video) in "\(v.season)x\(v.episode)" }
        lastNotifiedAt = now
        guard let before = seenKeys else { seenKeys = Array(out.map { key($0.0) }.suffix(Self.kept)); return nil }
        let seen = Set(before)
        var all = before, had = seen
        for (v, _) in out where had.insert(key(v)).inserted { all.append(key(v)) }
        seenKeys = Array(all.suffix(Self.kept))
        let new = out.filter { v, at in !seen.contains(key(v)) && now - at <= Self.fresh && at > createdAt }.map(\.0)
        guard let last = new.last else { return nil }
        let lastSeason = out.filter { seen.contains(key($0.0)) }.map(\.0.season).max() ?? 0
        if seasons, let premiere = new.first(where: { $0.season > lastSeason }) { return .season(premiere.season) }
        guard episodes else { return nil }
        return new.count == 1 ? .episode(last.season, last.episode) : .episodes(new.count)
    }
}

/// Each profile's reminders, on this Mac only, and which shows had news it hasn't looked at.
public struct ReminderStore: Sendable {
    let store: Store
    public init(_ store: Store) { self.store = store }

    static func key(_ profile: String) -> String { "reminders.\(profile)" }
    static func unseenKey(_ profile: String) -> String { "remindersUnseen.\(profile)" }

    public func all(_ profile: String) -> [String: Reminder] {
        store.string(Self.key(profile)).flatMap { try? JSONDecoder().decode([String: Reminder].self, from: Data($0.utf8)) } ?? [:]
    }

    public func keep(_ all: [String: Reminder], _ profile: String) {
        guard !all.isEmpty else { return store.remove(Self.key(profile)) }
        if let data = try? JSONEncoder().encode(all) { store.set(String(decoding: data, as: UTF8.self), for: Self.key(profile)) }
    }

    public func unseen(_ profile: String) -> [String] {
        store.string(Self.unseenKey(profile)).map { $0.split(separator: "\n").map(String.init) } ?? []
    }

    public func keepUnseen(_ ids: [String], _ profile: String) {
        if ids.isEmpty { store.remove(Self.unseenKey(profile)) } else { store.set(ids.joined(separator: "\n"), for: Self.unseenKey(profile)) }
    }
}
