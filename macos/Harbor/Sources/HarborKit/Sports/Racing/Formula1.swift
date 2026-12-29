import Foundation

/// The Formula 1 season as Jolpica has it (f1-data.ts), with faces from OpenF1.
public enum F1 {
    public struct Driver: Codable, Hashable, Sendable, Identifiable {
        public var id: String, given: String, family: String
        public var number: String?, code: String?
        public var born: String, nationality: String
        public var name: String { "\(given) \(family)" }
        public var athlete: SportsAthlete { SportsAthlete(athleteId: id, name: name, source: "f1") }
    }
    public struct Standing: Codable, Hashable, Sendable, Identifiable {
        public var position: String, points: String, wins: String
        public var driver: Driver?
        /// The teams driven for, or the constructor itself.
        public var teams: [String]
        public var id: String { driver?.id ?? teams.joined(separator: ",") }
    }
    public struct Table: Codable, Hashable, Sendable { public var round: String; public var rows: [Standing] }
    public struct Race: Codable, Hashable, Sendable, Identifiable {
        public var round: String, name: String, date: String
        public var startMs: Int?
        public var circuit: String, circuitName: String, place: String
        public var position: String?, grid: String?, points: String?
        public var id: String { round }
    }
    public struct Season: Hashable, Sendable {
        public var drivers: Table?, constructors: Table?
        public var races: [Race]?
        public var faces: [String: String] = [:]
        public var partial: Bool { drivers == nil || constructors == nil || races == nil }
        public init() {}

        /// The race of an event, or the next one.
        public func race(for g: SportsGame?, now: Int) -> Race? {
            guard let g else { return races?.first { ($0.startMs ?? 0) >= now - 86_400_000 } }
            return races?.first { r in r.startMs.map { abs($0 - g.startMs) < 36 * 3_600_000 } == true }
        }
    }

    private static func text(_ v: JSON?) -> String { v?.text ?? "" }

    static func driver(_ j: JSON?) -> Driver? {
        guard let j, let id = j["driverId"]?.string?.nilIfEmpty else { return nil }
        return Driver(id: id, given: text(j["givenName"]), family: text(j["familyName"]), number: j["permanentNumber"]?.text, code: j["code"]?.text, born: text(j["dateOfBirth"]), nationality: text(j["nationality"]))
    }
    static func table(_ j: JSON) -> Table? {
        guard let l = j["MRData"]?["StandingsTable"]?["StandingsLists"]?.array?.first else { return nil }
        let rows = (l["DriverStandings"] ?? l["ConstructorStandings"])?.array ?? []
        return Table(round: text(l["round"]), rows: rows.map { r in
            Standing(position: text(r["position"]), points: text(r["points"]), wins: text(r["wins"]), driver: driver(r["Driver"]),
                     teams: r["Constructor"].map { [text($0["name"])] } ?? (r["Constructors"]?.array ?? []).map { text($0["name"]) })
        })
    }
    static func races(_ j: JSON) -> [Race]? {
        j["MRData"]?["RaceTable"]?["Races"]?.array?.map { r in
            let c = r["Circuit"], l = c?["Location"], result = r["Results"]?.array?.first, date = text(r["date"])
            return Race(round: text(r["round"]), name: text(r["raceName"]), date: date, startMs: JS.parseDate("\(date)T\(r["time"]?.string ?? "12:00:00Z")", timeZone: .gmt).map { Int($0) },
                        circuit: text(c?["circuitId"]), circuitName: text(c?["circuitName"]), place: [text(l?["locality"]), text(l?["country"])].filter { !$0.isEmpty }.joined(separator: ", "),
                        position: result?["positionText"]?.text, grid: result?["grid"]?.text, points: result?["points"]?.text)
        }
    }

    /// The outlines of the circuits, for the ones there is a drawing of.
    public static func track(_ circuit: String, _ data: SportsData = .current) -> SportsData.Circuit? { data.circuits[circuit] }
}

/// Jolpica allows four requests a second: they start one after another.
public actor F1Source {
    static let base = "https://api.jolpi.ca/ergast/f1"
    private let http: SportsHTTP
    private let now: @Sendable () -> Int
    private var kept: [String: (at: Int, value: JSON)] = [:]
    private var next = 0
    private var faces: [String: String]?

    init(_ http: SportsHTTP, now: @escaping @Sendable () -> Int) { self.http = http; self.now = now }

    /// What it said last stays when it doesn't answer.
    private func get(_ path: String, force: Bool = false) async -> JSON? {
        if !force, let hit = kept[path], now() - hit.at < 900_000 { return hit.value }
        let wait = next - now()
        next = max(next, now()) + 350
        if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
        guard !Task.isCancelled, let j = await http.jsonOrNil("\(Self.base)/\(path)", seconds: 10), j["MRData"]?.object != nil else { return kept[path]?.value }
        kept[path] = (now(), j)
        if kept.count > 80, let oldest = kept.min(by: { $0.value.at < $1.value.at }) { kept[oldest.key] = nil }
        return j
    }

    private func portraits() async -> [String: String] {
        if let faces { return faces }
        guard let list = await http.jsonOrNil("https://api.openf1.org/v1/drivers?session_key=latest")?.array else { return [:] }
        let out = Dictionary(list.compactMap { d in d["name_acronym"]?.string.flatMap { a in ESPNParse.httpsURL(d["headshot_url"]?.string ?? "").map { (a, $0.text) } } }) { a, _ in a }
        faces = out
        return out
    }

    public func season(_ year: Int, force: Bool = false) async -> F1.Season {
        async let faces = portraits()
        var s = F1.Season()
        s.drivers = await get("\(year)/driverstandings/?limit=100", force: force).flatMap(F1.table)
        s.constructors = await get("\(year)/constructorstandings/?limit=100", force: force).flatMap(F1.table)
        s.races = await get("\(year)/?limit=100", force: force).flatMap(F1.races)
        s.faces = await faces
        return s
    }

    /// Who somebody is and what they have won; nil when it can't be asked.
    func profile(_ a: SportsAthlete, year: Int, force: Bool) async -> AthleteProfile? {
        let id = JS.encodeURIComponent(a.athleteId)
        let table = await get("\(year)/driverstandings/?limit=100", force: force).flatMap(F1.table)
        guard let s = table?.rows.first(where: { $0.driver?.id == a.athleteId }), let d = s.driver else { return nil }
        var p = AthleteProfile(name: d.name)
        p.image = await portraits()[d.code ?? ""] ?? ""
        p.bio = [d.nationality, d.number.map { "#\($0)" } ?? "", d.born].filter { !$0.isEmpty }
        p.team = s.teams.first.map { .init(name: s.teams.count > 1 ? s.teams.joined(separator: " · ") : $0, logo: "") }
        p.summaryTitle = trKey("Career statistics")
        for (label, path) in [(trKey("Career wins"), "results/1"), (trKey("Pole positions"), "qualifying/1"), (trKey("Race entries"), "results")] {
            if let n = await get("drivers/\(id)/\(path)/?limit=1", force: force)?["MRData"]?["total"]?.text { p.summary.append(.init(name: label, value: n)) } else { p.partial = true }
        }
        p.summary.append(.init(name: trKey("Points"), value: s.points))
        if let races = await get("\(year)/drivers/\(id)/results/?limit=100", force: force).flatMap(F1.races) {
            if !races.isEmpty {
                p.career = [CareerPart(name: trKey("Season results"), season: String(year), rowLabel: trKey("Race"), labels: [trKey("Grid"), trKey("Position"), trKey("Points")], descriptions: [trKey("Starting grid"), trKey("Position"), trKey("Points")],
                                       rows: races.map { .init(season: $0.name, team: "", teamLogo: nil, values: [$0.grid ?? "—", $0.position ?? "—", $0.points ?? "—"]) })]
            }
        } else { p.partial = true }
        return p
    }
}

/// Where racing and esports get their own figures.
public struct OwnSources: Sendable {
    public let f1: F1Source, nascar: NascarSource, esports: EsportsSource
    public init(_ feed: SportsFeed) { f1 = F1Source(feed.http, now: feed.days.now); nascar = NascarSource(feed.http, now: feed.days.now); esports = EsportsSource(feed.http, now: feed.days.now) }
}
