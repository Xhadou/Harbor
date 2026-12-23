import Foundation

/// What two open sources say of a team (team-profile.ts).
public struct TeamProfile: Codable, Hashable, Sendable {
    public struct Fact: Codable, Hashable, Sendable { public var label: String, value: String }
    public struct Player: Codable, Hashable, Sendable, Identifiable {
        public var id: String, name: String
        public var image: String?, position: String?, jersey: String?, profileUrl: String?
        public var source: String
        public var athlete: SportsAthlete { SportsAthlete(athleteId: id, name: name, source: source, image: image) }
    }
    public struct Honor: Codable, Hashable, Sendable { public var title: String; public var season: String?, detail: String?, sourceUrl: String? }
    public struct Event: Codable, Hashable, Sendable, Identifiable { public var id: String, name: String; public var date: String?, status: String?, score: String?, sourceUrl: String? }
    public struct Link: Codable, Hashable, Sendable { public var label: String, url: String }

    public var name: String
    public var logo: String?, description: String?
    public var facts: [Fact] = []
    public var roster: [Player] = []
    public var rosterLimited: Bool?
    public var honors: [Honor] = []
    public var statistics: [Fact] = []
    /// How often it played and won, counted by match, map and round.
    public var record: CareerPart?
    public var events: [Event] = []
    public var links: [Link] = []
    public var sourceUrls: [String] = []
    public var partial = false

    public init(name: String, logo: String?) { self.name = name; self.logo = TeamPages.page(logo.map { .string($0) }) }

    mutating func fact(_ label: String, _ v: JSON?) {
        let t = Published.text(v)
        if !t.isEmpty, !facts.contains(where: { $0.label == label }) { facts.append(Fact(label: label, value: t)) }
    }
    mutating func link(_ label: String, _ v: JSON?) {
        if let u = TeamPages.page(v), !links.contains(where: { $0.url == u }) { links.append(Link(label: label, url: u)) }
    }
}

enum TeamPages {
    private typealias P = Published
    private static func rows(_ v: JSON?) -> [JSON] { P.rows(v, 500) }
    private static func text(_ v: JSON?, _ max: Int = 500) -> String { P.text(v, max) }
    private static let bare = JSRegex(#"^[\w-]+(?:\.[\w-]+)+(?:\/|$)"#, "i"), local = JSRegex(#"(^[\d.]+$|:|\.local$|\.localhost$)"#, "i")
    static func page(_ v: JSON?) -> String? {
        let t = text(v, 2000)
        guard let u = WebURL(bare.test(t) ? "https://\(t)" : t), ["http", "https"].contains(u.scheme), u.host == u.hostname, u.hostname.contains("."), !local.test(u.hostname),
              let c = URLComponents(string: u.text), c.percentEncodedUser == nil, c.percentEncodedPassword == nil else { return nil }
        return u.text
    }
    private static let marks = JSRegex(#"[\u0300-\u036f]"#, "g"), other = JSRegex(#"[^\p{L}\p{N}]"#, "gu"), separators = JSRegex("[,;|]", "g"), digits = JSRegex(#"^\d+$"#)
    static func plain(_ s: String) -> String { other.replacingAll(in: JS.lowercased(marks.replacingAll(in: JS.normalizedNFKD(s), with: "")), with: "") }

    private static let sports: [String: [String]] = [
        "soccer": ["soccer", "football"], "football": ["americanfootball"], "hockey": ["icehockey"], "rugby": ["rugby", "rugbyleague", "rugbyunion"],
        "aussie": ["australianfootball", "australianrulesfootball", "aussierules"], "afl": ["australianfootball", "australianrulesfootball", "aussierules"],
        "aussierules": ["australianfootball", "australianrulesfootball", "aussierules"],
    ]
    private static let countries: [String: [String]] = [
        "eng": ["England"], "esp": ["Spain"], "ger": ["Germany"], "ita": ["Italy"], "fra": ["France"], "ksa": ["Saudi Arabia"], "ned": ["Netherlands"], "por": ["Portugal"], "sco": ["Scotland"], "bel": ["Belgium"],
        "tur": ["Turkey"], "usa": ["United States", "Canada"], "mex": ["Mexico"], "bra": ["Brazil"], "arg": ["Argentina"], "jpn": ["Japan"], "kor": ["South Korea"], "aus": ["Australia", "New Zealand"],
        "uae": ["United Arab Emirates"], "qat": ["Qatar"], "egy": ["Egypt"], "ind": ["India"], "chn": ["China"], "rus": ["Russia"], "gre": ["Greece"], "sui": ["Switzerland"], "aut": ["Austria"], "den": ["Denmark"],
        "swe": ["Sweden"], "nor": ["Norway"], "pol": ["Poland"], "irl": ["Ireland"],
    ]

    /// `matchSportsDbTeam`: the name and the sport must agree; one source's id is never another's.
    static func match(_ j: JSON?, id: String, name: String, source: String?, _ l: SportsLeague) -> JSON? {
        let ours = JS.lowercased(source ?? "").contains("thesportsdb") || (source == nil && l.isDb)
        let found = rows(j?["teams"]).filter { t in
            guard (sports[l.group] ?? [plain(l.group)]).contains(plain(text(t["strSport"]))) else { return false }
            let names = [text(t["strTeam"])] + ["strTeamAlternate", "strAlternate"].flatMap { JS.split(separators.replacingAll(in: text(t[$0]), with: "\u{1}"), "\u{1}") }
            guard names.contains(where: { plain($0) == plain(name) }) else { return false }
            let leagues = (1...7).map { (text(t[$0 == 1 ? "idLeague" : "idLeague\($0)"]), plain(text(t[$0 == 1 ? "strLeague" : "strLeague\($0)"]))) }
            if ours, text(t["idTeam"]) != id || (l.isDb && !leagues.contains { $0.0 == l.path }) { return false }
            let known = !ours && source != "esports" && text(t["idESPN"]) == id
            let own = [plain(l.labelEn), plain(l.tag)].filter { !$0.isEmpty }
            let member = leagues.contains { m in l.isDb ? m.0 == l.path : own.contains { m.1 == $0 || ($0.length > 5 && m.1.hasSuffix($0)) } }
            if l.path.hasPrefix("soccer/"), let c = countries[JS.split(JS.split(l.path, "/")[1], ".")[0]], !c.map(plain).contains(plain(text(t["strCountry"]))) { return false }
            if !ours, !known, !member { return false }
            return digits.test(text(t["idTeam"]))
        }
        return found.count == 1 ? found[0] : nil
    }

    private static let nothing = JSRegex(#"^0(?:\s*-\s*0)+$"#)
    /// Before a season every record reads 0-0, and a place in the table says nothing.
    private static func blank(_ s: String) -> Bool { nothing.test(JS.trim(s)) }

    static func espn(_ j: JSON?, id: String, logo: String?) -> TeamProfile? {
        guard let t = j?["team"], text(t["id"]) == id, let name = text(t["displayName"]).nilIfEmpty else { return nil }
        var p = TeamProfile(name: name, logo: logo)
        p.logo = page(t["logos"]?.array?.first?["href"]) ?? p.logo
        p.fact("Location", t["location"])
        let records = rows(t["record"]?["items"])
        if records.contains(where: { let s = text($0["summary"]); return !s.isEmpty && !blank(s) }) { p.fact("Standing", t["standingSummary"]) }
        let venue = t["franchise"]?["venue"] ?? t["venue"]
        p.fact("Venue", venue?["fullName"])
        p.fact("Capacity", venue?["capacity"])
        for r in records {
            let s = text(r["summary"])
            if !s.isEmpty, !blank(s) { p.fact(text(r["description"]).nilIfEmpty ?? text(r["name"]).nilIfEmpty ?? "Record", .string(s)) }
            if text(r["type"]) == "total" || JS.lowercased(text(r["name"])).contains("overall") {
                p.statistics = rows(r["stats"]).map { TeamProfile.Fact(label: text($0["displayName"]).nilIfEmpty ?? text($0["name"]), value: text($0["displayValue"]).nilIfEmpty ?? text($0["value"])) }.filter { !$0.label.isEmpty && !$0.value.isEmpty }
            }
        }
        for l in rows(t["links"]) { p.link(text(l["text"]).nilIfEmpty ?? "ESPN", l["href"]) }
        p.sourceUrls = Array(p.links.map(\.url).filter { WebURL($0)?.hostname.hasSuffix("espn.com") == true }.prefix(1))
        return p
    }

    static func roster(_ j: JSON?) -> [TeamProfile.Player] {
        var order: [String] = [], out: [String: TeamProfile.Player] = [:]
        for g in rows(j?["athletes"]) {
            for item in g["items"]?.array != nil ? rows(g["items"]) : [g] {
                let a = item["athlete"].flatMap(\.given) ?? item, id = text(a["id"]), name = text(a["displayName"]).nilIfEmpty ?? text(a["fullName"])
                guard digits.test(id), !name.isEmpty, out.count < 160 else { continue }
                let made = TeamProfile.Player(id: id, name: name, image: page(a["headshot"]?["href"]), position: text(a["position"]?["abbreviation"]).nilIfEmpty ?? text(a["position"]?["displayName"]), jersey: text(a["jersey"]),
                                              profileUrl: rows(a["links"]).lazy.compactMap { page($0["href"]) }.first, source: "espn")
                if out.updateValue(made, forKey: id) == nil { order.append(id) }
            }
        }
        return order.map { out[$0]! }
    }

    static func statistics(_ j: JSON?) -> [TeamProfile.Fact] {
        let s = j?["results"]?["stats"] ?? j?["statistics"] ?? j?["stats"]
        return Array(rows(s?["categories"]).flatMap { c in
            rows(c["stats"]).map { TeamProfile.Fact(label: "\(text(c["displayName"]).nilIfEmpty ?? text(c["name"])) · \(text($0["displayName"]).nilIfEmpty ?? text($0["name"]))", value: text($0["displayValue"]).nilIfEmpty ?? text($0["value"])) }.filter { !$0.value.isEmpty }
        }.prefix(240))
    }

    static func events(_ j: JSON?, _ id: String) -> [TeamProfile.Event] {
        rows(j?["events"]).filter { rows($0["competitions"]).contains { rows($0["competitors"]).contains { text($0["team"]?["id"]) == id } } }.suffix(100).map { e in
            let c = rows(e["competitions"]).first, sides = rows(c?["competitors"]), scores = sides.map { text($0["score"]?["displayValue"]).nilIfEmpty ?? text($0["score"]) }
            return TeamProfile.Event(id: text(e["id"]), name: text(e["name"]), date: text(e["date"]), status: text((c?["status"] ?? e["status"])?["type"]?["description"]),
                                     score: scores.count == 2 && !scores.contains("") ? scores.joined(separator: " – ") : nil, sourceUrl: rows(e["links"]).lazy.compactMap { page($0["href"]) }.first)
        }.filter { !$0.id.isEmpty && !$0.name.isEmpty }
    }

    private static let founded = JSRegex(#"\b(?:In (1[6-9]\d{2}|20\d{2}),[^.!?\n]{0,75}\b(?:founded|formed)|(?:founded|formed|established) (?:in |on [^.!?\n]{0,20} )?(1[6-9]\d{2}|20\d{2}))\b"#, "gi")
    private static let gap = JSRegex(#"\r?\n\s*\r?\n"#, "g")
    private static let prizes = JSRegex(#"\b(championships?|titles?|troph(?:y|ies)|honou?rs?|awards?)\b"#, "i"), won = JSRegex(#"\b(won|win(?:ners?|ning|s)?|champions|titles|awarded)\b"#, "i")

    static func enrich(_ p: inout TeamProfile, _ t: JSON) {
        let source = "https://www.thesportsdb.com/team/\(text(t["idTeam"]))"
        p.logo = p.logo ?? page(t["strBadge"].flatMap { $0.isNull ? nil : $0 } ?? t["strTeamBadge"])
        p.description = text(t["strDescriptionEN"], 18000).nilIfEmpty
        for (label, key) in [("Country", "strCountry"), ("Location", "strLocation"), ("Venue", "strStadium"), ("Capacity", "intStadiumCapacity"), ("League", "strLeague"), ("Division", "strDivision")] { p.fact(label, t[key]) }
        // Where its own words name another year, the number is left out.
        let year = text(t["intFormedYear"]), h = JSHaystack(p.description ?? "")
        let told = founded.allMatches(h).compactMap { m in (m.range(1) ?? m.range(2)).map(h.string) }
        if !told.contains(where: { $0 != year }) { p.fact("Founded", .string(year)) }
        for (label, key) in [("Official website", "strWebsite"), ("Facebook", "strFacebook"), ("Instagram", "strInstagram"), ("X", "strTwitter"), ("YouTube", "strYoutube")] { p.link(label, t[key]) }
        p.sourceUrls.append(source)
        p.honors = JS.split(gap.replacingAll(in: p.description ?? "", with: "\u{1}"), "\u{1}").filter { prizes.test($0) && won.test($0) }.prefix(5).map { TeamProfile.Honor(title: "Team history", detail: $0.take(4000), sourceUrl: source) }
    }

    static func dbRoster(_ j: JSON?, _ team: String) -> [TeamProfile.Player] {
        rows(j?["player"].flatMap { $0.isNull ? nil : $0 } ?? j?["players"]).filter { text($0["idTeam"]) == team && digits.test(text($0["idPlayer"])) && !text($0["strPlayer"]).isEmpty }.prefix(160).map {
            TeamProfile.Player(id: text($0["idPlayer"]), name: text($0["strPlayer"]), image: page($0["strCutout"]) ?? page($0["strThumb"]), position: text($0["strPosition"]), jersey: text($0["strNumber"]),
                               profileUrl: "https://www.thesportsdb.com/player/\(text($0["idPlayer"]))", source: "thesportsdb")
        }
    }

    static func dbEvents(_ j: JSON?, _ team: String) -> [TeamProfile.Event] {
        Array(rows(j?["events"].flatMap { $0.isNull ? nil : $0 } ?? j?["results"]).filter { [text($0["idHomeTeam"]), text($0["idAwayTeam"])].contains(team) }.map { e in
            func some(_ k: String) -> Bool { e[k].map { !$0.isNull } ?? false }
            return TeamProfile.Event(id: text(e["idEvent"]), name: text(e["strEvent"]), date: text(e["strTimestamp"]).nilIfEmpty ?? text(e["dateEvent"]), status: text(e["strStatus"]),
                                     score: some("intHomeScore") && some("intAwayScore") ? "\(text(e["intHomeScore"])) – \(text(e["intAwayScore"]))" : nil, sourceUrl: "https://www.thesportsdb.com/event/\(text(e["idEvent"]))")
        }.filter { !$0.id.isEmpty && !$0.name.isEmpty }.prefix(30))
    }
}

public actor TeamProfiles {
    private let feed: SportsFeed
    private var kept: [String: (at: Int, value: TeamProfile)] = [:]
    private let esports: EsportsSource
    public init(_ feed: SportsFeed, own: OwnSources) { self.feed = feed; esports = own.esports }

    private static let path = JSRegex(#"^[a-z-]+\/[a-z0-9._-]+$"#), digits = JSRegex(#"^\d+$"#)

    public func profile(_ t: SportsTeam, _ l: SportsLeague, source: String? = nil, force: Bool = false) async -> TeamProfile {
        let key = "\(source ?? ""):\(l.key):\(t.teamId):\(TeamPages.plain(t.name))", now = feed.days.now()
        if !force, let hit = kept[key], now - hit.at < (hit.value.partial ? 30_000 : 300_000) { return hit.value }
        if let title = t.title, [.dota2, .cs2].contains(title) {
            var p = await esports.team(t, title, force: force)
            if p == nil { p = TeamProfile(name: t.name, logo: t.logo.nilIfEmpty); p?.partial = true }
            kept[key] = (now, p!)
            return p!
        }
        let ours = JS.lowercased(source ?? "").contains("thesportsdb") || (source == nil && l.isDb)
        let espn = !ours && (source == nil || source == "espn") && Self.path.test(l.path) && Self.digits.test(t.teamId)
        let base = "\(SportsFeed.site)/\(l.path)/teams/\(t.teamId)"
        var failed = false
        func take(_ j: JSON?) -> JSON? { if j == nil { failed = true }; return j }
        async let one: JSON? = espn ? feed.http.jsonOrNil(base) : nil
        async let two: JSON? = try? feed.db.get(ours && Self.digits.test(t.teamId) ? "lookupteam.php?id=\(t.teamId)" : "searchteams.php?t=\(JS.encodeURIComponent(t.name))", keep: 86_400_000)
        let (a, b) = await (one, two)
        let read = TeamPages.espn(a, id: t.teamId, logo: t.logo.nilIfEmpty)
        if espn, read == nil { failed = true }
        var p = read ?? TeamProfile(name: t.name, logo: t.logo.nilIfEmpty)
        let row = TeamPages.match(take(b), id: t.teamId, name: t.name, source: source, l)
        if let row { TeamPages.enrich(&p, row) }
        if read != nil {
            async let r = feed.http.jsonOrNil("\(base)/roster"), s = feed.http.jsonOrNil("\(base)/statistics"), e = feed.http.jsonOrNil("\(base)/schedule")
            let (roster, stats, events) = await (r, s, e)
            p.roster = TeamPages.roster(take(roster))
            let all = TeamPages.statistics(take(stats))
            if !all.isEmpty { p.statistics = all }
            p.events = TeamPages.events(take(events), t.teamId)
        }
        if let id = row.map({ Published.text($0["idTeam"]) }) {
            if p.roster.isEmpty {
                p.roster = TeamPages.dbRoster(take(try? await feed.db.get("lookup_all_players.php?id=\(id)")), id)
                p.rosterLimited = !p.roster.isEmpty
            }
            if p.events.isEmpty {
                let last = take(try? await feed.db.get("eventslast.php?id=\(id)")), next = take(try? await feed.db.get("eventsnext.php?id=\(id)"))
                var seen = Set<String>()
                p.events = (TeamPages.dbEvents(next, id) + TeamPages.dbEvents(last, id)).filter { seen.insert($0.id).inserted }.stableSorted { ($0.date ?? "") < ($1.date ?? "") }
            }
        }
        p.partial = failed || p.sourceUrls.isEmpty
        guard !Task.isCancelled else { return p }
        kept[key] = (now, p)
        if kept.count > 48, let old = kept.min(by: { $0.value.at < $1.value.at })?.key { kept[old] = nil }
        return p
    }
}
