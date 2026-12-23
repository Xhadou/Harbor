import Foundation

/// A team or athlete's team someone follows.
public struct SportsTeam: Codable, Hashable, Sendable, Identifiable {
    public var teamId: String
    public var leagueKey: String
    public var group: String
    public var name: String
    public var abbr: String
    public var logo: String
    public var shortName: String?
    public var aliases: [String]?
    public var id: String { "\(leagueKey):\(teamId)" }
    enum CodingKeys: String, CodingKey { case teamId = "id", leagueKey, group, name, abbr, logo, shortName, aliases }

    public init(teamId: String, leagueKey: String, group: String, name: String, abbr: String = "", logo: String = "", shortName: String? = nil, aliases: [String]? = nil) {
        self.teamId = teamId; self.leagueKey = leagueKey; self.group = group; self.name = name; self.abbr = abbr; self.logo = logo
        self.shortName = shortName; self.aliases = aliases
    }

    public func matches(_ query: String) -> Bool {
        let q = SportsText.search(query)
        return ([name, shortName ?? "", abbr] + (aliases ?? [])).contains { SportsText.search($0).contains(q) }
    }

    /// `sameSide`: by the short letters, or the whole name.
    func isSide(_ s: SportsSide) -> Bool {
        if !abbr.isEmpty, !s.abbr.isEmpty, JS.uppercased(abbr) == JS.uppercased(s.abbr) { return true }
        return !name.isEmpty && JS.lowercased(name) == JS.lowercased(s.name)
    }
    /// An organisation's squads share its name: one of esports is only in games of its own title.
    public func isIn(_ g: SportsGame) -> Bool {
        if let title { return Esports.Title(league: g.league) == title && [g.home, g.away].contains { $0.id == teamId || (!name.isEmpty && JS.lowercased($0.name) == JS.lowercased(name)) } }
        return isSide(g.home) || isSide(g.away)
    }

    public enum Outcome: String, Sendable { case win, draw, loss }
    public func outcome(_ g: SportsGame) -> Outcome? {
        guard g.state == .post else { return nil }
        let (own, other) = isSide(g.home) ? (g.home, g.away) : (g.away, g.home)
        if own.winner { return .win }
        if other.winner { return .loss }
        guard !own.score.isEmpty, !other.score.isEmpty, let a = ESPNParse.number(.string(own.score)), let b = ESPNParse.number(.string(other.score)) else { return nil }
        return a == b ? .draw : a > b ? .win : .loss
    }
    /// The last few results, oldest first.
    public func form(_ games: [SportsGame], _ size: Int = 5) -> [Outcome] {
        games.filter { $0.state == .post }.stableSorted { $0.startMs > $1.startMs }.prefix(size).compactMap(outcome).reversed()
    }
}

/// What a profile follows (favourites.ts), as the released apps keep it: fields they don't know stay.
public struct SportsFavourites: Hashable, Sendable {
    public var personalized = false
    public var leagues: [String] = []
    public var teams: [SportsTeam] = []
    /// The first team of each sport.
    public var home: [String: String] = [:]
    private var raw = JSON.Object()

    public init() {}

    init(_ text: String?, _ data: SportsData) {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object else { return }
        raw = o
        personalized = o["personalized"]?.bool == true
        leagues = (o["leagues"]?.array ?? []).compactMap { $0.string?.nilIfEmpty }
        var seen = Set<String>()
        teams = (o["teams"]?.array ?? []).compactMap { r in
            func s(_ k: String) -> String { r[k]?.string ?? "" }
            guard !s("id").isEmpty, !s("leagueKey").isEmpty, seen.insert("\(s("leagueKey")):\(s("id"))").inserted else { return nil }
            return SportsTeam(teamId: s("id"), leagueKey: s("leagueKey"), group: s("group").nilIfEmpty ?? data.anyLeague(s("leagueKey"))?.group ?? "", name: s("name"), abbr: s("abbr"), logo: s("logo"))
        }
        for (k, v) in o["home"]?.object ?? .init() { if let id = v.string?.nilIfEmpty { home[k] = id } }
    }

    var text: String {
        var o = raw
        o["leagues"] = .array(leagues.map(JSON.string))
        o["teams"] = .array(teams.map { t in
            ["id": .string(t.teamId), "leagueKey": .string(t.leagueKey), "group": .string(t.group), "name": .string(t.name), "abbr": .string(t.abbr), "logo": .string(t.logo)]
        })
        o["home"] = .object(JSON.Object(home.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) }))
        o["personalized"] = .bool(personalized)
        return JSON.object(o).serialized
    }

    public func has(_ t: SportsTeam) -> Bool { teams.contains { $0.id == t.id } }
    public func has(league: String) -> Bool { leagues.contains(league) }
    public func isHome(_ t: SportsTeam) -> Bool { home[t.group] == t.teamId }
    public func follows(_ g: SportsGame) -> Bool { teams.contains { $0.isIn(g) } }

    public var ordered: [SportsTeam] {
        teams.stableSorted { a, b in
            if isHome(a) != isHome(b) { return isHome(a) }
            let g = JS.localeCompare(a.group, b.group)
            return g == .orderedSame ? JS.localeBefore(a.name, b.name) : g == .orderedAscending
        }
    }

    public mutating func toggle(_ t: SportsTeam) {
        if has(t) {
            teams.removeAll { $0.id == t.id }
            if isHome(t) { home[t.group] = nil }
        } else { teams.append(t) }
    }
    public mutating func toggle(league: String) { if has(league: league) { leagues.removeAll { $0 == league } } else { leagues.append(league) } }
    public mutating func toggleHome(_ t: SportsTeam) {
        if isHome(t) { home[t.group] = nil; return }
        home[t.group] = t.teamId
        if !has(t) { teams.append(t) }
    }
}

/// A reminder of an event, in the released app's shape (reminder-state.ts, reminders.ts).
public struct SportsReminder: Hashable, Sendable, Identifiable {
    public var id: String, name: String, league: String
    public var startMs: Int
    public var leadMinutes: Int
    /// The day is known, the time isn't yet.
    public var awaitingStartTime = false
    public var channels: [String]
    public var sent: [String: Int] = [:]
    public var attempted: [String: Int] = [:]
    public var failed: [String] = []
    /// When this Mac said it.
    public var shownAt: Int?
    private var raw = JSON.Object()

    public static let leads = [5, 15, 60, 1440]
    public static func id(_ g: SportsGame) -> String { "\(g.source?.nilIfEmpty ?? "espn"):\(g.league):\((g.context?.id).flatMap(\.nilIfEmpty) ?? g.eventId)" }

    public init(_ g: SportsGame, lead: Int, channels: [String]) {
        id = Self.id(g); name = g.title; league = g.league; startMs = g.startMs; leadMinutes = lead; self.channels = channels
        awaitingStartTime = g.dateOnly != nil
    }

    init?(_ j: JSON, now: Int) {
        guard let o = j.object, let id = o["id"]?.string, let name = o["name"]?.string, let start = o["startMs"]?.double, let lead = o["leadMinutes"]?.double, let channels = o["channels"]?.array?.map(\.string),
              channels.allSatisfy({ $0 == "discord" || $0 == "telegram" }), let sent = o["sent"]?.object, let tried = o["attempted"]?.object, let failed = o["failed"]?.array else { return nil }
        self.id = id; self.name = name; league = o["league"]?.string ?? ""; startMs = Int(start); leadMinutes = Int(lead); self.channels = channels.compactMap { $0 }
        awaitingStartTime = o["awaitingStartTime"]?.bool == true
        guard awaitingStartTime || startMs > now - 7 * 86_400_000 else { return nil }
        for (k, v) in sent { self.sent[k] = v.int }
        for (k, v) in tried { attempted[k] = v.int }
        self.failed = failed.compactMap(\.string)
        shownAt = o["shownAt"]?.int
        raw = o
    }

    var json: JSON {
        var o = raw
        func times(_ d: [String: Int]) -> JSON { .object(JSON.Object(d.sorted { $0.key < $1.key }.map { ($0.key, JSON($0.value)) })) }
        o["id"] = .string(id); o["name"] = .string(name); o["league"] = .string(league); o["startMs"] = JSON(startMs); o["leadMinutes"] = JSON(leadMinutes)
        o["awaitingStartTime"] = awaitingStartTime ? true : nil
        o["channels"] = .array(channels.map(JSON.string)); o["sent"] = times(sent); o["attempted"] = times(attempted); o["failed"] = .array(failed.map(JSON.string))
        o["shownAt"] = shownAt.map { JSON($0) }
        return .object(o)
    }

    private func isDue(_ now: Int) -> Bool { !awaitingStartTime && now >= startMs - leadMinutes * 60_000 && now <= startMs + 600_000 }
    /// `dueReminderChannels`
    public func due(_ now: Int) -> [String] { isDue(now) ? channels.filter { (sent[$0] ?? 0) == 0 && now - (attempted[$0] ?? 0) >= 60_000 } : [] }
    public func isDueHere(_ now: Int) -> Bool { isDue(now) && shownAt == nil }

    /// The schedule moved: say it again at the new time.
    public mutating func follow(_ g: SportsGame) -> Bool {
        guard g.state == .pre else { return false }
        if g.dateOnly != nil { defer { awaitingStartTime = true }; return !awaitingStartTime }
        guard g.savedAt == nil, g.startMs > 0, awaitingStartTime || g.startMs != startMs else { return false }
        startMs = g.startMs; awaitingStartTime = false; sent = [:]; attempted = [:]; failed = []; shownAt = nil
        return true
    }
}

/// The answer to the notice, kept on this Mac (consent.ts).
public enum SportsConsent: String, Sendable {
    case unknown, accepted, declined
    static let key = "harbor-sports-consent"

    static func read(_ text: String?) -> SportsConsent {
        guard let o = text.flatMap({ try? JSON(parsing: $0) }), o["version"]?.int == 1, let s = o["status"]?.string.flatMap(SportsConsent.init) else { return .unknown }
        let at = s == .accepted ? o["acceptedAt"]?.string : s == .declined ? o["declinedAt"]?.string : nil
        return s == .unknown || at.flatMap { JS.parseDate($0, timeZone: .gmt) } != nil ? s : .unknown
    }
    func text(now: Int) -> String {
        var o: JSON.Object = ["version": 1, "status": .string(rawValue)]
        if self == .accepted { o["acceptedAt"] = .string(isoOf(now)) }
        if self == .declined { o["declinedAt"] = .string(isoOf(now)) }
        return JSON.object(o).serialized
    }
}

/// What a profile keeps for Sports, on this Mac, under the released app's names.
public struct SportsStores: Sendable {
    let store: any Store
    let profile: String
    public init(_ store: any Store, profile: String) { self.store = store; self.profile = profile }

    static let favouritesKey = "harbor.sports.favourites.v1", remindersKey = "harbor.sports.reminders.v1"
    private func read(_ key: String) -> String? { store.string("\(key).\(profile)") }

    public func favourites(_ data: SportsData = .current) -> SportsFavourites { SportsFavourites(read(Self.favouritesKey), data) }
    public func save(_ f: SportsFavourites) { store.set(f.text, for: "\(Self.favouritesKey).\(profile)") }
    public func reminders(now: Int = nowMs()) -> [SportsReminder] {
        Array((read(Self.remindersKey).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { SportsReminder($0, now: now) }.suffix(200))
    }
    public func save(_ r: [SportsReminder]) { store.set(JSON.array(r.suffix(200).map(\.json)).serialized, for: "\(Self.remindersKey).\(profile)") }
    /// A profile that is gone.
    public func forget() { for k in [Self.favouritesKey, Self.remindersKey] { store.remove("\(k).\(profile)") } }
    public var consent: SportsConsent { SportsConsent.read(store.string(SportsConsent.key)) }
    public func set(_ c: SportsConsent, now: Int = nowMs()) { store.set(c.text(now: now), for: SportsConsent.key) }
}

/// Which channels a league is watched on, and the stream someone gave an event (source-store.ts). Kept with the
/// secrets: a stream's address can hold a token.
public struct SportsSources: Hashable, Sendable {
    public struct Stream: Hashable, Sendable {
        public var url: String, kind: String, page: String, title: String, poster: String
        public var headers: [String: String]
        public init(url: String, kind: String, page: String = "", title: String = "", poster: String = "", headers: [String: String] = [:]) {
            self.url = url; self.kind = kind; self.page = page; self.title = title; self.poster = poster; self.headers = headers
        }
    }
    static let key = "harbor.sports.sources.v1"
    public private(set) var channels: [String: [String]] = [:]
    public private(set) var streams: [String: Stream] = [:]

    public init(_ secrets: any Store) {
        guard let o = secrets.string(Self.key).flatMap({ try? JSON(parsing: $0) })?.object else { return }
        // Its first shape was the channels alone.
        let whole = o["channels"] != nil || o["streams"] != nil
        for (league, ids) in (whole ? o["channels"]?.object : o) ?? .init() { channels[league] = ids.array?.compactMap(\.string) }
        for (game, s) in whole ? o["streams"]?.object ?? .init() : .init() {
            guard let url = s["url"]?.string else { continue }
            func t(_ k: String) -> String { s[k]?.string ?? "" }
            streams[game] = Stream(url: url, kind: t("kind"), page: t("page"), title: t("title"), poster: t("poster"), headers: Dictionary((s["headers"]?.object ?? .init()).compactMap { k, v in v.string.map { (k, $0) } }) { $1 })
        }
    }

    public func save(_ secrets: any Store) {
        let c = channels.sorted { $0.key < $1.key }.map { ($0.key, JSON.array($0.value.map(JSON.string))) }
        let s = streams.sorted { $0.key < $1.key }.map { id, s -> (String, JSON) in
            var o: JSON.Object = ["url": .string(s.url), "kind": .string(s.kind), "page": .string(s.page), "title": .string(s.title), "poster": .string(s.poster)]
            if !s.headers.isEmpty { o["headers"] = .object(JSON.Object(s.headers.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) })) }
            return (id, .object(o))
        }
        secrets.set(JSON.object(["channels": .object(JSON.Object(c)), "streams": .object(JSON.Object(s))]).serialized, for: Self.key)
    }

    public mutating func toggle(_ channel: String, league: String) {
        var ids = channels[league] ?? []
        if let at = ids.firstIndex(of: channel) { ids.remove(at: at) } else { ids.append(channel) }
        channels[league] = ids.isEmpty ? nil : ids
    }
    public mutating func set(_ stream: Stream?, game: String) { streams[game] = stream }
}

/// The API-Sports key: a sign-in like the trackers', each profile its own or the primary's (api-credentials.ts).
public enum SportsKey { public static let key = "harbor.sports.api-sports.v1" }

extension Trackers {
    private func sportsOwner(_ profile: String) -> String { source(profile, SportsKey.key) == "primary" ? primaryProfile ?? profile : profile }
    public func sportsKey(_ profile: String) -> String { JS.trim(kept(sportsOwner(profile), SportsKey.key) ?? "") }
    public func borrowsSportsKey(_ profile: String) -> Bool { sportsOwner(profile) != profile }
    public func setSportsKey(_ profile: String, _ value: String) {
        guard !borrowsSportsKey(profile), sportsKey(profile) != JS.trim(value) else { return }
        keep(profile, SportsKey.key, JS.trim(value).nilIfEmpty)
    }
}

extension SportsReminder {
    /// `reminderMessage`
    public func message(now: Int, locale: Locale, zone: TimeZone = .autoupdatingCurrent) -> String {
        let min = max(0, (startMs - now + 59_999) / 60_000)
        let f = DateFormatter()
        f.locale = locale; f.timeZone = zone; f.dateStyle = .medium; f.timeStyle = .short
        return "Harbor Sports · \(league)\n\(name)\n\(min > 0 ? "Starts in \(min) minutes" : "Starting now")\n\(f.string(from: Date(timeIntervalSince1970: Double(startMs) / 1000)))\nWatch through your authorized provider or connected sources."
    }
}

extension SportsSources.Stream {
    /// The address of a stream itself, told by how it ends (stream-resolver.ts `kindOf`).
    public init?(address raw: String) {
        let text = JS.trim(raw), whole = text.contains("://") ? text : "https://\(text)"
        guard text.length <= 2000, let u = WebURL(whole), ["http", "https"].contains(u.scheme), !u.hostname.isEmpty else { return nil }
        let plain = String(whole.prefix { $0 != "#" })
        func ends(_ pattern: String) -> Bool { JSRegex(#"\.(?:\#(pattern))(?:[?#]|$)"#, "i").test(plain) }
        guard let kind = ends("m3u8?") ? "hls" : ends("mpd") ? "dash" : ends("mp4|m4v|webm|mkv|mov|ts|flv|ogv") ? "file" : nil else { return nil }
        self.init(url: plain, kind: kind, page: plain)
    }
}
