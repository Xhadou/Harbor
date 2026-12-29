/// `customCalendar` as the Calendar's filters read and change it (calendar/config); whatever else stands in it stays.
public struct CalendarChoices: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case movie, tv, anime }
    public enum Group: String, CaseIterable, Sendable { case genres, services = "watchProviders", countries = "originCountries", people = "trackedPeople" }
    public enum Trakt: String, CaseIterable, Sendable { case anticipated = "includeTraktAnticipated", watchlist = "includeTraktWatchlist" }

    public struct Genre: Hashable, Sendable, Identifiable {
        public var number: Int, name: String, kind: Kind
        public var id: String { "\(kind.rawValue):\(number)" }
    }

    public struct Named: Hashable, Sendable, Identifiable {
        public var number: Int, name: String
        /// TMDB's path of a person's photo, or its whole address.
        public var photo: String?
        public var id: String { String(number) }
    }

    public struct Country: Hashable, Sendable, Identifiable { public var id: String, name: String }

    public private(set) var json: JSON.Object

    public init(settings: JSON.Object?) { json = settings?.object("customCalendar") ?? JSON.Object() }

    /// The films' genres, and the shows' that films have no name for.
    public static let genres: [Genre] = Genres.movie.map { Genre(number: $0.id, name: $0.name, kind: .movie) }
        + Genres.tv.filter { t in !Genres.movie.contains { $0.name == t.name } }.map { Genre(number: $0.id, name: $0.name, kind: .tv) }

    public static let services: [Named] = [
        (8, "Netflix"), (9, "Prime Video"), (337, "Disney+"), (384, "Max"), (15, "Hulu"), (350, "Apple TV+"), (531, "Paramount+"), (386, "Peacock"), (257, "FuboTV"), (283, "Crunchyroll"),
    ].map { Named(number: $0.0, name: $0.1) }

    public static let countries: [Country] = [
        ("US", trKey("United States")), ("GB", trKey("United Kingdom")), ("CA", trKey("Canada")), ("AU", trKey("Australia")), ("JP", trKey("Japan")), ("KR", trKey("South Korea")), ("CN", trKey("China")),
        ("FR", trKey("France")), ("DE", trKey("Germany")), ("ES", trKey("Spain")), ("IT", trKey("Italy")), ("IN", trKey("India")), ("MX", trKey("Mexico")), ("BR", trKey("Brazil")),
    ].map { Country(id: $0.0, name: $0.1) }

    // MARK: What is chosen

    public func shows(_ k: Kind) -> Bool { json.object("mediaTypes")?.bool(k.rawValue) != false }
    public func has(_ t: Trakt) -> Bool { json.bool(t.rawValue) ?? false }
    public func has(_ g: Genre) -> Bool { objects(.genres).contains { $0.int("id") == g.number && $0.content("mediaType") == g.kind.rawValue } }
    public func has(service: Int) -> Bool { objects(.services).contains { $0.int("id") == service } }
    public func has(country: String) -> Bool { (json.strings(Group.countries.rawValue) ?? []).contains(country) }
    public var people: [Named] { objects(.people).compactMap { o in o.int("id").map { Named(number: $0, name: o.content("name") ?? "", photo: o.content("profile")) } } }

    public func count(_ g: Group) -> Int { json.array(g.rawValue)?.count ?? 0 }
    /// How many filters are on: what is shown of films, shows and anime isn't one.
    public var active: Int { Group.allCases.reduce(0) { $0 + count($1) } + Trakt.allCases.filter(has).count }

    /// The names of what is chosen in a group, as they were stored.
    public func names(_ g: Group) -> [String] {
        g == .countries ? (json.strings(g.rawValue) ?? []).map { c in Self.countries.first { $0.id == c }?.name ?? c } : objects(g).compactMap { $0.content("name") }
    }

    private func objects(_ g: Group) -> [JSON.Object] { (json.array(g.rawValue) ?? []).compactMap(\.object) }

    // MARK: Changing it

    public mutating func toggle(_ k: Kind) {
        var kinds = json.object("mediaTypes") ?? JSON.Object()
        // All three are written, as the other apps expect to find them.
        for one in Kind.allCases { kinds[one.rawValue] = .bool(one == k ? !shows(one) : shows(one)) }
        json["mediaTypes"] = .object(kinds)
    }

    public mutating func toggle(_ t: Trakt) { json[t.rawValue] = .bool(!has(t)) }

    public mutating func toggle(_ g: Genre) {
        flip(.genres, has(g), JSON.object(["id": JSON(g.number), "name": .string(g.name), "mediaType": .string(g.kind.rawValue)])) { $0["id"]?.looseInt == g.number && $0["mediaType"]?.string == g.kind.rawValue }
    }

    public mutating func toggle(service s: Named) { flip(.services, has(service: s.number), JSON.object(["id": JSON(s.number), "name": .string(s.name)])) { $0["id"]?.looseInt == s.number } }

    public mutating func toggle(country c: String) { flip(.countries, has(country: c), .string(c)) { $0.string == c } }

    /// `photo` is kept as TMDB's path, without the address in front.
    public mutating func follow(_ p: PersonHit) {
        guard !people.contains(where: { $0.number == p.id }) else { return }
        let path = p.photo?.split(on: "/").last.map { "/\($0)" }
        flip(.people, false, JSON.object(["id": JSON(p.id), "name": .string(p.name), "profile": path.map(JSON.string) ?? .null, "role": "any"])) { _ in false }
    }

    public mutating func unfollow(_ number: Int) { flip(.people, true, .null) { $0["id"]?.looseInt == number } }

    public mutating func clear(_ g: Group) { json[g.rawValue] = .array([]) }

    public mutating func clear() {
        Group.allCases.forEach { clear($0) }
        Trakt.allCases.forEach { json[$0.rawValue] = .bool(false) }
    }

    private mutating func flip(_ g: Group, _ on: Bool, _ new: JSON, _ same: (JSON) -> Bool) {
        let now = json.array(g.rawValue) ?? []
        json[g.rawValue] = .array(on ? now.filter { !same($0) } : now + [new])
    }
}
