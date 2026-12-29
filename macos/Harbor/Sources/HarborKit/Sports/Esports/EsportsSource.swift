import Foundation

/// What is known of one match beyond its score: who shows it, the maps, the players (esports-cs-detail.ts, esports-map-data.ts).
public struct EsportsDetail: Codable, Hashable, Sendable {
    public struct Player: Codable, Hashable, Sendable, Identifiable {
        public var id: String, name: String
        /// The hero played, or the person's full name.
        public var note: String?
        public var image: String?
        public var home: Bool
        public var figures: [TeamProfile.Fact] = []
        /// Of somebody with a record of their own, or a page at the source.
        public var accountId: String?, page: String?
    }
    public struct Map: Codable, Hashable, Sendable, Identifiable { public var id: String, name: String; public var state: String; public var scores: [Int?] }
    public var players: [Player] = []
    public var maps: [Map] = []
    public var streams: [Esports.Stream] = []
    /// The squad of today, for a match nobody has figures of yet.
    public var currentSquad = false
    public init() {}
}

public actor EsportsSource {
    private let http: SportsHTTP
    private let now: @Sendable () -> Int
    private var feeds: [Esports.Title: Esports.Feed] = [:], running: [Esports.Title: Task<Esports.Feed, Never>] = [:]
    private var kept: [String: (at: Int, value: JSON)] = [:]
    private var ranked: (at: Int, value: Esports.Rankings)?
    private static let api = "https://api.opendota.com/api", bo3 = "https://api.bo3.gg/api", teams = "\(api)/teams"

    init(_ http: SportsHTTP, now: @escaping @Sendable () -> Int) { self.http = http; self.now = now }

    private func json(_ url: String, keep: Int) async -> JSON? {
        if let hit = kept[url], now() - hit.at < keep { return hit.value }
        guard let j = await http.jsonOrNil(url, seconds: 10) else { return nil }
        kept[url] = (now(), j)
        if kept.count > 40, let old = kept.min(by: { $0.value.at < $1.value.at }) { kept[old.key] = nil }
        return j
    }

    // MARK: Schedules

    public func feed(_ t: Esports.Title, force: Bool = false) async -> Esports.Feed {
        if !force, let had = feeds[t], !had.failed, now() - had.fetchedAt < 60_000 { return had }
        if let r = running[t] { return await r.value }
        let task = Task { await self.load(t) }
        running[t] = task
        defer { running[t] = nil }
        return await task.value
    }

    private func load(_ t: Esports.Title) async -> Esports.Feed {
        var partial = false
        let found: [Esports.Match]? = switch t {
        case .lol, .valorant: try? await EsportsPages.riot(http.text(t.source, seconds: 10), t, now: now())
        case .rocketleague: try? await EsportsPages.blast(http.text(t.source, seconds: 10), now: now())
        case .cs2: await counterStrike(&partial)
        case .dota2: await dota(&partial)
        }
        let at = now()
        guard let found else {
            var old = feeds[t] ?? .init(title: t, matches: [], fetchedAt: at)
            old.failed = true
            old.matches = Esports.current(old.matches.filter { $0.state != .live }, now: at)
            feeds[t] = old
            return old
        }
        var f = Esports.Feed(title: t, matches: Esports.allowed(found), fetchedAt: at, partial: partial)
        if t == .cs2, let j = await json(Esports.bo3Address(t, ["current", "upcoming"]), keep: 60_000) { f.cups = Esports.facts(j) }
        feeds[t] = f
        return f
    }

    private func matches(_ t: Esports.Title, _ states: [String], keep: Int) async -> [Esports.Match]? {
        await json(Esports.bo3Address(t, states), keep: keep).flatMap { Esports.bo3($0, t, states, now: now()) }
    }
    private func counterStrike(_ partial: inout Bool) async -> [Esports.Match]? {
        guard let next = await matches(.cs2, ["current", "upcoming"], keep: 60_000) else { return nil }
        let done = await matches(.cs2, ["finished"], keep: 300_000)
        partial = done == nil
        return Esports.current((done ?? []) + next, now: now())
    }
    /// OpenDota has no schedule: what is to come is Bo3's.
    private func dota(_ partial: inout Bool) async -> [Esports.Match]? {
        let live = await json("\(Self.api)/live", keep: 60_000)?.array, done = await json("\(Self.api)/proMatches", keep: 300_000)?.array
        guard live != nil || done != nil else { return nil }
        partial = live == nil || done == nil
        let next = await matches(.dota2, ["upcoming"], keep: 300_000) ?? []
        let marks = await json(Self.teams, keep: 600_000)?.array ?? []
        var all = Esports.current(Esports.openDota(done ?? [], live: false, now: now()) + Esports.openDota(live ?? [], live: true, now: now()) + next, now: now())
        // Bo3 numbers teams its own way: OpenDota's number goes with the name, or none does.
        let numbers = Dictionary(marks.prefix(1000).compactMap { t in t["name"]?.string?.nilIfEmpty.map { (JS.lowercased($0), Esports.text(t["team_id"])) } }) { a, _ in a }
        for i in all.indices where all[i].page.hasPrefix("https://bo3.gg/") { for s in all[i].teams.indices { all[i].teams[s].id = numbers[JS.lowercased(all[i].teams[s].name)] ?? "" } }
        // Marks, and who shows it: once for each league, for the first few.
        let logos = Dictionary(marks.prefix(1000).compactMap { t in Esports.image(t["logo_url"]).map { (Esports.text(t["team_id"]), $0) } }) { a, _ in a }
        for i in all.indices { for s in all[i].teams.indices where all[i].teams[s].logo == nil { all[i].teams[s].logo = logos[all[i].teams[s].id] } }
        var asked = Set<String>()
        for i in all.indices where all[i].state != .post && all[i].streams.isEmpty {
            guard let l = league(all[i]), asked.contains(l) || asked.count < 4 else { continue }
            asked.insert(l)
            all[i].streams = await broadcasts(l)
        }
        return all
    }
    /// Only OpenDota's rows carry the league's own number.
    private func league(_ m: Esports.Match) -> String? { m.title == .dota2 && m.page.hasPrefix("https://www.opendota.com/matches/") && Esports.digits.test(m.event.id) && m.event.id.count <= 10 ? m.event.id : nil }
    private func broadcasts(_ league: String) async -> [Esports.Stream] {
        await json("https://www.dota2.com/webapi/IDOTA2DPC/GetLeagueData/v001/?league_id=\(league)", keep: 1_800_000).map(Esports.dotaBroadcasts) ?? []
    }

    /// An event of the schedules as its own feed has it.
    public func match(_ g: SportsGame) async -> Esports.Match? {
        guard let own = Esports.Match(g) else { return nil }
        return await feed(own.title).matches.first { $0.matchId == own.matchId } ?? own
    }

    // MARK: One match

    private static let bo3Page = JSRegex(#"^https:\/\/bo3\.gg\/matches\/([a-z0-9][a-z0-9-]{0,180})\/?$"#)

    public func detail(_ m: Esports.Match) async -> EsportsDetail? {
        switch m.title {
        case .cs2:
            let h = JSHaystack(m.page)
            guard let slug = Self.bo3Page.firstMatch(h)?.range(1).map(h.string) else { return nil }
            let base = "\(Self.bo3)/v1/matches/\(slug)"
            guard let match = await json("\(base)?with=teams,games,streams", keep: 60_000) else { return nil }
            let stats = await json("\(base)/players_stats", keep: 60_000)?.array ?? []
            var d = EsportsDetail(match, stats: stats, squads: nil)
            if d?.players.isEmpty == true {
                let ids = m.teams.map(\.id).joined(separator: ",")
                let squads = await json("\(Self.bo3)/v1/players?filter%5Bteam_id%5D%5Bin%5D=\(JS.encodeURIComponent(ids))&filter%5Bis_coach%5D%5Beq%5D=false&page%5Blimit%5D=20&with=country", keep: 300_000)
                d = EsportsDetail(match, stats: [], squads: squads?["results"]?.array)
            }
            return d
        case .dota2:
            var d = EsportsDetail()
            if let l = league(m) { d.streams = await broadcasts(l) }
            guard m.state != .pre, m.page.hasPrefix("https://www.opendota.com/matches/") else { return d }
            let raw = m.state == .live ? await json("\(Self.api)/live", keep: 45_000)?.array?.first { Esports.text($0["match_id"]) == m.matchId } : await json("\(Self.api)/matches/\(m.matchId)", keep: 3_600_000)
            guard let raw else { return d.streams.isEmpty ? nil : d }
            d.players = EsportsDetail.dota(raw, heroes: await json("\(Self.api)/constants/heroes", keep: 86_400_000) ?? .null, live: m.state == .live, now: now())
            return d
        default: return EsportsDetail()
        }
    }

    // MARK: Teams and players

    /// A team as its source has it, in the shape of any team.
    func team(_ t: SportsTeam, _ title: Esports.Title, force: Bool) async -> TeamProfile? {
        switch title {
        case .dota2:
            guard Esports.digits.test(t.teamId), t.teamId != "0" else { return nil }
            let base = "\(Self.api)/teams/\(t.teamId)"
            async let a = json(base, keep: 600_000), b = json("\(base)/players", keep: 600_000), c = json("\(base)/matches", keep: 600_000), d = json("\(Self.api)/proPlayers", keep: 600_000)
            let (one, roster, matches, people) = await (a, b, c, d)
            guard one != nil || roster != nil || matches != nil else { return nil }
            var p = EsportsRecords.team(t, one, roster: roster, people: people, matches: matches)
            p.partial = one == nil || roster == nil || matches == nil || people == nil
            return p
        case .cs2:
            guard let all = await rankings(force: force) else { return nil }
            guard let row = all.teams.first(where: { $0.id == t.teamId }) else { return await unranked(t) }
            var stats: JSON?
            if let slug = row.slug { stats = await json("\(Self.bo3)/v1/teams/\(slug)/general_stats", keep: 900_000) }
            return EsportsRecords.team(t, row, stats)
        default: return nil
        }
    }

    /// The people of a match it plays, for a team the ranking doesn't have.
    private func unranked(_ t: SportsTeam) async -> TeamProfile {
        var p = TeamProfile(name: t.name, logo: t.logo.nilIfEmpty)
        guard let m = await feed(.cs2).matches.first(where: { m in m.teams.contains { $0.id == t.teamId } }) else { return p }
        p.sourceUrls = [m.page]
        guard let d = await detail(m) else { p.partial = true; return p }
        let home = m.teams[0].id == t.teamId
        p.roster = d.players.filter { $0.home == home }.map { .init(id: $0.id, name: $0.name, image: $0.image, profileUrl: $0.page, source: "bo3") }
        return p
    }

    /// The world ranking of CS2; an earlier one when it can't be had.
    public func rankings(force: Bool = false) async -> Esports.Rankings? {
        if force { kept[Esports.rankingsAddress] = nil }
        if let r = await json(Esports.rankingsAddress, keep: 900_000).flatMap({ Esports.rankings($0, now: now()) }) { ranked = (now(), r); return r }
        guard var old = ranked, now() - old.at < 86_400_000 else { return nil }
        old.value.stale = true
        return old.value
    }
    /// Dota 2's teams; nil when OpenDota doesn't answer.
    public func rated(force: Bool = false) async -> [Esports.RatedTeam]? {
        if force { kept[Self.teams] = nil }
        return await json(Self.teams, keep: 600_000)?.array.map { Esports.rated($0, now: now()) }
    }

    func player(_ a: SportsAthlete) async -> AthleteProfile? {
        guard Esports.digits.test(a.athleteId), a.athleteId != "4294967295" else { return nil }
        let base = "\(Self.api)/players/\(a.athleteId)"
        async let who = json(base, keep: 600_000), wl = json("\(base)/wl", keep: 600_000), totals = json("\(base)/totals", keep: 600_000), last = json("\(base)/recentMatches", keep: 600_000)
        let (w, r, t, m) = await (who, wl, totals, last)
        guard w != nil || r != nil || t != nil || m != nil else { return nil }
        var p = EsportsRecords.player(a, w, r, t, m)
        p.partial = w == nil || r == nil || t == nil || m == nil
        return p
    }
}

extension EsportsDetail {
    private typealias E = Esports
    private static func count(_ v: JSON?) -> Int? { v?.int.flatMap { $0 >= 0 ? $0 : nil } }

    /// `parseDotaRoster`: heroes and what they have done so far.
    static func dota(_ m: JSON, heroes: JSON, live: Bool, now: Int) -> [Player] {
        if live {
            guard let at = m["last_update_time"]?.double.map({ Int($0 * 1000) }), now - at <= 300_000, at <= now + 60_000 else { return [] }
        }
        var seen = Set<String>(), sides = [true: 0, false: 0]
        return (m["players"]?.array ?? []).prefix(20).compactMap { p in
            let slot = count(p[live ? "team_slot" : "player_slot"])
            guard let slot, let home = live ? count(p["team"]).flatMap({ $0 == 0 ? true : $0 == 1 ? false : nil }) : slot < 128 else { return nil }
            let id = "\(home ? "home" : "away"):\(slot)"
            guard sides[home]! < 5, seen.insert(id).inserted else { return nil }
            sides[home]! += 1
            let hero = heroes[p["hero_id"]?.text ?? ""], path = JS.split(hero?["img"]?.string ?? "", "?").first ?? "", account = count(p["account_id"])
            func name(_ k: String) -> String? { p[k]?.string?.take(100).nilIfEmpty }
            return Player(id: id, name: name("name") ?? name("personaname") ?? hero?["localized_name"]?.string ?? "", note: hero?["localized_name"]?.string, image: picture.test(path) ? "https://cdn.cloudflare.steamstatic.com\(path)" : nil, home: home,
                          figures: [(trKey("Kills"), "kills"), (trKey("Deaths"), "deaths"), (trKey("Assists"), "assists")].compactMap { l, k in count(p[k]).map { .init(label: l, value: String($0)) } },
                          accountId: account.flatMap { $0 > 0 && $0 < 4_294_967_295 ? String($0) : nil })
        }
    }
    private static let picture = JSRegex(#"^\/apps\/dota2\/images\/[a-zA-Z0-9_./-]+\.png$"#), slug = JSRegex(#"^[a-z0-9][a-z0-9-]{0,180}$"#)

    static func own(_ v: JSON?) -> String? { E.image(v).flatMap { u in ["files.bo3.gg", "image-proxy.bo3.gg"].contains(WebURL(u)?.hostname ?? "") ? u : nil } }

    private static func player(_ r: JSON?, _ stats: JSON?, home: Bool) -> Player? {
        guard let r, E.digits.test(E.text(r["id"])), !E.text(r["nickname"]).isEmpty, r["is_coach"]?.bool != true else { return nil }
        var figures: [TeamProfile.Fact] = []
        for (label, key, digits) in [(trKey("Kills"), "kills", 0), (trKey("Deaths"), "death", 0), (trKey("Assists"), "assists", 0), ("ADR", "adr", 1), (trKey("First kills"), "first_kills", 0), (trKey("Headshots"), "headshots", 0), (trKey("Damage"), "damage", 0), (trKey("Trade kills"), "trade_kills", 0)] {
            if let v = E.number(stats?[key]), v >= 0 { figures.append(.init(label: label, value: JS.toFixed(v, digits))) }
        }
        if let k = E.number(stats?["kast"]), (0...1).contains(k) { figures.append(.init(label: "KAST", value: "\(JS.toFixed(k * 100, 1))%")) }
        let page = E.text(r["slug"])
        return Player(id: E.text(r["id"]), name: E.text(r["nickname"]), note: [E.text(r["first_name"]), E.text(r["last_name"])].filter { !$0.isEmpty }.joined(separator: " ").nilIfEmpty, image: own(r["image_url"]), home: home, figures: figures,
                      page: slug.test(page) ? "https://bo3.gg/players/\(page)" : nil)
    }

    /// `parseCsMatchDetail`: figures go with the team played for then; today's squads only when there are none.
    init?(_ m: JSON, stats: [JSON], squads: [JSON]?) {
        let ids = [1, 2].map { E.text(m["team\($0)"]?["id"]).nilIfEmpty ?? E.text(m["team\($0)_id"]) }
        guard E.whole(m["discipline_id"]) == 1, Self.slug.test(E.text(m["slug"])), ids.allSatisfy({ E.digits.test($0) }) else { return nil }
        var seen = Set<String>()
        for r in stats.prefix(30) {
            guard let side = ids.firstIndex(of: E.text(r["team_clan"]?["team_id"])), let p = Self.player(r["steam_profile"]?["player"], r, home: side == 0), seen.insert(p.id).inserted else { continue }
            players.append(p)
        }
        if players.isEmpty {
            for r in (squads ?? []).prefix(30) where E.whole(r["status"]) == 1 {
                guard let side = ids.firstIndex(of: E.text(r["team_id"])), let p = Self.player(r, nil, home: side == 0), seen.insert(p.id).inserted else { continue }
                players.append(p)
            }
            currentSquad = !players.isEmpty
        }
        maps = (m["games"]?.array ?? []).prefix(9).map { g -> (Double, Map) in
            let won = E.text(g["winner_team_clan"]?["team_id"]), lost = E.text(g["loser_team_clan"]?["team_id"]), name = E.text(g["map_name"])
            return (E.number(g["number"]) ?? 0, Map(id: E.text(g["id"]), name: name.hasPrefix("de_") ? String(name.dropFirst(3)) : name, state: E.text(g["status"]), scores: ids.map { $0 == won ? E.whole(g["winner_clan_score"]) : $0 == lost ? E.whole(g["loser_clan_score"]) : nil }))
        }.filter { !$0.1.id.isEmpty && !$0.1.name.isEmpty }.stableSorted { $0.0 < $1.0 }.map(\.1)
        streams = Array(E.streams(m["streams"]).prefix(5))
    }
}

/// Teams and players of esports in the shape of any other (esports-profiles.ts, esports-rankings.ts).
enum EsportsRecords {
    private typealias E = Esports
    private static func count(_ v: JSON?) -> Double? { v?.double.flatMap { $0 >= 0 ? $0 : nil } }
    private static func shown(_ d: Double?) -> JSON? { d.map { .string(JS.string($0)) } }
    private static func rate(_ won: Double?, _ of: Double?) -> JSON? { if let won, let of, of > 0 { .string("\(JS.toFixed(won / of * 100, 1))%") } else { nil } }
    private static func day(_ v: JSON?) -> String? { count(v).flatMap { $0 > 0 ? isoOf(Int($0 * 1000)) : nil } }

    static func team(_ t: SportsTeam, _ one: JSON?, roster: JSON?, people: JSON?, matches: JSON?) -> TeamProfile {
        var p = TeamProfile(name: one?["name"]?.string?.nilIfEmpty ?? t.name, logo: E.image(one?["logo_url"]) ?? t.logo.nilIfEmpty)
        let won = count(one?["wins"]), lost = count(one?["losses"]), all = won.flatMap { w in lost.map { w + $0 } }
        p.fact(trKey("OpenDota rating"), count(one?["rating"]).map { .string(JS.string($0.rounded())) })
        p.fact(trKey("Recorded matches"), shown(all)); p.fact(trKey("Wins"), shown(won)); p.fact(trKey("Win rate"), rate(won, all))
        let known = Dictionary((people?.array ?? []).prefix(10_000).compactMap { x in x["account_id"]?.text.map { ($0, x) } }) { $1 }
        var seen = Set<String>()
        p.roster = (roster?.array ?? []).prefix(100).compactMap { r -> (Bool, Double, TeamProfile.Player)? in
            guard let id = r["account_id"]?.text, id != "0", id != "4294967295", seen.insert(id).inserted else { return nil }
            let x = known[id], name = [r["name"], x?["name"], x?["personaname"]].lazy.compactMap { $0?.string?.nilIfEmpty }.first ?? id
            return (r["is_current_team_member"]?.bool == true, count(r["games_played"]) ?? 0, .init(id: id, name: name, image: E.image(x?["avatarfull"]) ?? E.image(x?["avatarmedium"]), source: "opendota"))
        }.stableSorted { $0.0 != $1.0 ? $0.0 : $0.1 > $1.1 }.map(\.2)
        let current = (roster?.array ?? []).count { $0["is_current_team_member"]?.bool == true }
        // The people of today, or everybody who played for it when none is named.
        if current > 0 { p.roster = Array(p.roster.prefix(current)) }
        p.events = (matches?.array ?? []).prefix(100).compactMap { m -> TeamProfile.Event? in
            guard let id = m["match_id"]?.text, let radiant = m["radiant"]?.bool else { return nil }
            let won = m["radiant_win"]?.bool.map { $0 == radiant }, a = m[radiant ? "radiant_score" : "dire_score"]?.text, b = m[radiant ? "dire_score" : "radiant_score"]?.text
            return .init(id: id, name: m["opposing_team_name"]?.string?.nilIfEmpty ?? m["league_name"]?.string ?? "", date: day(m["start_time"]), status: [won.map { $0 ? tr("Win") : tr("Loss") }, m["league_name"]?.string?.nilIfEmpty].compactMap { $0 }.joined(separator: " · "),
                         score: a.flatMap { a in b.map { "\(a)–\($0)" } }, sourceUrl: "https://www.opendota.com/matches/\(id)")
        }.stableSorted { ($0.date ?? "") > ($1.date ?? "") }
        p.events = Array(p.events.prefix(24))
        p.sourceUrls = ["https://www.opendota.com/teams/\(t.teamId)"]
        return p
    }

    static func team(_ t: SportsTeam, _ r: Esports.RankedTeam, _ stats: JSON?) -> TeamProfile {
        var p = TeamProfile(name: r.name.nilIfEmpty ?? t.name, logo: r.logo ?? t.logo.nilIfEmpty)
        p.fact(trKey("World ranking"), .string("#\(r.rank)")); p.fact(trKey("Ranking points"), shown(r.points))
        if let c = r.change { p.fact(trKey("Rank movement"), .string(c > 0 ? "+\(c)" : "\(c)")) }
        if let s = stats, E.text(s["team_id"]) == t.teamId {
            func n(_ k: String) -> Double? { E.number(s[k]).flatMap { $0 >= 0 ? $0 : nil } }
            let rows = [(trKey("Matches"), "matches"), (trKey("Maps"), "games"), (trKey("Rounds"), "rounds")].compactMap { label, k in
                shown(n("\(k)_count"))?.string.map { all in CareerPart.Row(season: label, team: "", teamLogo: nil, values: [all, shown(n("\(k)_won_count"))?.string ?? "—", k == "rounds" ? "—" : shown(n("\(k)_lost_count"))?.string ?? "—"]) }
            }
            let labels = [trKey("Total"), trKey("Wins"), trKey("Losses")]
            if !rows.isEmpty { p.record = CareerPart(name: trKey("Tracked history"), rowLabel: "", labels: labels, descriptions: labels, rows: rows) }
            for (label, v) in [(trKey("Win rate"), rate(n("matches_won_count"), n("matches_count"))), (trKey("Kills"), shown(n("kills_sum"))), (trKey("Deaths"), shown(n("deaths_sum"))), (trKey("Assists"), shown(n("assists_sum")))] {
                if let text = v?.string { p.statistics.append(.init(label: label, value: text)) }
            }
        } else { p.partial = r.slug != nil }
        p.roster = r.players
        p.sourceUrls = [r.page ?? Esports.Rankings.page]
        return p
    }

    private static let kinds: [(String, String)] = [("kills", trKey("Kills")), ("deaths", trKey("Deaths")), ("assists", trKey("Assists")), ("last_hits", trKey("Last hits")), ("denies", trKey("Denies")), ("gold_per_min", trKey("Gold per minute")), ("xp_per_min", trKey("Experience per minute")), ("hero_damage", trKey("Hero damage")), ("tower_damage", trKey("Tower damage")), ("hero_healing", trKey("Hero healing"))]

    static func player(_ a: SportsAthlete, _ who: JSON?, _ wl: JSON?, _ totals: JSON?, _ last: JSON?) -> AthleteProfile {
        let x = who?["profile"], won = count(wl?["win"]), lost = count(wl?["lose"]), all = won.flatMap { w in lost.map { w + $0 } }
        var p = AthleteProfile(name: x?["name"]?.string?.nilIfEmpty ?? x?["personaname"]?.string?.nilIfEmpty ?? a.name)
        p.image = E.image(x?["avatarfull"]) ?? E.image(x?["avatarmedium"]) ?? ""
        p.bio = [tr("Tracked account history")]
        p.recordUrl = "https://www.opendota.com/players/\(a.athleteId)"
        p.summaryTitle = trKey("Career statistics")
        p.summary = [(trKey("Recorded matches"), shown(all)), (trKey("Wins"), shown(won)), (trKey("Losses"), shown(lost)), (trKey("Win rate"), rate(won, all))].compactMap { l, v in v?.string.map { .init(name: l, value: $0) } }
        let rows = kinds.compactMap { key, label -> (String, Double, Double)? in
            guard let t = totals?.array?.first(where: { $0["field"]?.string == key }), let n = count(t["n"]), n > 0, let sum = count(t["sum"]) else { return nil }
            return (label, n, sum)
        }
        if !rows.isEmpty {
            let labels = [trKey("Total"), trKey("Average"), trKey("Matches")]
            p.career = [CareerPart(name: trKey("Career totals available in this feed"), rowLabel: trKey("Statistic"), labels: labels, descriptions: labels,
                                   rows: rows.reversed().map { .init(season: tr($0.0), team: "", teamLogo: nil, values: [JS.string($0.2), JS.toFixed($0.2 / $0.1, 1), JS.string($0.1)]) })]
        }
        let games = (last?.array ?? []).prefix(20).compactMap { m -> CareerPart.Row? in
            guard let slot = m["player_slot"]?.int, let at = day(m["start_time"]) else { return nil }
            let won = m["radiant_win"]?.bool.map { $0 == (slot < 128) }
            return .init(season: String(at.prefix(10)), team: "", teamLogo: nil, values: [won.map { $0 ? tr("Win") : tr("Loss") } ?? "—"] + ["kills", "deaths", "assists"].map { m[$0]?.text ?? "—" })
        }
        if !games.isEmpty {
            let labels = [trKey("Result"), trKey("Kills"), trKey("Deaths"), trKey("Assists")]
            p.career.append(CareerPart(name: trKey("Recent results"), rowLabel: trKey("Date"), labels: labels, descriptions: labels, rows: games.reversed()))
        }
        return p
    }
}
