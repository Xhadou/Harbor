import Foundation

/// Who made a title, and the facts under Information on its page (tmdb-details.ts, info-block.tsx).
public struct TitleFacts: Hashable, Sendable {
    /// People who did one job: "Director" with one of them, "Writers" with several.
    public struct Credit: Hashable, Sendable, Identifiable {
        public var label: String
        public var people: [Named]
        public var id: String { label }
    }

    /// A person or company; number 0 where only the name is known.
    public struct Named: Hashable, Sendable {
        public var number: Int
        public var name: String
        public var photo: String? = nil
    }

    /// One of Information's lines: words, or names that open their titles.
    public struct Line: Hashable, Sendable, Identifiable {
        public enum Value: Hashable, Sendable {
            case text(String)
            /// Shown with "{n} episodes" after it.
            case seasons(Int, episodes: Int)
            case votes(String, count: Int)
            case links([Link])
            /// The work it is based on.
            case source(Adaptation)
            /// What it was made with; the first of these lines names the page it is from.
            case made([String], page: String?)
            case talks([PodcastTalk])
        }
        public struct Link: Hashable, Sendable { public var name: String; public var opens: TitleFilter }
        public var label: String
        public var value: Value
        public var id: String { label }
    }

    /// What TMDB's visitors gave it.
    public var vote: Double? { lines.lazy.compactMap { if case .votes(let v, _) = $0.value { Double(v) } else { nil } }.first }

    /// A streaming service that has the title in the profile's country.
    public struct Service: Hashable, Sendable, Identifiable {
        public var id: Int
        public var name: String
        public var logo: String?
        /// TMDB's page that leads to the service.
        public var link: String?
        /// A file in "Lists/services", for one that Kitsu names.
        public var mark: String?
    }

    /// "movie" or "tv": what the links list.
    public var kind: String
    public var credits: [Credit]
    public var lines: [Line]
    public var services: [Service]
    /// Who directed, created and wrote it, without the rest of the crew.
    public static func makers(_ all: [Credit]) -> [Credit] {
        all.filter { ["Director", "Directors", "Creator", "Creators", "Writer", "Writers"].contains($0.label) }
    }

    /// Animation from Japan.
    public var isAnime: Bool

    private static let writing: Set<String> = ["Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story", "Original Series Creator"]

    /// From TMDB's answer for the title, with its credits and watch/providers.
    init(_ raw: JSON.Object, kind: String, region: String) {
        self.kind = kind
        credits = Self.credits(raw)
        lines = Self.lines(raw, kind)
        services = Self.services(raw["watch/providers"]?.object, region)
        isAnime = raw.content("original_language") == "ja" && (raw.array("genres") ?? []).contains { $0["id"]?.looseInt == 16 }
    }

    private static func credits(_ raw: JSON.Object) -> [Credit] {
        // A series' crew over all its seasons, where there is one; each with several jobs.
        let whole = raw["aggregate_credits"]?["crew"]?.array ?? []
        let crew = (whole.isEmpty ? raw["credits"]?["crew"]?.array ?? [] : whole).compactMap(\.object)
        func who(_ o: JSON.Object) -> Named? { o.content("name").map { Named(number: o["id"].looseInt ?? 0, name: $0, photo: o.content("profile_path").map { tmdbImage($0, "w185") }) } }
        func did(_ job: (String) -> Bool) -> [Named] {
            var seen = Set<String>()
            return crew.filter { c in
                let jobs = c.array("jobs")?.compactMap { $0["job"].content } ?? []
                return (jobs.isEmpty ? [c.content("job")].compactMap(\.self) : jobs).contains(where: job)
            }.compactMap(who).filter { seen.insert($0.name).inserted }
        }
        let directors = did { $0 == "Director" }, writers = did(writing.contains), editors = did { $0 == "Editor" }
        let creators = (raw.array("created_by") ?? []).compactMap(\.object).compactMap(who)
        // Producers and the rest stand beside those who made it, never alone.
        guard !directors.isEmpty || !creators.isEmpty || !writers.isEmpty else { return [] }
        return [
            Credit(label: directors.count == 1 ? trKey("Director") : trKey("Directors"), people: directors),
            Credit(label: creators.count == 1 ? trKey("Creator") : trKey("Creators"), people: creators),
            Credit(label: writers.count == 1 ? trKey("Writer") : trKey("Writers"), people: Array(writers.prefix(6))),
            Credit(label: trKey("Producers"), people: Array(did { $0 == "Producer" || $0 == "Executive Producer" }.prefix(6))),
            Credit(label: trKey("Cinematography"), people: did { $0 == "Director of Photography" || $0 == "Cinematography" }),
            Credit(label: trKey("Music"), people: did { $0 == "Original Music Composer" || $0 == "Music" }),
            Credit(label: editors.count == 1 ? trKey("Editor") : trKey("Editors"), people: editors),
        ].filter { !$0.people.isEmpty }
    }

    private static func lines(_ raw: JSON.Object, _ kind: String) -> [Line] {
        var out: [Line] = []
        func say(_ label: String, _ text: String?) { if let text { out.append(Line(label: label, value: .text(text))) } }
        func list(_ label: String, _ links: [Line.Link]) { if !links.isEmpty { out.append(Line(label: label, value: .links(links))) } }
        func companies(_ key: String, _ most: Int, _ filter: (Int, String) -> TitleFilter) -> [Line.Link] {
            (raw.array(key) ?? []).compactMap(\.object).compactMap { o in o.content("name").flatMap { n in o.int("id").map { Line.Link(name: n, opens: filter($0, n)) } } }.prefix(most).map(\.self)
        }
        say(trKey("Status"), raw.content("status"))
        if kind == "tv" {
            let seasons = (raw.array("seasons") ?? []).count { ($0["season_number"].looseInt ?? 0) > 0 && ($0["episode_count"].looseInt ?? 0) > 0 }
            let number = raw["number_of_seasons"].looseInt ?? seasons
            if number > 0 { out.append(Line(label: trKey("Seasons"), value: .seasons(number, episodes: raw["number_of_episodes"].looseInt ?? 0))) }
            say(trKey("First aired"), raw.content("first_air_date"))
            say(trKey("Last aired"), raw.content("last_air_date"))
            list(trKey("Networks"), companies("networks", 4) { .network(id: $0, name: $1) })
        }
        list(trKey("Studio"), companies("production_companies", 3) { .studio(id: $0, name: $1) })
        list(trKey("Country"), (raw.array("production_countries") ?? []).compactMap { c in
            c["iso_3166_1"].content.flatMap { iso in c["name"].content.map { .init(name: $0, opens: .country(iso: iso, name: $0)) } }
        })
        // The one it was made in. The list of those spoken comes in TMDB's order, and stands in only where that isn't said.
        let spoken = raw.array("spoken_languages") ?? [], made = raw.content("original_language")
        let tongue = made.map { code in spoken.first { $0["iso_639_1"].content == code } ?? ["iso_639_1": .string(code)] } ?? spoken.first
        list(trKey("Original language"), [tongue].compactMap { l in
            l?["iso_639_1"].content.flatMap { iso in
                (l?["english_name"].content ?? l?["name"].content ?? Locale(identifier: "en").localizedString(forLanguageCode: iso)).map { .init(name: $0, opens: .language(iso: iso, name: $0)) }
            }
        })
        let first = raw.content("original_title") ?? raw.content("original_name")
        if first != raw.content("title") ?? raw.content("name") { say(trKey("Original title"), first) }
        list(trKey("Genres"), companies("genres", 20) { .genre(id: $0, name: $1) })
        say(trKey("Budget"), dollars(raw["budget"].looseInt))
        say(trKey("Revenue"), dollars(raw["revenue"].looseInt))
        if let v = raw["vote_average"].looseDouble, v > 0 {
            out.append(Line(label: trKey("Rating"), value: .votes(Num.oneDecimal(v), count: raw["vote_count"].looseInt ?? 0)))
        }
        return out
    }

    /// "$1.8B", "$250M", "$750K" (format-money.ts).
    static func dollars(_ n: Int?) -> String? {
        guard let n, n > 0 else { return nil }
        let d = Double(n)
        if n >= 1_000_000_000 { return "$" + String(format: "%.1f", d / 1e9) + "B" }
        if n >= 1_000_000 { return "$\(Int((d / 1e6).rounded()))M" }
        return "$\(Int((d / 1e3).rounded()))K"
    }

    /// What streams it there, else in the US: by subscription, free or with ads (tmdb-watch.ts).
    private static func services(_ raw: JSON.Object?, _ region: String) -> [Service] {
        guard let all = raw?.object("results"), let r = all.object((region.isEmpty ? "US" : region).uppercased()) ?? all.object("US") else { return [] }
        var seen = Set<Int>()
        return Array(["flatrate", "free", "ads"].flatMap { r.array($0) ?? [] }.compactMap(\.object)
            .stableSorted { ($0["display_priority"].looseInt ?? 99) < ($1["display_priority"].looseInt ?? 99) }
            .compactMap { p in
                guard let id = p["provider_id"].looseInt, let name = p.content("provider_name"), let logo = p.content("logo_path"), seen.insert(id).inserted else { return nil }
                return Service(id: id, name: name, logo: tmdbImage(logo, "w92"), link: r.content("link"))
            }.prefix(8))
    }
}
