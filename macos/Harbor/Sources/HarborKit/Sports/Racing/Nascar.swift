import Foundation

/// NASCAR's published feeds (nascar-data.ts): the race, the points, the drivers.
public enum Nascar {
    /// Cup, the second series, trucks.
    public enum Series: Int, Codable, Sendable { case cup = 1, second, trucks
        public var name: String { self == .cup ? "Cup" : self == .second ? "Xfinity" : "Trucks" }
        var slug: String { ["", "nascar-cup-series", "nascar-xfinity-series", "nascar-craftsman-truck-series"][rawValue] }
        public init?(league tag: String) { switch tag { case "NASCAR": self = .cup; case "NXS": self = .second; case "NCTS": self = .trucks; default: return nil } }
    }
    public struct Driver: Codable, Hashable, Sendable, Identifiable {
        public var id: String, name: String
        public var image: String?, large: String?
        public var number: String?, team: String?, make: String?
        public var url: String?, born: String?, hometown: String?, crewChief: String?
        public var athlete: SportsAthlete { SportsAthlete(athleteId: id, name: name, source: "nascar", image: image ?? large) }
    }
    public struct Figures: Codable, Hashable, Sendable {
        public var starts: Double?, wins: Double?, poles: Double?, top5: Double?, top10: Double?, lapsLed: Double?, dnf: Double?
    }
    public struct Standing: Codable, Hashable, Sendable, Identifiable {
        public var driver: Driver
        public var position: Double?, points: Double?, playoffPoints: Double?
        public var figures: Figures
        public var id: String { driver.id }
    }
    public struct Result: Codable, Hashable, Sendable, Identifiable {
        public var driver: Driver
        public var position: Double?, grid: Double?, laps: Double?, lapsLed: Double?
        public var status: String?
        public var points: Double?
        public var speed: Double?
        public var delta: String?
        public var id: String { driver.id }
    }
    public struct Session: Codable, Hashable, Sendable, Identifiable { public var id: String, name: String, startMs: Int, type: String }
    public struct Race: Codable, Hashable, Sendable {
        public var raceId: String, season: Int, series: Series
        public var name: String, trackName: String
        public var trackId: Int?
        public var startMs: Int?
        public var scheduledLaps: Double?, completedLaps: Double?, miles: Double?
        public var state: SportsGame.State
        public var results: [Result], sessions: [Session]
        public var partial: Bool
        public var page: String { "https://www.nascar.com/results/racecenter/\(season)/\(series.slug)/" }
    }
    public struct CareerSeason: Codable, Hashable, Sendable { public var season: Int; public var series: Series; public var figures: Figures }

    // MARK: Reading

    private static func text(_ v: JSON?) -> String { JS.trim(v?.string ?? "").take(500) }
    private static func some(_ v: JSON?) -> String? { text(v).nilIfEmpty }
    static func number(_ v: JSON?) -> Double? { v == nil || v == .null || v?.string == "" ? nil : ESPNParse.number(v).flatMap { $0.isFinite ? $0 : nil } }
    private static func positive(_ v: JSON?) -> Double? { number(v).flatMap { $0 > 0 ? $0 : nil } }
    private static let digits = JSRegex(#"^\d+$"#)
    static func id(_ v: JSON?) -> String { v?.text.flatMap { digits.test($0) ? $0 : nil } ?? "" }
    static func list(_ v: JSON?, _ max: Int = 1000) -> [JSON] { Array((v?.array ?? []).prefix(max)) }
    /// Pictures and pages of nascar.com itself, nothing else.
    static func official(_ v: String?) -> String? {
        guard let u = v.flatMap({ WebURL(JS.trim($0)) }), u.scheme == "https", u.hostname == "nascar.com" || u.hostname.hasSuffix(".nascar.com"), !u.host.contains("@"), !(v ?? "").contains("@") else { return nil }
        return u.text
    }
    private static let second = JSRegex("xfinity|oreilly", "i"), truck = JSRegex("truck", "i"), born = JSRegex(#"^\d{4}-\d{2}-\d{2}"#), zoned = JSRegex(#"[zZ]|[+-]\d\d:\d\d$"#)

    static func drivers(_ j: JSON, _ series: Series) -> [Driver] {
        list(j["response"]).compactMap { r in
            let i = id(r["Nascar_Driver_ID"]), name = text(r["Full_Name"]), s = text(r["Driver_Series"])
            guard !i.isEmpty, !name.isEmpty else { return nil }
            let here = s == series.slug || (series == .second && second.test(s)) || (series == .trucks && truck.test(s)), home = [text(r["Hometown_City"]), text(r["Hometown_State"]), text(r["Hometown_Country"])].filter { !$0.isEmpty }.joined(separator: ", ")
            return Driver(id: i, name: name, image: official(r["Image_Small"]?.string) ?? official(r["Image"]?.string), large: official(r["Firesuit_Image"]?.string) ?? official(r["Firesuit_Image_Small"]?.string),
                          number: here ? some(r["Badge"]) : nil, team: here ? some(r["Team"]) : nil, make: nil, url: official(r["Driver_Page"]?.string), born: born.test(text(r["DOB"])) ? text(r["DOB"]).take(10) : nil,
                          hometown: home.nilIfEmpty, crewChief: here ? some(r["Crew_Chief"]) : nil)
        }
    }
    private static func driver(_ r: JSON, _ all: [Driver]) -> Driver? {
        let i = id(r["driver_id"]), info = all.first { $0.id == i }, name = some(r["driver_fullname"]) ?? some(r["driver_name"]) ?? info?.name ?? ""
        guard !i.isEmpty, !name.isEmpty else { return nil }
        var d = info ?? Driver(id: i, name: name)
        d.name = name
        d.number = some(r["car_number"]) ?? some(r["car_no"]) ?? info?.number
        d.team = some(r["team_name"]) ?? info?.team
        d.make = some(r["car_make"]) ?? some(r["manufacturer"]) ?? info?.make
        return d
    }

    static func standings(_ j: JSON, _ drivers: [Driver]) -> [Standing] {
        list(j, 150).compactMap { r in
            driver(r, drivers).map { Standing(driver: $0, position: positive(r["position"]), points: number(r["points"]), playoffPoints: number(r["playoff_points"]),
                                              figures: Figures(starts: number(r["starts"]), wins: number(r["wins"]), poles: number(r["poles"]), top5: number(r["top_5"]), top10: number(r["top_10"]), lapsLed: number(r["laps_led"]), dnf: number(r["dnf"]))) }
        }.stableSorted { ($0.position ?? 999) < ($1.position ?? 999) }
    }

    private static func utc(_ v: JSON?) -> Int? { let s = text(v); return JS.parseDate(zoned.test(s) ? s : "\(s)Z", timeZone: .gmt).map { Int($0) } }
    private static let eastern = TimeZone(identifier: "America/New_York")!
    static func start(_ r: JSON) -> Int? {
        if let race = list(r["schedule"], 100).first(where: { number($0["run_type"]) == 3 && !text($0["start_time_utc"]).isEmpty }) { return utc(race["start_time_utc"]) }
        let raw = some(r["date_scheduled"]) ?? text(r["race_date"])
        if zoned.test(raw) { return JS.parseDate(raw, timeZone: .gmt).map { Int($0) } }
        // A date without a zone is Eastern.
        guard let at = JS.parseDate("\(raw)Z", timeZone: .gmt) else { return nil }
        return Int(at) - eastern.secondsFromGMT(for: Date(timeIntervalSince1970: at / 1000)) * 1000
    }

    private static let odd = JSRegex("[^a-z0-9]", "g"), accents = JSRegex("[\u{300}-\u{36f}]", "g")
    private static func plain(_ s: String) -> String { odd.replacingAll(in: JS.lowercased(accents.replacingAll(in: JS.normalizedNFKD(s), with: "")), with: "") }
    static func year(_ ms: Int) -> Int { Int(isoOf(ms).prefix(4)) ?? 0 }

    static func match(_ g: SportsGame, _ calendar: JSON) -> JSON? {
        guard let s = Series(league: g.league) else { return nil }
        let name = plain(g.context?.name.nilIfEmpty ?? g.home.name), venue = plain(g.context?.venue ?? ""), season = Double(year(g.startMs))
        let found = list(calendar["series_\(s.rawValue)"], 100).compactMap { r -> (JSON, Int)? in
            guard number(r["series_id"]) == Double(s.rawValue), number(r["race_season"]) == season, !id(r["race_id"]).isEmpty, let at = start(r), abs(at - g.startMs) <= 36 * 3_600_000 else { return nil }
            let race = plain(text(r["race_name"])), track = plain(text(r["track_name"]))
            let score = !name.isEmpty && name == race ? 3 : name.length > 12 && race.length > 12 && (name.contains(race) || race.contains(name)) ? 2 : (venue.length > 8 && venue == track) || (track.length > 12 && name.hasSuffix(track)) ? 1 : 0
            return score > 0 ? (r, score) : nil
        }.stableSorted { $0.1 > $1.1 }
        // Two races at one track have to be told apart by name, not by the nearest time.
        return found.first.flatMap { f in found.count < 2 || f.1 > found[1].1 ? f.0 : nil }
    }

    static func race(_ g: SportsGame, _ scheduled: JSON, weekend: JSON?, _ drivers: [Driver], live: JSON? = nil) -> Race? {
        guard let s = Series(league: g.league), let season = number(scheduled["race_season"]) else { return nil }
        let i = id(scheduled["race_id"]), series = Double(s.rawValue)
        let event = list(weekend?["weekend_race"], 10).first { id($0["race_id"]) == i && number($0["series_id"]) == series && number($0["race_season"]) == season }
        let info = event ?? scheduled, runs = list(weekend?["weekend_runs"], 30).filter { id($0["race_id"]) == i }
        let done = g.state == .post || info["inspection_complete"]?.bool == true || positive(info["winner_driver_id"]) != nil
        let official = list(info["results"], 100).filter { (!JS.truthy($0["race_id"]) || id($0["race_id"]) == i) && (!JS.truthy($0["series_id"]) || number($0["series_id"]) == series) }, hasResults = !official.isEmpty
        var results = (hasResults ? official : list(runs.first { number($0["run_type"]) == 2 }?["results"], 100)).compactMap { r -> Result? in
            guard let d = driver(r, drivers) else { return nil }
            func nonzero(_ v: JSON?) -> Double? { number(v).flatMap { $0 == 0 ? nil : $0 } }
            let delta: String? = nonzero(r["diff_laps"]) != nil ? "\(r["diff_laps"]?.text ?? "") laps" : positive(r["diff_time"]) != nil ? "\(r["diff_time"]?.text ?? "")s" : nil
            return Result(driver: d, position: hasResults ? positive(r["finishing_position"]) : nil,
                          grid: positive(r["starting_position"]) ?? positive(r["qualifying_position"]) ?? (hasResults ? nil : positive(r["finishing_position"])),
                          laps: number(r["laps_completed"]), lapsLed: number(r["laps_led"]), status: some(r["finishing_status"]) ?? some(r["comment"]), points: number(r["points_earned"]),
                          speed: nonzero(r["qualifying_speed"]) ?? number(r["best_lap_speed"]), delta: delta)
        }
        let running = g.state == .live && !done && id(live?["race_id"]) == i && number(live?["series_id"]) == series && number(live?["run_type"]) == 3
        if running {
            results = list(live?["vehicles"], 100).compactMap { r in
                let who = r["driver"], name = JSRegex(#"\s*\(C\)$"#).replacingAll(in: text(who?["full_name"]), with: "")
                let row: JSON = .object(["driver_id": who?["driver_id"] ?? .null, "driver_name": .string(name), "car_number": r["vehicle_number"] ?? .null, "manufacturer": r["vehicle_manufacturer"] ?? .null])
                guard let d = driver(row, drivers) else { return nil }
                let before = results.first { $0.driver.id == d.id }
                let led = list(r["laps_led"], 100).reduce(0.0) { $0 + max(0, (number($1["end_lap"]) ?? 0) - (number($1["start_lap"]) ?? 0) + 1) }
                return Result(driver: d, position: positive(r["running_position"]), grid: positive(r["starting_position"]), laps: number(r["laps_completed"]), lapsLed: led, status: before?.status, points: before?.points,
                              speed: number(r["last_lap_speed"]), delta: number(r["delta"]).map(JS.string))
            }
        }
        let sessions = list(info["schedule"], 100).compactMap { x -> Session? in
            guard let t = number(x["run_type"]), let type = [1.0: "practice", 2.0: "qualifying", 3.0: "race"][t], let at = utc(x["start_time_utc"]) else { return nil }
            return Session(id: "\(i):\(Int(t)):\(at)", name: text(x["event_name"]), startMs: at, type: type)
        }
        return Race(raceId: i, season: Int(season), series: s, name: text(info["race_name"]), trackName: text(info["track_name"]), trackId: Int(id(info["track_id"])), startMs: start(info), scheduledLaps: positive(info["scheduled_laps"]),
                    completedLaps: running ? number(live?["lap_number"]) : done ? number(info["actual_laps"]) : nil, miles: positive(info["scheduled_distance"]), state: done ? .post : g.state,
                    results: results.stableSorted { ($0.position ?? $0.grid ?? 999) < ($1.position ?? $1.grid ?? 999) }, sessions: sessions, partial: event == nil)
    }
}

public actor NascarSource {
    static let base = "https://cf.nascar.com"
    private let http: SportsHTTP
    private let now: @Sendable () -> Int
    private var kept: [String: (until: Int, value: any Sendable)] = [:]

    init(_ http: SportsHTTP, now: @escaping @Sendable () -> Int) { self.http = http; self.now = now }

    private func cached<T: Sendable>(_ key: String, _ keep: Int, _ ask: () async -> T?) async -> T? {
        if let hit = kept[key], hit.until > now(), let v = hit.value as? T { return v }
        guard let v = await ask() else { return nil }
        kept[key] = (now() + keep, v)
        if kept.count > 36, let first = kept.min(by: { $0.value.until < $1.value.until }) { kept[first.key] = nil }
        return v
    }
    private func json(_ path: String) async -> JSON? { await http.jsonOrNil("\(Self.base)/\(path)", seconds: 10) }

    private func roster(_ year: Int, _ s: Nascar.Series) async -> [Nascar.Driver]? {
        await cached("drivers:\(year):\(s.rawValue)", 6 * 3_600_000) { await json("cacher/\(year)/\(s.rawValue)/drivers-combined-feed-v2.json").map { Nascar.drivers($0, s) } }
    }

    public func standings(_ year: Int, _ s: Nascar.Series) async -> [Nascar.Standing]? {
        await cached("standings:\(year):\(s.rawValue)", 120_000) {
            guard let points = await json("cacher/\(year)/\(s.rawValue)/points-feed.json"), points.array != nil else { return nil }
            return Nascar.standings(points, await roster(year, s) ?? [])
        }
    }

    public func race(_ g: SportsGame) async -> Nascar.Race? {
        guard let s = Nascar.Series(league: g.league) else { return nil }
        let year = Nascar.year(g.startMs)
        return await cached("event:\(g.id):\(g.startMs):\(g.state.rawValue)", g.state == .live ? 20_000 : 300_000) {
            guard let calendar = await cached("calendar:\(year)", 3_600_000, { await json("cacher/\(year)/race_list_basic.json") }), let row = Nascar.match(g, calendar) else { return nil }
            let drivers = await roster(year, s)
            let weekend = await json("cacher/\(year)/\(s.rawValue)/\(Nascar.id(row["race_id"]))/weekend-feed.json"), live = g.state == .live ? await json("live/feeds/live-feed.json") : nil
            var r = Nascar.race(g, row, weekend: weekend, drivers ?? [], live: live)
            if drivers == nil || (g.state == .live && live == nil) { r?.partial = true }
            return r
        }
    }

    func profile(_ a: SportsAthlete, _ s: Nascar.Series, year: Int) async -> AthleteProfile? {
        let table = await standings(year, s), standing = table?.first { $0.driver.id == a.athleteId }
        var driver = standing?.driver
        if driver?.url == nil { driver = await roster(year, s)?.first { $0.id == a.athleteId } ?? driver }
        guard let d = driver else { return nil }
        var career: [Nascar.CareerSeason] = []
        if let url = d.url { career = await cached("career:\(d.id)", 86_400_000) { (try? await http.text(url, seconds: 10)).map { NascarPage.career($0, at: url, thisYear: year) } } ?? [] }
        if let f = standing?.figures, !career.contains(where: { $0.season == year && $0.series == s }) { career.insert(.init(season: year, series: s, figures: f), at: 0) }

        func shown(_ n: Double?) -> String { n.map(JS.string) ?? "—" }
        var p = AthleteProfile(name: d.name)
        p.image = d.large ?? d.image ?? ""
        p.bio = [d.number.map { "#\($0)" }, d.make, d.hometown, d.born, d.crewChief].compactMap { $0 }
        p.team = d.team.map { .init(name: $0, logo: "") }
        p.recordUrl = d.url
        if let t = standing {
            p.summaryTitle = trKey("Season statistics")
            let f = t.figures
            p.summary = [(trKey("Position"), t.position), (trKey("Points"), t.points), (trKey("Wins"), f.wins), (trKey("Starts"), f.starts), (trKey("Top 5"), f.top5), (trKey("Top 10"), f.top10), (trKey("Poles"), f.poles), (trKey("Laps led"), f.lapsLed)]
                .map { .init(name: $0.0, value: shown($0.1)) }
        }
        if !career.isEmpty {
            let labels = [trKey("Starts"), trKey("Wins"), trKey("Top 5"), trKey("Top 10"), trKey("Poles"), trKey("Laps led")]
            // Oldest first, as the other records are.
            p.career = [CareerPart(name: trKey("Career statistics"), rowLabel: trKey("Season"), teamLabel: trKey("Racing series"), labels: labels, descriptions: labels, rows: career.reversed().map { c in
                let f = c.figures
                return .init(season: String(c.season), team: c.series.name, teamLogo: nil, values: [f.starts, f.wins, f.top5, f.top10, f.poles, f.lapsLed].map(shown))
            })]
        }
        return p
    }
}
