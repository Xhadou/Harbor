import Foundation

/// When a download goes by itself after it was watched. Kept for this device, as the downloads are.
public enum DeleteWatched: String, CaseIterable, Sendable {
    case never, now, day, week

    var wait: Int { self == .day ? 86_400_000 : self == .week ? 604_800_000 : 0 }
}

/// A finished download, as far as making room asks.
public struct SavedFilm: Equatable, Sendable {
    public var id: String
    public var title: String
    public var name: String
    public var bytes: Int64
    /// The profile that saved it; nil for one from before that was written down.
    public var savedBy: String?
    /// When this profile was first seen to have watched it, in milliseconds; nil while it hasn't.
    public var watchedAt: Int?

    public init(id: String, title: String, name: String, bytes: Int64, savedBy: String? = nil, watchedAt: Int? = nil) {
        self.id = id; self.title = title; self.name = name; self.bytes = bytes; self.savedBy = savedBy; self.watchedAt = watchedAt
    }
}

/// The downloads of one film or show.
public struct SavedTitle: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let bytes: Int64
    public let count: Int
    public let watched: Int
    public let items: [String]
}

public enum StorageRules {
    /// The biggest first.
    public static func titles(_ all: [SavedFilm]) -> [SavedTitle] {
        Dictionary(grouping: all, by: \.title).map { id, films in
            SavedTitle(id: id, name: films[0].name, bytes: films.reduce(0) { $0 + $1.bytes }, count: films.count,
                       watched: films.count { $0.watchedAt != nil }, items: films.map(\.id))
        }
        .sorted { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
    }

    /// What goes by itself now. Never one that plays, and never one that somebody else saved or that nobody is known to have saved.
    public static func due(_ all: [SavedFilm], _ rule: DeleteWatched, profile: String, now: Int, playing: Set<String>) -> [String] {
        guard rule != .never else { return [] }
        return all.filter { f in
            guard f.savedBy == profile, !playing.contains(f.id), let at = f.watchedAt else { return false }
            return now - at >= rule.wait
        }.map(\.id)
    }

    /// Whether a download that starts by itself still fits under the viewer's limit for all of them.
    public static func fits(_ bytes: Int64, used: Int64, limitGigabytes: Int?) -> Bool {
        guard let limitGigabytes, limitGigabytes > 0 else { return true }
        return used + max(0, bytes) <= Int64(limitGigabytes) * 1_000_000_000
    }
}
