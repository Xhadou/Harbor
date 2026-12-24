import Foundation

/// A part of somebody's record: a table by season, or totals alone (athlete-career.ts).
public struct CareerPart: Codable, Hashable, Sendable {
    public struct Row: Codable, Hashable, Sendable {
        public var season: String, team: String
        public var teamLogo: String?
        public var values: [String]
    }
    public var name: String
    /// The season its totals are of; those of the whole career otherwise.
    public var season: String?
    public var rowLabel: String?, teamLabel: String?
    public var labels: [String], descriptions: [String]
    public var totals: [String] = []
    public var rows: [Row] = []
}

public struct AthleteProfile: Codable, Hashable, Sendable {
    public struct Club: Codable, Hashable, Sendable { public var name: String, logo: String }
    public struct Figure: Codable, Hashable, Sendable { public var name: String, value: String }
    public var name: String
    public var image = ""
    public var bio: [String] = []
    public var team: Club?
    public var recordUrl: String?
    public var summaryTitle = ""
    public var summary: [Figure] = []
    public var career: [CareerPart] = []
    /// A part of it couldn't be asked for.
    public var partial = false
    public init(name: String) { self.name = name }
}

/// A clip about somebody (athlete-videos.ts).
public struct AthleteClip: Codable, Hashable, Sendable, Identifiable {
    public var id: String, title: String
    public var image: String?
    public var url: String
    public var duration: String?, published: String?
    /// Who put it out, and its id at YouTube when it is from there.
    public var publisher: String?, tube: String?
    var expiresAt: Double?
}

enum AthletePages {
    typealias P = Published
    private static func text(_ v: JSON?, _ max: Int = 300) -> String { P.str(v, max) }
    private static func cell(_ v: JSON?) -> String { text(v).nilIfEmpty ?? (v?.string == nil ? v?.double.map(JS.string) : nil) ?? "—" }
    private static func list(_ v: JSON?, _ max: Int = .max) -> [JSON] { Array((v?.array ?? []).prefix(max)) }
    private static func image(_ v: JSON?) -> String? { ESPNParse.httpsURL(text(v))?.text }
    private static func teamImage(_ t: JSON?) -> String? {
        image(t?["logo"]) ?? image(t?["headshot"]) ?? image(t?["headshot"]?["href"]) ?? list(t?["logos"]).lazy.compactMap { image($0["href"]) }.first
    }
    private static let digits = JSRegex(#"^\d+$"#), day = JSRegex(#"^\d{4}-\d{2}-\d{2}"#)

    /// `parseWebAthleteCareer`: the teams are named by a slug, not always by their number.
    static func web(_ raw: JSON) -> [CareerPart] {
        let teams = raw["teams"]?.object ?? .init()
        let byId = Dictionary(teams.map(\.value).filter { digits.test(cell($0["id"])) }.map { (cell($0["id"]), $0) }) { $1 }
        return list(raw["categories"], 20).compactMap { c in
            let labels = list(c["labels"], 40).map { cell($0) }
            func align(_ v: JSON?) -> [String] { let all = list(v, 40).map { cell($0) }; return labels.indices.map { $0 < all.count ? all[$0] : "—" } }
            let told = list(c["descriptions"]), names = list(c["displayNames"])
            func at(_ a: [JSON], _ i: Int) -> String? { i < a.count ? text(a[i]).nilIfEmpty : nil }
            let part = CareerPart(name: text(c["displayName"]).nilIfEmpty ?? text(c["name"]), labels: labels,
                                  descriptions: labels.enumerated().map { i, l in at(told, i) ?? at(names, i) ?? l },
                                  totals: list(c["totals"]).isEmpty ? [] : align(c["totals"]),
                                  rows: list(c["statistics"]).suffix(200).map { r in
                                      let t = teams[text(r["teamSlug"])] ?? teams[cell(r["teamId"])] ?? byId[cell(r["teamId"])] ?? r["team"]
                                      return CareerPart.Row(season: text(r["season"]?["displayName"]).nilIfEmpty ?? r["season"]?["year"]?.double.map(JS.string) ?? "",
                                                            team: ["displayName", "shortDisplayName", "abbreviation", "name"].lazy.compactMap { text(t?[$0]).nilIfEmpty }.first ?? text(r["teamSlug"]).replacingOccurrences(of: "-", with: " "),
                                                            teamLogo: teamImage(t), values: align(r["stats"]))
                                  })
            return part.name.isEmpty || labels.isEmpty || (part.rows.isEmpty && part.totals.isEmpty) ? nil : part
        }
    }

    /// `parseMmaAthleteCareer`: the fights that are over.
    static func fights(_ raw: JSON, _ id: String) -> [CareerPart] {
        guard cell(raw["athlete"]?["id"]) == id else { return [] }
        let events = raw["eventsMap"]?.object ?? .init()
        var seen = Set<String>()
        let rows = (list(raw["events"]).compactMap { events[text($0)] } + events.map(\.value)).filter { e in
            let key = text(e["uid"]).nilIfEmpty ?? "\(cell(e["id"])):\(cell(e["opponent"]?["id"]))"
            return !text(e["gameResult"]).isEmpty && !text(e["opponent"]?["displayName"]).isEmpty && seen.insert(key).inserted
        }.stableSorted { (JS.parseDate(text($0["gameDate"]), timeZone: .current) ?? 0) < (JS.parseDate(text($1["gameDate"]), timeZone: .current) ?? 0) }.suffix(200).map { e in
            let s = e["status"], how = s?["result"]
            return CareerPart.Row(season: day.test(text(e["gameDate"])) ? String(text(e["gameDate"]).prefix(10)) : "—", team: text(e["opponent"]?["displayName"]), teamLogo: teamImage(e["opponent"]),
                                  values: [cell(e["gameResult"]), cell(how?["displayName"]?.given ?? how?["shortDisplayName"]), cell(s?["period"]), cell(s?["displayClock"]), cell(e["name"]?.given ?? e["shortName"])])
        }
        let heads = [trKey("Result"), trKey("Method"), trKey("Round"), trKey("Time"), trKey("Event")]
        return rows.isEmpty ? [] : [CareerPart(name: trKey("Fight history"), rowLabel: trKey("Date"), teamLabel: trKey("Opponent"), labels: heads, descriptions: heads, rows: Array(rows))]
    }

    /// `parseCoreAthleteCareer`: totals only.
    static func core(_ raw: JSON) -> [CareerPart] {
        guard raw["splits"]?["type"]?.string == "total" else { return [] }
        return list(raw["splits"]?["categories"], 20).compactMap { c in
            let stats = list(c["stats"], 40).filter { !text($0["name"]).isEmpty }
            func first(_ s: JSON, _ keys: String...) -> String { keys.lazy.compactMap { text(s[$0]).nilIfEmpty }.first ?? "" }
            let part = CareerPart(name: first(c, "displayName", "name"), labels: stats.map { first($0, "abbreviation", "displayName", "name") }, descriptions: stats.map { first($0, "description", "displayName", "name") },
                                  totals: stats.map { s in cell(s["displayValue"].flatMap { $0.isNull ? .none : .some($0) } ?? s["value"]) })
            return part.name.isEmpty || stats.isEmpty ? nil : part
        }
    }

    // MARK: Golf

    private static let metrics = ["tournamentsPlayed", "wins", "topTenFinishes", "cutsMade", "roundsPlayed", "scoringAverage", "yardsPerDrive", "driveAccuracyPct", "greensInRegPct", "puttsGirAvg", "birdies", "eagles", "amount", "cupPoints"]
    private static let year = JSRegex(#"^\d{4}$"#), nothing = JSRegex(#"^(?:0(?:\.0+)?|—|--|-)$"#)
    /// The path of a reference to the same service.
    private static func ref(_ v: JSON?) -> String {
        guard let u = WebURL(text(v?["$ref"])), ["http", "https"].contains(u.scheme), u.host == "sports.core.api.espn.com" else { return "" }
        return u.path
    }
    static func golfSeasons(_ raw: JSON, _ tour: String, _ id: String) -> [String] {
        let prefix = "/v2/sports/golf/leagues/\(tour)/seasons/"
        let all = list(raw["entries"], 100).compactMap { e -> String? in
            let r = ref(e["season"]), y = r.hasPrefix(prefix) ? String(r.dropFirst(prefix.count)) : ""
            return year.test(y) && list(e["statistics"]).contains { ref($0["statistics"]) == "\(prefix)\(y)/types/2/athletes/\(id)/statistics/0" } ? y : nil
        }
        return Set(all).sorted(by: >)
    }
    static func golf(_ raw: JSON, _ tour: String, _ id: String, _ season: String) -> [CareerPart] {
        let prefix = "/v2/sports/golf/leagues/\(tour)/seasons/\(season)"
        guard ref(raw["athlete"]) == "\(prefix)/athletes/\(id)", ref(raw["season"]) == prefix, raw["splits"]?["type"]?.string == "total" else { return [] }
        let there = Dictionary(list(raw["splits"]?["categories"], 20).flatMap { list($0["stats"], 100) }.map { (text($0["name"]), $0) }) { $1 }
        let stats = metrics.compactMap { there[$0] }.filter { s in s["value"]?.string == nil && s["value"]?.double != nil || { let d = text(s["displayValue"]); return !d.isEmpty && !nothing.test(d) }() }
        return stats.isEmpty ? [] : [CareerPart(name: trKey("Stats"), season: season, labels: stats.map { text($0["abbreviation"]).nilIfEmpty ?? text($0["name"]) }, descriptions: stats.map { text($0["displayName"]).nilIfEmpty ?? text($0["name"]) },
                                                totals: stats.map { text($0["displayValue"]).nilIfEmpty ?? cell($0["value"]) })]
    }

    // MARK: Football

    /// `parseSoccerCareer`: put together by the figures' names, as a season can leave some out or order them otherwise.
    static func soccer(_ totals: JSON?, _ seasons: [(season: String, data: JSON)]) -> [CareerPart] {
        func parts(_ j: JSON?) -> [JSON] { list(j?["splits"]?["categories"], 20) }
        var order: [String] = [], names: [String: String] = [:], stats: [String: (order: [String], by: [String: JSON])] = [:]
        for j in [totals] + seasons.map({ Optional.some($0.data) }) {
            for c in parts(j) {
                let key = text(c["name"], 240)
                guard !key.isEmpty else { continue }
                if names[key] == nil { order.append(key); names[key] = text(c["displayName"], 240).nilIfEmpty ?? key; stats[key] = ([], [:]) }
                for s in list(c["stats"], 40) {
                    let n = text(s["name"], 240)
                    if !n.isEmpty, stats[key]!.by[n] == nil { stats[key]!.order.append(n); stats[key]!.by[n] = s }
                }
            }
        }
        func cells(_ j: JSON?, _ key: String, _ wanted: [String]) -> [String] {
            let own = Dictionary(list(parts(j).first { $0["name"]?.string == key }?["stats"]).map { (text($0["name"], 240), $0) }) { $1 }
            return wanted.map { n in own[n].map { s in text(s["displayValue"], 240).nilIfEmpty ?? (s["value"]?.string == nil ? s["value"]?.double.map(JS.string) : nil) ?? "—" } ?? "—" }
        }
        return order.prefix(20).compactMap { key in
            let s = stats[key]!, wanted = Array(s.order.prefix(40))
            guard !wanted.isEmpty else { return nil }
            return CareerPart(name: names[key]!, labels: wanted.map { n in text(s.by[n]!["abbreviation"], 240).nilIfEmpty ?? text(s.by[n]!["shortDisplayName"], 240).nilIfEmpty ?? n },
                              descriptions: wanted.map { n in text(s.by[n]!["description"], 240).nilIfEmpty ?? text(s.by[n]!["displayName"], 240).nilIfEmpty ?? n },
                              totals: cells(totals, key, wanted), rows: seasons.prefix(40).map { .init(season: $0.season, team: "", values: cells($0.data, key, wanted)) })
        }
    }
    static func soccerSeasons(_ raw: JSON?, _ league: String) -> [String] {
        let prefix = "/v2/sports/soccer/leagues/\(league)/seasons/"
        let all = list(raw?["items"]).map(ref).filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }.filter(year.test)
        return Array(Set(all).sorted(by: >).prefix(40))
    }

    // MARK: Who it is

    private static let hosts = JSRegex(#"(^|\.)(espn\.com|espncricinfo\.com|cricinfo\.com)$"#)
    static func record(_ links: JSON?, _ id: String) -> String? {
        func stats(_ l: JSON) -> Bool { l["rel"]?.array?.contains { $0.string == "stats" } == true }
        return list(links).stableSorted { stats($0) && !stats($1) }.map { text($0["href"], 400) }.first { t in
            guard let u = ESPNParse.httpsURL(t), hosts.test(u.hostname) else { return false }
            let after = u.path.components(separatedBy: "/id/")
            return (after.count > 1 && JS.split(after[1], "/").first == id) || u.path.hasSuffix("/player/\(id).html")
        }
    }
    /// `parseEspnAthleteBio`
    static func espn(_ raw: JSON?, _ id: String) -> AthleteProfile? {
        guard let p = raw?["athlete"], p["id"]?.text == id, let name = text(p["displayName"], 400).nilIfEmpty else { return nil }
        var out = AthleteProfile(name: name)
        out.image = image(p["headshot"]?["href"]) ?? ""
        let place = p["position"], style = list(p["batStyle"]) + list(p["bowlStyle"])
        out.bio = ([text(place?["displayName"]?.given ?? place?["name"], 400)] + ["displayDOB", "displayBirthPlace", "displayHeight", "displayWeight", "displayDraft", "displayExperience"].map { text(p[$0], 400) } + style.map { text($0["description"], 400) }).filter { !$0.isEmpty }
        if let t = text(p["team"]?["displayName"], 400).nilIfEmpty { out.team = .init(name: t, logo: image(p["team"]?["logo"]) ?? image(p["team"]?["logos"]?[0]?["href"]) ?? "") }
        out.recordUrl = record(p["links"], id)
        out.summary = list(p["statsSummary"]?["statistics"], 12).map { .init(name: $0["displayName"]?.text?.nilIfEmpty ?? $0["name"]?.text ?? "", value: $0["displayValue"]?.text ?? "—") }
        out.summaryTitle = p["statsSummary"]?["displayName"]?.text ?? ""
        return out
    }

    private static let sports: [String: [String]] = [
        "soccer": ["soccer", "football"], "basketball": ["basketball"], "football": ["americanfootball"], "baseball": ["baseball"], "hockey": ["icehockey"], "combat": ["fighting", "mma"], "boxing": ["boxing"],
        "motorsport": ["motorsport"], "tennis": ["tennis"], "golf": ["golf"], "rugby": ["rugby", "rugbyleague", "rugbyunion"], "cricket": ["cricket"], "aussie": ["australianfootball", "australianrulesfootball", "aussierules"],
        "lacrosse": ["lacrosse"], "volleyball": ["volleyball"], "handball": ["handball"], "badminton": ["badminton"], "tabletennis": ["tabletennis"], "cycling": ["cycling"], "snooker": ["snooker"], "darts": ["darts"],
        "athletics": ["athletics"], "swimming": ["swimming"], "winter": ["skiing", "snowboarding", "wintersports"], "netball": ["netball"], "fieldhockey": ["fieldhockey"], "esports": ["esports"], "waterpolo": ["waterpolo"], "softball": ["softball"],
    ]
    private static let letters = JSRegex("[^a-z]", "g")
    /// `parseSportsDbAthleteBio`
    static func db(_ raw: JSON, _ id: String, _ group: String) -> AthleteProfile? {
        let found = list(raw["players"]).filter { $0["idPlayer"]?.text == id && sports[group]?.contains(letters.replacingAll(in: text($0["strSport"], 400).lowercased(), with: "")) == true }
        guard found.count == 1, let p = found.first, let name = text(p["strPlayer"], 400).nilIfEmpty else { return nil }
        var out = AthleteProfile(name: name)
        out.image = image(p["strCutout"]) ?? image(p["strThumb"]) ?? ""
        out.bio = ["strPosition", "strNationality", "dateBorn", "strBirthLocation", "strHeight", "strWeight"].map { text(p[$0], 400) }.filter { !$0.isEmpty }
        if let t = text(p["strTeam"], 400).nilIfEmpty { out.team = .init(name: t, logo: "") }
        out.recordUrl = "https://www.thesportsdb.com/player/\(id)"
        return out
    }

    // MARK: Clips

    private static let marks = JSRegex(#"\p{M}"#, "gu"), other = JSRegex("[^a-z0-9]+", "g"), pictures = JSRegex(#"(?:^|\.)(?:espncdn\.com|espn\.com|akamaized\.net)$"#)
    static func plain(_ s: String) -> String { JS.trim(other.replacingAll(in: JS.lowercased(marks.replacingAll(in: JS.normalizedNFKD(s), with: "")), with: " ")) }
    /// `parseAthleteVideos`: a search brings others too; only a clip that names this person is his.
    static func clips(_ raw: JSON, _ name: String, now: Int) -> [AthleteClip] {
        let needle = plain(name)
        guard needle.length >= 5 else { return [] }
        var seen = Set<String>(), out: [AthleteClip] = []
        for c in list(raw["results"]).filter({ $0["type"]?.string == "clips" }).flatMap({ list($0["contents"], 30) }) where out.count < 8 {
            let id = c["id"]?.text ?? "", title = (c["displayName"]?.text ?? "").take(300)
            guard digits.test(id), !seen.contains(id), " \(plain(title)) ".contains(" \(needle) ") else { continue }
            let ends = c["timeRestrictions"]?["expirationDate"]?.string.flatMap { JS.parseDate($0, timeZone: .current) }, starts = c["timeRestrictions"]?["embargoDate"]?.string.flatMap { JS.parseDate($0, timeZone: .current) }
            if ends.map({ $0 <= Double(now) }) == true || starts.map({ $0 > Double(now) }) == true { continue }
            seen.insert(id)
            let art = ESPNParse.httpsURL(c["image"]?["default"]?.string).flatMap { pictures.test($0.hostname) ? $0.text : nil }
            out.append(AthleteClip(id: id, title: title, image: art, url: "https://www.espn.com/video/clip/_/id/\(id)", duration: c["displayDuration"]?.string?.take(15), published: c["date"]?.string, expiresAt: ends))
        }
        return out
    }

    private static let channels = ["UFC": "ufc", "NBA": "NBA", "WNBA": "WNBA", "NFL": "NFL", "NHL": "NHL", "MLB": "MLB", "NASCAR": "NASCAR", "NXS": "NASCAR", "NCTS": "NASCAR", "F1": "Formula1", "INDY": "indycar"]
    /// `athleteYoutubeSearch`, opened outside.
    static func search(_ name: String, _ league: String) -> String {
        let e = JS.encodeURIComponent
        return channels[league].map { "https://www.youtube.com/@\($0)/search?query=\(e("\(name) highlights"))" } ?? "https://www.youtube.com/results?search_query=\(e("\(name) \(league) highlights"))"
    }

    // MARK: A portrait where the source of the event has none

    private static let sportNames = ["soccer": "Soccer", "basketball": "Basketball", "football": "American Football", "baseball": "Baseball", "hockey": "Ice Hockey", "combat": "Fighting", "boxing": "Boxing", "tennis": "Tennis", "golf": "Golf", "rugby": "Rugby",
                                     "cricket": "Cricket", "motorsport": "Motorsport", "volleyball": "Volleyball", "handball": "Handball", "badminton": "Badminton", "tabletennis": "Table Tennis", "snooker": "Snooker", "darts": "Darts", "cycling": "Cycling",
                                     "athletics": "Athletics", "swimming": "Swimming", "softball": "Softball", "aussie": "Australian Football", "lacrosse": "Lacrosse", "fieldhockey": "Field Hockey", "netball": "Netball", "waterpolo": "Water Polo", "winter": "Winter Sports"]
    private static let words: [String: JSRegex] = [
        "golf": #"\bgolfers?\b"#, "tennis": #"\btennis\b"#, "cycling": #"\b(?:cyclists?|cycling)\b"#, "athletics": #"\b(?:athletes?|sprinters?|runners?|hurdlers?|jumpers?|throwers?|decathletes?|heptathletes?|race walkers?|marathon)\b"#,
        "swimming": #"\b(?:swimmers?|divers?|water polo)\b"#, "winter": #"\b(?:skiers?|skiing|snowboarders?|skaters?|curlers?|bobsledders?|lugers?|biathletes?|biathlon)\b"#, "motorsport": #"\b(?:racing drivers?|drivers?|riders?|motorcycle racers?)\b"#,
        "boxing": #"\bboxers?\b"#, "combat": #"\b(?:mixed martial artists?|fighters?|wrestlers?|judokas?|karatekas?|taekwondo)\b"#, "snooker": #"\bsnooker\b"#, "darts": #"\bdarts\b"#, "badminton": #"\bbadminton\b"#, "tabletennis": #"\btable tennis\b"#,
        "soccer": #"\b(?:footballers?|soccer)\b"#, "basketball": #"\bbasketball\b"#, "baseball": #"\bbaseball\b"#, "football": #"\b(?:american football|football player)\b"#, "hockey": #"\bice hockey\b"#, "rugby": #"\brugby\b"#, "cricket": #"\bcricket(?:ers?)?\b"#,
        "volleyball": #"\bvolleyball\b"#, "handball": #"\bhandball\b"#, "softball": #"\bsoftball\b"#, "aussie": #"\bAustralian rules football(?:ers?)?\b"#, "lacrosse": #"\blacrosse\b"#, "fieldhockey": #"\bfield hockey\b"#, "netball": #"\bnetball\b"#, "waterpolo": #"\bwater polo\b"#,
    ].mapValues { JSRegex($0, "i") }

    /// `sportsDbAthletePortrait`: two of the same name are nobody.
    static func dbPortrait(_ raw: JSON, _ name: String, _ group: String, path: String) -> String? {
        guard let sport = sportNames[group] else { return nil }
        let gender = path == "tennis/atp" ? "male" : path == "tennis/wta" ? "female" : ""
        let found = list(raw["player"], 100).filter { p in
            plain(text(p["strPlayer"])) == plain(name) && plain(text(p["strSport"])) == plain(sport) && (gender.isEmpty || text(p["strGender"]).isEmpty || plain(text(p["strGender"])) == gender)
        }
        guard found.count == 1 else { return nil }
        return ESPNParse.portrait(found[0]["strCutout"]).nilIfEmpty ?? ESPNParse.portrait(found[0]["strThumb"]).nilIfEmpty
    }
    /// `wikipediaAthletePortrait`: the article has to say that this person does this sport.
    static func wikiPortrait(_ page: JSON, _ name: String, _ group: String) -> String? {
        guard page["type"]?.string == "standard", plain(text(page["title"])) == plain(name), let word = words[group], word.test("\(text(page["description"])) \(text(page["extract"], 400))") else { return nil }
        return ESPNParse.portrait(page["thumbnail"]?["source"]).nilIfEmpty ?? ESPNParse.portrait(page["originalimage"]?["source"]).nilIfEmpty
    }
}

/// Asks after one person at a time, and keeps the last ones.
public actor AthleteProfiles {
    private let feed: SportsFeed
    private let own: OwnSources
    private var kept: [String: (at: Int, value: AthleteProfile)] = [:], clips: [String: (until: Int, list: [AthleteClip])] = [:]
    public init(_ feed: SportsFeed, own: OwnSources) { self.feed = feed; self.own = own }

    private static let digits = JSRegex(#"^\d{1,20}$"#)
    private static let path = JSRegex(#"^(?:football|basketball|baseball|hockey|mma|tennis|racing|golf|soccer|rugby|cricket|lacrosse|volleyball|australian-football|field-hockey)\/[a-z0-9][a-z0-9.-]{0,70}$"#)

    /// nil when nobody answered; a profile without anything in it when there is nothing to say.
    public func profile(_ a: SportsAthlete, league tag: String, force: Bool = false) async -> AthleteProfile? {
        let l = feed.data.league(tag: tag), group = l?.group ?? "", key = "\(a.source):\(l?.path ?? ""):\(a.id)", now = feed.days.now()
        if !force, let hit = kept[key], now - hit.at < (hit.value.partial ? 60_000 : 3_600_000) { return hit.value }
        var out: AthleteProfile?
        if a.source == "f1" { out = await own.f1.profile(a, year: feed.days.year, force: force); if out == nil { return nil } }
        else if a.source == "nascar" { out = await own.nascar.profile(a, Nascar.Series(league: tag) ?? .cup, year: feed.days.year); if out == nil { return nil } }
        else if a.source == "opendota" { out = await own.esports.player(a); if out == nil { return nil } }
        else if a.source == "thesportsdb" {
            guard Self.digits.test(a.athleteId) else { return await face(AthleteProfile(name: a.name), a, l) }
            guard let raw = try? await feed.db.get("lookupplayer.php?id=\(a.athleteId)", keep: 3_600_000) else { return nil }
            out = AthletePages.db(raw, a.athleteId, group)
        } else if a.source == "espn", Self.digits.test(a.athleteId), let l, l.path.contains("/") {
            out = await espn(a, l)
            if out == nil { return nil }
        }
        let whole = await face(out ?? AthleteProfile(name: a.name), a, l)
        kept[key] = (now, whole)
        if kept.count > 30, let old = kept.min(by: { $0.value.at < $1.value.at })?.key { kept[old] = nil }
        return whole
    }

    private func espn(_ a: SportsAthlete, _ l: SportsLeague) async -> AthleteProfile? {
        let soccer = l.group == "soccer", common = "\(SportsFeed.web)/common/v3/sports/\(soccer ? "soccer/all" : l.path)/athletes/\(a.athleteId)"
        async let person = answer(common)
        async let record: (parts: [CareerPart], failed: Bool) = soccer ? football(l, a.athleteId) : career(l, a.athleteId)
        let (bio, stats) = await (person, record)
        guard bio.json != nil || !stats.parts.isEmpty else { return bio.failed || stats.failed ? nil : AthleteProfile(name: a.name) }
        var parts = stats.parts, failed = stats.failed
        if l.path.hasPrefix("mma/") { parts = bio.json.map { AthletePages.fights($0, a.athleteId) } ?? []; failed = bio.failed }
        var out = AthletePages.espn(bio.json, a.athleteId) ?? AthleteProfile(name: a.name)
        // What the summary has already isn't said twice.
        let season = bio.json?["season"]?["year"]?.text, told = Set(out.summary.map(\.name))
        out.career = parts.compactMap { p in
            var p = p
            if let s = p.season, s == season {
                let rest = p.descriptions.indices.filter { !told.contains(p.descriptions[$0]) }
                p.labels = rest.map { p.labels[$0] }; p.totals = rest.map { p.totals[$0] }; p.descriptions = rest.map { p.descriptions[$0] }
            }
            return p.totals.isEmpty && p.rows.isEmpty ? nil : p
        }
        out.summaryTitle = l.group == "combat" ? trKey("Career record") : out.summaryTitle.nilIfEmpty ?? trKey("Stats")
        out.partial = failed || (bio.failed && out.career.isEmpty)
        return out
    }

    /// A 404 says that there is nothing, which is an answer.
    private func answer(_ url: String) async -> (json: JSON?, failed: Bool) {
        do { return (try await feed.http.json(url), false) } catch let e as HTTPStatus { return (nil, e.status != 404) } catch { return (nil, true) }
    }

    private func career(_ l: SportsLeague, _ id: String) async -> (parts: [CareerPart], failed: Bool) {
        guard Self.path.test(l.path), !l.path.hasPrefix("cricket/"), !l.path.hasPrefix("mma/") else { return ([], false) }
        let name = String(l.path.split(separator: "/")[1])
        if l.path.hasPrefix("golf/") {
            let base = "\(SportsFeed.core)/golf/leagues/\(name)", log = await answer("\(base)/athletes/\(id)/statisticslog")
            for season in (log.json.map { AthletePages.golfSeasons($0, name, id) } ?? []).prefix(3) {
                let s = await answer("\(base)/seasons/\(season)/types/2/athletes/\(id)/statistics/0")
                if s.failed { return ([], true) }
                if let found = s.json.map({ AthletePages.golf($0, name, id, season) }), !found.isEmpty { return (found, false) }
            }
            return ([], log.failed)
        }
        if l.path.hasPrefix("tennis/") { let a = await answer("\(SportsFeed.core)/tennis/leagues/\(name)/athletes/\(id)/statistics"); return (a.json.map(AthletePages.core) ?? [], a.failed) }
        let a = await answer("\(SportsFeed.web)/common/v3/sports/\(l.path)/athletes/\(id)/stats")
        return (a.json.map(AthletePages.web) ?? [], a.failed)
    }

    /// `fetchSoccerCareer`
    private func football(_ l: SportsLeague, _ id: String) async -> (parts: [CareerPart], failed: Bool) {
        let name = String(l.path.dropFirst("soccer/".count))
        guard l.path.hasPrefix("soccer/"), name != "all" else { return ([], false) }
        let base = "\(SportsFeed.core)/soccer/leagues/\(name)"
        async let a = answer("\(base)/athletes/\(id)/statistics"), b = answer("\(base)/athletes/\(id)/seasons?limit=100")
        let (totals, index) = await (a, b)
        if totals.failed && index.failed { return ([], true) }
        let years = AthletePages.soccerSeasons(index.json, name)
        var got: [String: JSON] = [:], failed = totals.failed || index.failed
        await withTaskGroup(of: (String, JSON?, Bool).self) { group in
            var rest = years[...]
            func start() { if let y = rest.popFirst() { group.addTask { let r = await self.answer("\(base)/seasons/\(y)/types/1/athletes/\(id)/statistics"); return (y, r.json, r.failed) } } }
            for _ in 0..<3 { start() }
            while let (y, j, bad) = await group.next() {
                if let j, j["splits"]?["categories"]?.array?.isEmpty == false { got[y] = j }
                failed = failed || bad
                start()
            }
        }
        return (AthletePages.soccer(totals.json, years.compactMap { y in got[y].map { (y, $0) } }), failed)
    }

    /// A portrait from where one is published, when the profile has none.
    private func face(_ p: AthleteProfile, _ a: SportsAthlete, _ l: SportsLeague?) async -> AthleteProfile {
        guard p.image.isEmpty, a.image?.isEmpty != false || ESPNParse.portrait(a.image.map { .string($0) }).isEmpty, let l, a.name.length > 1 else { return p }
        var out = p
        let e = JS.encodeURIComponent
        if let j = try? await feed.db.get("searchplayers.php?p=\(e(a.name))", keep: 86_400_000), let u = AthletePages.dbPortrait(j, a.name, l.group, path: l.path) { out.image = u; return out }
        if let j = await feed.http.jsonOrNil("https://en.wikipedia.org/api/rest_v1/page/summary/\(e(a.name.replacingOccurrences(of: " ", with: "_")))"), let u = AthletePages.wikiPortrait(j, a.name, l.group) { out.image = u }
        return out
    }

    /// nil when the search couldn't be asked.
    public func clips(_ name: String, sport: String) async -> [AthleteClip]? {
        let key = "\(sport):\(AthletePages.plain(name))", now = feed.days.now()
        if let hit = clips[key], hit.until > now { return hit.list }
        guard let j = await feed.http.jsonOrNil("\(SportsFeed.web)/search/v2?query=\(JS.encodeURIComponent("\(name) \(sport)"))&limit=20&type=clips", seconds: 8), !JS.truthy(j["errors"]) else { return nil }
        let list = AthletePages.clips(j, name, now: now)
        clips[key] = (min(now + 3_600_000, list.compactMap(\.expiresAt).map { Int($0) }.min() ?? .max), list)
        return list
    }
    public nonisolated func youtube(_ name: String, league: String) -> String { AthletePages.search(name, league) }
}
