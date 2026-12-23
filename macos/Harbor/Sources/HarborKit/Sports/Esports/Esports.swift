import Foundation

/// Esports as its open sources have it (esports-feeds.ts and what it uses).
public enum Esports {
    public enum Title: String, CaseIterable, Codable, Sendable {
        case dota2, lol, valorant, cs2, rocketleague
        public var league: String { switch self { case .dota2: "DOTA2"; case .lol: "LOL"; case .valorant: "VALORANT"; case .cs2: "CS2"; case .rocketleague: "RLCS" } }
        /// `legacyEsportsMatch`: the title an event's league belongs to.
        public init?(league tag: String) {
            switch JS.uppercased(tag) {
            case "DOTA2": self = .dota2
            case "CS2", "CSGO": self = .cs2
            case "LOL", "LCK", "LEC", "LPL": self = .lol
            case "VALORANT": self = .valorant
            case "RLCS": self = .rocketleague
            default: return nil
            }
        }
        public func info(_ data: SportsData = .current) -> SportsData.EsportsTitle? { data.esports.first { $0.id == rawValue } }
        var source: String {
            switch self {
            case .lol: "https://lolesports.com/en-US/schedule"
            case .valorant: "https://valorantesports.com/en-US/schedule"
            case .dota2: "https://www.opendota.com/matches"
            case .cs2: "https://bo3.gg/matches/current"
            case .rocketleague: "https://blast.tv/rl"
            }
        }
    }
    public struct Stream: Codable, Hashable, Sendable, Identifiable {
        public var title: String, url: String
        /// twitch, youtube or kick.
        public var platform: String
        public var id: String { url }
    }
    public struct Team: Codable, Hashable, Sendable {
        public var id: String, name: String
        public var code: String?, logo: String?
        public var score: Int?
        public var winner: Bool?
    }
    public struct Event: Codable, Hashable, Sendable { public var id: String, name: String; public var logo: String?, stage: String? }
    public struct Match: Codable, Hashable, Sendable, Identifiable {
        public var matchId: String
        public var title: Title
        public var state: SportsGame.State
        public var startMs: Int
        /// When the source last heard of it, for what is live.
        public var updatedMs: Int?
        public var event: Event
        public var teams: [Team]
        public var bestOf: Int?
        public var streams: [Stream] = []
        public var page: String
        public var id: String { "\(title.rawValue):\(matchId)" }

        /// `esportsSportsGame`: by the match, so that two of one tournament have a reminder each.
        public var game: SportsGame {
            func side(_ t: Team) -> SportsSide { SportsSide(id: t.id, name: t.name, abbr: t.code?.nilIfEmpty ?? t.name, logo: t.logo ?? "", score: t.score.map(String.init) ?? "", winner: t.winner ?? false) }
            var g = SportsGame(eventId: matchId, league: title.league, state: state, home: side(teams[0]), away: side(teams[1]), startMs: startMs)
            g.source = title == .dota2 ? "opendota" : "esports-arena"
            g.context = SportsContext(id: matchId, name: event.name, round: event.stage ?? "", draw: "", venue: "", major: false)
            return g
        }
        /// The event of the general schedules as a match, for what no feed has.
        public init?(_ g: SportsGame) {
            guard let t = Title(league: g.league) else { return nil }
            func side(_ s: SportsSide) -> Team { Team(id: s.id, name: s.name, code: s.abbr, logo: s.logo.nilIfEmpty, score: Int(s.score), winner: s.winner) }
            self.init(matchId: g.eventId, title: t, state: g.state, startMs: g.startMs, event: Event(id: g.context?.id ?? g.eventId, name: g.context?.name.nilIfEmpty ?? t.info()?.name ?? "", stage: g.context?.round), teams: [side(g.home), side(g.away)],
                      page: t == .dota2 && Esports.digits.test(g.eventId) ? "https://www.opendota.com/matches/\(g.eventId)" : t.info()?.officialUrl ?? t.source)
        }
        /// Where a broadcast of it can be looked for, when its source names none.
        public var searches: [(site: String, url: String)] {
            let name = title.info()?.name ?? ""
            return [("Twitch", "https://www.twitch.tv/search?term=\(JS.encodeURIComponent("\(teams[0].name) \(teams[1].name) \(name)"))"),
                    ("YouTube", "https://www.youtube.com/results?search_query=\(JS.encodeURIComponent("\(teams[0].name) vs \(teams[1].name) \(name)"))")]
        }
        init(matchId: String, title: Title, state: SportsGame.State, startMs: Int, updatedMs: Int? = nil, event: Event, teams: [Team], bestOf: Int? = nil, streams: [Stream] = [], page: String) {
            self.matchId = matchId; self.title = title; self.state = state; self.startMs = startMs; self.updatedMs = updatedMs; self.event = event; self.teams = teams; self.bestOf = bestOf; self.streams = streams; self.page = page
        }
    }
    public struct Feed: Sendable, Hashable {
        public var title: Title
        public var matches: [Match]
        public var fetchedAt: Int
        /// Didn't answer: what is shown is from before, if anything.
        public var failed = false
        public var partial = false
        var cups: [CupFacts] = []
    }

    static let digits = JSRegex(#"^\d+$"#)
    static let slug = JSRegex(#"^[a-z0-9-]+$"#)
    private static let minute = 60_000, day = 86_400_000

    // MARK: Values

    static func text(_ v: JSON?) -> String { switch v { case .string(let s): JS.trim(s); case .number: v?.text ?? ""; default: "" } }
    static func number(_ v: JSON?) -> Double? { v == nil || v == .null || v?.string == "" ? nil : ESPNParse.number(v).flatMap { $0.isFinite ? $0 : nil } }
    static func whole(_ v: JSON?) -> Int? { number(v).flatMap { Int(exactly: $0) } }
    static func image(_ v: JSON?) -> String? {
        let t = text(v)
        return ESPNParse.httpsURL(t.hasPrefix("http://static.lolesports.com/") ? "https" + t.dropFirst(4) : t)?.text
    }
    static func date(_ v: JSON?) -> Int? { JS.parseDate(text(v), timeZone: .gmt).map { Int($0) } }

    /// `currentEsportsMatches`: time alone never makes a match live, only its source does.
    public static func current(_ all: [Match], now: Int) -> [Match] {
        let rank: [SportsGame.State: Int] = [.pre: 0, .live: 1, .post: 2], order: [SportsGame.State: Int] = [.live: 0, .pre: 1, .post: 2]
        var kept: [String: Match] = [:], ids: [String] = []
        for m in all {
            guard !m.matchId.isEmpty, m.teams.count == 2, !m.teams.contains(where: { $0.name.isEmpty }) else { continue }
            switch m.state {
            case .pre: if m.startMs < now || m.startMs > now + 30 * day { continue }
            case .post: if m.startMs < now - 2 * day || m.startMs > now { continue }
            case .live:
                if m.startMs < now - 720 * minute || m.startMs > now + 5 * minute { continue }
                if let u = m.updatedMs, now - u > 5 * minute || u > now + minute { continue }
            }
            if let had = kept[m.id] { if rank[m.state]! < rank[had.state]! { continue } } else { ids.append(m.id) }
            kept[m.id] = m
        }
        return Array(ids.compactMap { kept[$0] }.stableSorted { a, b in
            a.state != b.state ? order[a.state]! < order[b.state]! : a.state == .post ? a.startMs > b.startMs : a.startMs < b.startMs
        }.prefix(240))
    }

    // MARK: Where a broadcast may lead

    private static let channel = JSRegex(#"^\/([a-zA-Z0-9_]{1,25})\/?$"#), kick = JSRegex(#"^\/([a-zA-Z0-9_-]{1,64})\/?$"#), video = JSRegex(#"^[a-zA-Z0-9_-]{11}$"#), within = JSRegex(#"^\/(?:live|embed)\/[a-zA-Z0-9_-]{11}(?:\/|$)"#)
    private static let doors: Set<String> = ["directory", "search", "videos", "downloads", "settings", "login", "signup"]

    /// `esportsEmbedUrl` as a gate: only a channel or a film of the three hosts.
    static func isAllowed(_ s: Stream) -> Bool {
        guard let u = ESPNParse.httpsURL(s.url) else { return false }
        let host = u.hostname.hasPrefix("www.") ? String(u.hostname.dropFirst(4)) : u.hostname
        switch s.platform {
        case "twitch": return host == "twitch.tv" && channel.test(u.path) && !doors.contains(JS.lowercased(u.path.replacingOccurrences(of: "/", with: "")))
        case "kick": return host == "kick.com" && kick.test(u.path)
        case "youtube":
            if host == "youtu.be" { return video.test(String(u.path.dropFirst())) }
            return ["youtube.com", "youtube-nocookie.com"].contains(host) && (u.parameter("v").map { video.test($0) } == true || within.test(u.path))
        default: return false
        }
    }
    static func allowed(_ all: [Match]) -> [Match] { all.map { m in var m = m; m.streams = Array(m.streams.filter(isAllowed).prefix(12)); return m } }

    // MARK: Which of them the first page shows

    /// `esportsRailGames`: the titles among the leagues followed; nil for all.
    public static func titles(_ leagues: [String]?) -> [Title] {
        guard let leagues else { return Title.allCases }
        var seen = Set<Title>()
        return leagues.compactMap { ["DOTA2", "CS2", "VALORANT", "LCK", "LEC", "LPL", "RLCS"].contains($0) ? Title(league: $0) : nil }.filter { seen.insert($0).inserted }
    }

    /// `esportsRailMatches`: live, then what is next with every title early in the row, or else the latest results.
    public static func rail(_ feeds: [Feed], leagues: [String]?, now: Int) -> [Match] {
        let titles = titles(leagues)
        var all: [Match] = []
        for f in feeds where titles.contains(f.title) {
            var list = f.matches.filter { $0.state != .live || (!f.failed && now - f.fetchedAt < 3 * minute) }
            if f.title == .lol, let leagues {
                // The chosen splits, unless none of them plays this week.
                let mine = list.filter { leagues.contains(JS.uppercased(JS.trim(JS.split($0.event.name, "·").first ?? ""))) }
                if !mine.isEmpty { list = mine }
            }
            all += list
        }
        let now = current(all, now: now), live = now.filter { $0.state == .live }, next = now.filter { $0.state == .pre }
        var count: [Title: Int] = [:]
        let first = next.filter { m in count[m.title, default: 0] += 1; return count[m.title]! <= 3 }, early = Set(first.map(\.id))
        let picked = live + first + next.filter { !early.contains($0.id) }
        return Array((picked.isEmpty ? now.filter { $0.state == .post } : picked).prefix(12))
    }

    // MARK: OpenDota

    static func openDota(_ rows: [JSON], live: Bool, now: Int) -> [Match] {
        current(rows.compactMap { r in
            let id = text(r["match_id"]), league = text(live ? r["league_id"] : r["leagueid"])
            guard digits.test(id), let n = Double(league), n != 0 else { return nil }
            let teams = [true, false].map { radiant in
                let side = radiant ? "radiant" : "dire"
                return Team(id: text(r[live ? "team_id_\(side)" : "\(side)_team_id"]), name: text(r[live ? "team_name_\(side)" : "\(side)_name"]), score: whole(r["\(side)_score"]), winner: live ? nil : r["radiant_win"]?.bool.map { $0 == radiant })
            }
            let updated = live ? Int((number(r["last_update_time"]) ?? 0) * 1000) : nil
            if live, updated == 0 { return nil }
            return Match(matchId: id, title: .dota2, state: live ? .live : .post, startMs: Int((number(live ? r["activate_time"] : r["start_time"]) ?? 0) * 1000), updatedMs: updated,
                         event: Event(id: league, name: text(r["league_name"]).nilIfEmpty ?? "Dota 2 · professional match"), teams: teams, page: "https://www.opendota.com/matches/\(id)")
        }, now: now)
    }

    /// The league's own list of who shows it; its fields have no fixed names, so channels are known by their address.
    static func dotaBroadcasts(_ j: JSON) -> [Stream] {
        var out: [Stream] = []
        func walk(_ v: JSON, _ depth: Int) {
            guard out.count < 12, depth <= 6 else { return }
            if let a = v.array { for x in a.prefix(64) { walk(x, depth + 1) }; return }
            guard let o = v.object else { return }
            let label = ["name", "title", "stream_name", "broadcast_provider", "language"].lazy.compactMap { o[$0]?.string.map { JS.trim($0) }?.nilIfEmpty }.first
            for (k, x) in o {
                guard let s = x.string else { walk(x, depth + 1); continue }
                guard ["url", "link", "stream"].contains(where: { JS.lowercased(k).contains($0) }), let found = channelStream(s, label), !out.contains(where: { $0.url == found.url }) else { continue }
                out.append(found)
            }
        }
        walk(j, 0)
        return out
    }
    static func channelStream(_ raw: String, _ name: String?) -> Stream? {
        let t = JS.trim(raw)
        guard !t.isEmpty, let u = ESPNParse.httpsURL(t.contains("://") ? t : "https://\(t)") else { return nil }
        let host = u.hostname.hasPrefix("www.") ? String(u.hostname.dropFirst(4)) : u.hostname
        guard let platform = ["twitch.tv": "twitch", "player.twitch.tv": "twitch", "youtube.com": "youtube", "youtu.be": "youtube", "youtube-nocookie.com": "youtube", "kick.com": "kick"][host] else { return nil }
        let own = host == "player.twitch.tv" ? u.parameter("channel") ?? "" : JS.split(u.path, "/").dropFirst().first ?? ""
        let s = platform == "twitch" ? Stream(title: name ?? own, url: "https://www.twitch.tv/\(own)", platform: platform) : Stream(title: name ?? (platform == "kick" ? "Kick" : "YouTube"), url: u.text, platform: platform)
        return isAllowed(s) ? s : nil
    }

    // MARK: Bo3.gg

    static func bo3Address(_ title: Title, _ states: [String]) -> String {
        let q = [("filter[matches.discipline_id][eq]", title == .cs2 ? "1" : "4"), ("filter[matches.status][in]", states.joined(separator: ",")), ("sort", states == ["finished"] ? "-start_date" : "start_date"), ("page[limit]", "100"), ("with", "teams,tournament,streams,stage,round")]
        return "https://api.bo3.gg/api/v1/matches?" + q.map { "\(JS.encodeURIComponent($0))=\(JS.encodeURIComponent($1))" }.joined(separator: "&")
    }
    static func streams(_ v: JSON?) -> [Stream] {
        (v?.array ?? []).compactMap { r -> (Stream, Double)? in
            guard r["blocked"]?.bool != true, let platform = [1: "twitch", 2: "youtube", 3: "kick"][whole(r["platform"]) ?? 0] ?? Self.platform(text(r["raw_url"])) else { return nil }
            let name = text(r["name"]), language = JS.uppercased(text(r["language"]))
            let s = Stream(title: [name, language].filter { !$0.isEmpty }.joined(separator: " · ").nilIfEmpty ?? ["twitch": "Twitch", "youtube": "YouTube", "kick": "Kick"][platform]!, url: text(r["raw_url"]), platform: platform)
            return isAllowed(s) ? (s, (r["official"]?.bool == true ? 1e9 : 0) + (number(r["viewers_number"]) ?? 0)) : nil
        }.stableSorted { $0.1 > $1.1 }.prefix(12).map(\.0)
    }
    private static func platform(_ address: String) -> String? {
        guard let h = ESPNParse.httpsURL(address)?.hostname else { return nil }
        return h.hasSuffix("twitch.tv") ? "twitch" : h.hasSuffix("kick.com") ? "kick" : h.hasSuffix("youtube.com") || h == "youtu.be" ? "youtube" : nil
    }
    /// nil when it answers something else than was asked.
    static func bo3(_ j: JSON, _ title: Title, _ states: [String], now: Int) -> [Match]? {
        guard let rows = j["results"]?.array, number(j["total"]?["count"]) != nil else { return nil }
        let known: [String: SportsGame.State] = ["current": .live, "upcoming": .pre, "finished": .post]
        var out: [Match] = []
        for r in rows {
            let status = text(r["status"])
            guard whole(r["discipline_id"]) == (title == .cs2 ? 1 : 4), known[status] == nil || states.contains(status) else { return nil }
            let id = text(r["id"]), name = text(r["slug"])
            guard let state = known[status], digits.test(id), slug.test(name), let start = date(r["start_date"]) else { continue }
            let t = r["tournament"], isTournament = digits.test(text(t?["id"])) && !text(t?["name"]).isEmpty, event = isTournament ? text(t?["name"]) : ""
            var stage = text(r["stage"]?["title"])
            if !event.isEmpty, JS.lowercased(stage).hasPrefix(JS.lowercased(event)) { stage = JS.trim(String(stage.dropFirst(event.count))) }
            let teams = [1, 2].map { n -> Team in
                let team = r["team\(n)"], own = text(team?["id"]).nilIfEmpty ?? text(r["team\(n)_id"])
                return Team(id: own, name: text(team?["name"]), logo: image(team?["image_url"]), score: state == .pre ? nil : whole(r["team\(n)_score"]), winner: JS.truthy(r["winner_team_id"]) ? text(r["winner_team_id"]) == own : nil)
            }
            out.append(Match(matchId: id, title: title, state: state, startMs: start, event: Event(id: isTournament ? text(t?["id"]) : "", name: event, logo: image(t?["image_url"]), stage: [stage, text(r["round"]?["name"])].filter { !$0.isEmpty }.joined(separator: " · ")),
                             teams: teams, bestOf: whole(r["bo_type"]), streams: streams(r["streams"]), page: "https://bo3.gg/matches/\(name)"))
        }
        return current(out, now: now)
    }
}
