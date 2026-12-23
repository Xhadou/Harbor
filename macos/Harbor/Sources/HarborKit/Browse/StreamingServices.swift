import Foundation

// The streaming services Home leads to and the page of each (providers/streaming.ts,
// service-catalog.ts, use-service-catalog.ts).

public struct StreamingService: Hashable, Sendable, Identifiable {
    /// The Mac's name for it in `streaming` ("netflix").
    public let key: String
    public let name: String
    /// TMDB's numbers for it.
    public let numbers: [Int]
    /// Its mark among the app's pictures.
    public let logo: String
    public let tint: String
    /// How tall its mark is drawn beside the others, whose is 1.
    public let logoScale: Double
    /// Ticked until the profile says otherwise.
    let usual: Bool

    public var id: String { key }
    var ids: String { numbers.map(String.init).joined(separator: "|") }

    private init(_ key: String, _ name: String, _ numbers: [Int], _ tint: String, usual: Bool = false, scale: Double = 1, logo: String? = nil) {
        self.key = key; self.name = name; self.numbers = numbers; self.tint = tint; self.usual = usual; logoScale = scale
        self.logo = logo ?? "\(key).svg"
    }

    public static let all: [StreamingService] = [
        .init("netflix", "Netflix", [8], "#E50914", usual: true), .init("disney", "Disney+", [337], "#0E47A1", usual: true, scale: 46.0 / 32),
        .init("hulu", "Hulu", [15], "#1CE783", usual: true), .init("prime", "Prime Video", [9, 119], "#00A8E1", usual: true),
        .init("apple", "Apple TV+", [350], "#FFFFFF", usual: true), .init("max", "Max", [1899, 384], "#9B6CFF", usual: true),
        .init("paramount", "Paramount+", [531, 582, 1715, 1854], "#0064FF", usual: true), .init("peacock", "Peacock", [386, 387], "#FF7112", usual: true),
        .init("crunchyroll", "Crunchyroll", [283], "#F47521", usual: true), .init("amcplus", "AMC+", [526], "#0A9BD8", usual: true),
        .init("starz", "STARZ", [43], "#FFFFFF", usual: true), .init("shudder", "Shudder", [99], "#E4181C", usual: true),
        .init("tubi", "Tubi", [73], "#7C3AED"), .init("plutotv", "Pluto TV", [300], "#2B2D7C"), .init("roku", "The Roku Channel", [207], "#662D91"),
        .init("fubo", "Fubo", [257], "#FA4616"), .init("mgmplus", "MGM+", [34, 583, 636], "#C6A15B"), .init("philo", "Philo", [2383], "#E5177E"),
        .init("britbox", "BritBox", [151], "#163BD6"), .init("acorntv", "Acorn TV", [87], "#6E9F4B"), .init("mubi", "MUBI", [11], "#2563C9"),
        .init("curiositystream", "CuriosityStream", [190], "#0089CF"), .init("kanopy", "Kanopy", [191], "#E4552A", logo: "kanopy.png"),
        .init("hoopla", "Hoopla", [212], "#0077C8"), .init("pbs", "PBS", [209], "#2638C4"), .init("cw", "The CW", [83], "#2BA84A"),
        .init("hidive", "HIDIVE", [430], "#00AEEF", logo: "hidive.png"),
    ]

    /// The ones ticked in Settings, in the app's order: `streaming` over what is ticked from the start.
    public static func ticked(_ stored: JSON.Object?) -> [StreamingService] { all.filter { $0.isOn(stored) } }

    public func isOn(_ stored: JSON.Object?) -> Bool { stored?[key]?.looseBool ?? usual }

    /// `streaming` as it is written with this one turned over: each service is in it.
    public func turned(_ stored: JSON.Object?) -> JSON {
        var o = stored ?? JSON.Object()
        for s in Self.all { o[s.key] = .bool(s.isOn(stored) != (s == self)) }
        return .object(o)
    }

    /// The service TMDB has under this number, as where a title streams is given.
    public static func numbered(_ n: Int) -> StreamingService? { all.first { $0.numbers.contains(n) } }
}

/// A kind of title a service's page can be kept to.
public struct ServiceCategory: Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String
    /// TMDB's genre there, 0 for all of them; nil where the page doesn't ask for that kind.
    let films: Int?
    let shows: Int?

    public static let all: [ServiceCategory] = [
        .init(id: "all", label: "All", films: 0, shows: 0), .init(id: "movies", label: "Movies", films: 0, shows: nil), .init(id: "tv", label: "TV Shows", films: nil, shows: 0),
        .init(id: "docs", label: "Documentaries", films: 99, shows: 99), .init(id: "anim", label: "Animation", films: 16, shows: 16),
        .init(id: "kids", label: "Kids & Family", films: 10751, shows: 10751), .init(id: "reality", label: "Reality", films: nil, shows: 10764),
        .init(id: "action", label: "Action", films: 28, shows: 10759), .init(id: "comedy", label: "Comedy", films: 35, shows: 35), .init(id: "drama", label: "Drama", films: 18, shows: 18),
        .init(id: "horror", label: "Horror", films: 27, shows: 9648), .init(id: "scifi", label: "Sci-Fi & Fantasy", films: 878, shows: 10765),
        .init(id: "thriller", label: "Thriller", films: 53, shows: nil), .init(id: "romance", label: "Romance", films: 10749, shows: nil),
    ]
}

/// What is most watched on a service in the profile's country, as it is asked for: films and shows
/// apart, up to 200 of each.
public actor ServiceTitles {
    public struct Shown: Hashable, Sendable {
        public var films: [Meta] = [], shows: [Meta] = []
        /// Both, in the order they came, so that what is on screen stays where it is.
        public var together: [Meta] = []
        public var filmsDone = false, showsDone = false
        public var failure: BrowseFailure?
        public var done: Bool { filmsDone && showsDone }
    }

    private static let most = 200
    private let tmdb: TmdbBrowse
    private let service: StreamingService
    private let category: ServiceCategory
    private var shown = Shown()
    private var filmPage = 0, showPage = 0
    private var seen: Set<String> = []

    init(_ tmdb: TmdbBrowse, _ service: StreamingService, _ category: ServiceCategory) {
        self.tmdb = tmdb; self.service = service; self.category = category
        shown.filmsDone = category.films == nil
        shown.showsDone = category.shows == nil
    }

    /// The next page of both, or of the one asked for. A page that fails is asked again the next time.
    public func more(films: Bool = true, shows: Bool = true) async -> Shown {
        let askFilms = films && !shown.filmsDone, askShows = shows && !shown.showsDone
        guard askFilms || askShows else { return shown }
        async let f = askFilms ? page("movie", category.films ?? 0, filmPage + 1) : nil
        async let s = askShows ? page("tv", category.shows ?? 0, showPage + 1) : nil
        let (gotFilms, gotShows) = await (f, s)
        shown.failure = nil
        if let r = gotFilms { take(r, \.films, \.filmsDone, &filmPage) }
        if let r = gotShows { take(r, \.shows, \.showsDone, &showPage) }
        return shown
    }

    private func take(_ r: Result<[BrowseTitle], Error>, _ list: WritableKeyPath<Shown, [Meta]>, _ done: WritableKeyPath<Shown, Bool>, _ page: inout Int) {
        switch r {
        case .failure(let e): shown.failure = .of(e)
        case .success(let titles):
            page += 1
            let new = titles.cards.filter { seen.insert($0.id).inserted }.prefix(Self.most - shown[keyPath: list].count)
            shown[keyPath: list] += new
            shown.together += new
            if titles.isEmpty || shown[keyPath: list].count >= Self.most { shown[keyPath: done] = true }
        }
    }

    private func page(_ kind: String, _ genre: Int, _ n: Int) async -> Result<[BrowseTitle], Error>? {
        var p = ["with_watch_providers": service.ids, "watch_region": tmdb.options.region.isEmpty ? "US" : tmdb.options.region,
                 "with_watch_monetization_types": "flatrate|free|ads", "sort_by": "popularity.desc", "include_adult": "false"]
        if genre > 0 { p["with_genres"] = String(genre) }
        do { return .success(try await tmdb.discover(kind, p, page: n)) } catch { return .failure(error) }
    }
}

extension Browsing {
    /// The services the profile has ticked. Their pages are TMDB's, so none without a key.
    public var services: [StreamingService] { tmdb.hasKey && !viewer.isKid ? StreamingService.all.filter { options.services.contains($0.key) } : [] }

    public func titles(on s: StreamingService, _ c: ServiceCategory) -> ServiceTitles { ServiceTitles(tmdb, s, c) }
}
