import Foundation

// Whose titles a library shows (profile-library.ts, cw-profile.ts), and how the page sorts and
// groups them (library/shared.tsx, watchlist-tab.tsx, history-merge.ts).

/// Profiles on one Stremio login share one cloud library: Stremio has no sub-profiles. With
/// "Keep each profile's library separate" on, Harbor records per profile which titles it put in.
/// A title nobody has a record for belongs to the profile holding the login.
public struct LibraryShare: Hashable, Sendable {
    public let profile: String
    /// The profile whose Stremio login this is.
    public let holder: String
    /// Everyone on the login, this profile among them.
    public let group: [String]
    public var records: [String: [String: OwnerRecord]]

    public init(profile: String, holder: String, group: [String], records: [String: [String: OwnerRecord]] = [:]) {
        self.profile = profile; self.holder = holder; self.group = group; self.records = records
    }

    /// Nil for a login nobody else uses, and with the libraries not kept apart.
    public init?(_ profile: Profile, _ profiles: [Profile], settings: JSON.Object?) {
        let holder = loginHolder(profiles, profile.syncId)
        let group = profiles.filter { loginHolder(profiles, $0.syncId) == holder }.map(\.syncId)
        guard group.count > 1, Self.separates(settings) else { return nil }
        self.init(profile: profile.syncId, holder: holder, group: group)
    }

    /// On unless chosen off; settings from before that was the default read as on.
    public static func separates(_ s: JSON.Object?) -> Bool { s?.bool("_libraryPerProfileV1") != true || s?.bool("libraryPerProfile") != false }

    /// The latest of a profile's records for any of a title's ids.
    func record(_ profile: String, _ ids: [String]) -> OwnerRecord? {
        ids.compactMap { records[profile]?[$0] }.reduce(nil) { best, r in best.map { $0.t >= r.t } == true ? best : r }
    }

    public func owns(_ ids: [String]) -> Bool { owns(profile, ids) }

    func owns(_ who: String, _ ids: [String]) -> Bool {
        if let own = record(who, ids) { return own.on }
        if group.contains(where: { $0 != who && record($0, ids)?.on == true }) { return false }
        return who == holder
    }

    /// Another profile still has it, so the cloud's copy has to stay.
    public func heldByOthers(_ ids: [String]) -> Bool { group.contains { $0 != profile && owns($0, ids) } }

    public struct Write: Hashable, Sendable {
        public var profile: String
        public var on: Bool
        public var t: Int
    }

    /// The records that go with this profile putting a title in or taking it out at `t`. The
    /// holder is written down first: an untagged title in the cloud is theirs and stays so, and
    /// one the cloud didn't hold must not fall to them when this profile lets go of it.
    public func writes(_ ids: [String], on: Bool, inCloud: Bool, t: Int) -> [Write] {
        var out: [Write] = []
        if on, holder != profile, record(holder, ids) == nil {
            if !inCloud { out.append(Write(profile: holder, on: false, t: t - 1)) } else if owns(holder, ids) { out.append(Write(profile: holder, on: true, t: t - 1)) }
        }
        return out + [Write(profile: profile, on: on, t: t)]
    }
}

/// A title on the Library page.
public struct LibraryEntry: Hashable, Codable, Sendable, Identifiable {
    public var item: LibItem
    /// Every id it is kept under.
    public var ids: [String]
    /// When it was put there, or last watched in the history.
    public var date: Int?
    public var watched: Bool
    /// 0...1
    public var progress: Double
    public var episode: SeasonEpisode?
    /// The library doesn't say it; a page that looked the title up fills it in, for the sort by year.
    public var year: Int?

    public var id: String { item.id }
    public var isMovie: Bool { item.type == "movie" }
    public var started: Bool { watched || (item.state?.timeOffset ?? 0) > 0 }
    /// What is left of it, where it was begun and not finished.
    public var leftMs: Int? { watched ? nil : item.state.flatMap { $0.duration > 0 ? $0.duration - $0.timeOffset : nil } }

    init(_ item: LibItem, ids: [String]? = nil, date: Int?, watched: Bool? = nil, point: Double?) {
        self.item = item; self.ids = ids ?? [item.id]; self.date = date
        let s = item.state
        progress = s.map { $0.duration > 0 ? min(1, Double($0.timeOffset) / Double($0.duration)) : 0 } ?? 0
        self.watched = watched ?? ((s?.flaggedWatched ?? 0) > 0 || (s?.timesWatched ?? 0) > 0 || (s.map { $0.duration > 0 && Double($0.timeOffset) / Double($0.duration) >= point ?? 0.9 } ?? false))
        if item.type == "movie" { episode = nil } else if let a = s?.season, let b = s?.episode, a > 0, b > 0 { episode = SeasonEpisode(season: a, episode: b) } else {
            episode = seasonEpisode(item.id, s?.videoId).flatMap { $0.episode > 0 ? $0 : nil }
        }
    }
}

public enum LibrarySort: String, CaseIterable, Sendable {
    case recent, title, year
    public var label: String { switch self { case .recent: "Recent"; case .title: "A-Z"; case .year: "Year" } }
}

public enum LibraryKind: String, CaseIterable, Sendable { case all, movie, series }

public struct LibraryGroup: Hashable, Sendable, Identifiable {
    public let title: String
    public let items: [LibraryEntry]
    /// Which of the page's lists it is from, where there are two.
    public let part: String
    public var id: String { part + title }

    public init(title: String, items: [LibraryEntry], part: String = "") { self.title = title; self.items = items; self.part = part }
}

/// A page's lists as they were last put in order, so that a letter typed sorts nothing again: a list is
/// sorted once, until it or the sort changes. `list` names which of the page's lists it is.
public final class LibraryOrder {
    private var sorted: [String: (from: [LibraryEntry], by: LibrarySort, out: [LibraryEntry])] = [:]
    private var merged: [String: (own: [LibraryEntry], others: [LibraryEntry], out: [LibraryEntry])] = [:]
    /// How often a list was sorted.
    private(set) var sorts = 0

    public init() {}

    public func ordered(_ entries: [LibraryEntry], by sort: LibrarySort, list: String) -> [LibraryEntry] {
        if let had = sorted[list], had.by == sort, had.from == entries { return had.out }
        let out = LibraryView.ordered(entries, by: sort)
        sorted[list] = (entries, sort, out)
        sorts += 1
        return out
    }

    /// `LibraryEntry.beside`, which sorts too.
    public func beside(_ own: [LibraryEntry], _ others: [LibraryEntry], list: String) -> [LibraryEntry] {
        if let had = merged[list], had.own == own, had.others == others { return had.out }
        let out = LibraryEntry.beside(own, others)
        merged[list] = (own, others, out)
        return out
    }
}

/// What the page's controls are set to.
public struct LibraryView: Hashable, Sendable {
    public var kind = LibraryKind.all
    public var text = ""
    public var sort = LibrarySort.recent
    /// Leaves out what was watched or started.
    public var hideWatched = false
    /// By when it was added: Today, This week, … Off, one list.
    public var byDate = true
    /// The history as pictures of its episodes.
    public var episodes = false

    public init(kind: LibraryKind = .all, text: String = "", sort: LibrarySort = .recent, hideWatched: Bool = false, byDate: Bool = true) {
        self.kind = kind; self.text = text; self.sort = sort; self.hideWatched = hideWatched; self.byDate = byDate
    }

    /// The profile's own sort (`librarySort`).
    public init(settings: JSON.Object?) { sort = settings?.content("librarySort").flatMap(LibrarySort.init) ?? .recent }

    public func shows(_ e: LibraryEntry) -> Bool {
        if hideWatched && e.started { return false }
        if kind != .all && e.isMovie != (kind == .movie) { return false }
        let q = text.trimmed.lowercased()
        return q.isEmpty || e.item.name.lowercased().contains(q)
    }

    public func groups(_ entries: [LibraryEntry], clock: BrowseClock = BrowseClock()) -> [LibraryGroup] {
        groups(ordered: Self.ordered(entries, by: sort), clock: clock)
    }

    /// The whole list as a sort has it. What the other controls leave out changes nothing about the order.
    static func ordered(_ entries: [LibraryEntry], by sort: LibrarySort) -> [LibraryEntry] {
        switch sort {
        case .title: entries.stableSorted { $0.item.name.compare($1.item.name, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) == .orderedAscending }
        case .year: entries.stableSorted { $0.year ?? 0 > $1.year ?? 0 }
        case .recent: entries.stableSorted { $0.date ?? .min > $1.date ?? .min }
        }
    }

    /// Of a list that is in this sort's order already (`LibraryOrder`).
    public func groups(ordered entries: [LibraryEntry], clock: BrowseClock = BrowseClock()) -> [LibraryGroup] {
        let shown = entries.filter(shows)
        if shown.isEmpty { return [] }
        switch sort {
        case .title: return [LibraryGroup(title: "A to Z", items: shown)]
        case .year: return [LibraryGroup(title: "By year", items: shown)]
        case .recent where !byDate: return [LibraryGroup(title: "Everything", items: shown)]
        case .recent:
            var order: [(rank: Int, title: String)] = [], of: [String: [LibraryEntry]] = [:]
            for e in shown {
                let b = Self.bucket(e.date, clock)
                if of[b.title] == nil { order.append(b) }
                of[b.title, default: []].append(e)
            }
            return order.stableSorted { $0.rank < $1.rank }.map { LibraryGroup(title: $0.title, items: of[$0.title]!) }
        }
    }

    private static func bucket(_ ms: Int?, _ clock: BrowseClock) -> (rank: Int, title: String) {
        guard let ms else { return (1000, "No date") }
        let days = Double(clock.now() - ms) / Double(dayLength)
        if days < 1 { return (0, "Today") }
        if days < 7 { return (1, "This week") }
        if days < 30 { return (2, "This month") }
        let year = clock.wall(ms).year
        return (10 + clock.wall().year - year, String(year))
    }

    /// How many of each kind there are, whatever the controls say.
    public static func counts(_ entries: [LibraryEntry]) -> [LibraryKind: Int] {
        let films = entries.count(where: \.isMovie)
        return [.all: entries.count, .movie: films, .series: entries.count - films]
    }
}
