import Foundation

/// What a profile has already watched, or waved away, by id and by name: such titles come last in
/// a row, or not at all in the big picture.
public struct SeenTitles: Hashable, Sendable {
    public var ids: Set<String>
    /// Titles marked "not for me": never shown.
    public var refused: Set<String>
    var names: Set<String>

    public init(ids: Set<String> = [], names: [String] = [], refused: Set<String> = []) {
        self.ids = ids; self.refused = refused; self.names = Set(names.map(\.watchKey).filter { !$0.isEmpty })
    }

    public func has(_ m: Meta) -> Bool { ids.contains(m.id) || (m.imdbId.map(ids.contains) ?? false) || names.contains(m.name.watchKey) }
}

/// What a profile likes, as the Mac learns it (discover/types.ts `Affinity`): a weight per genre,
/// decade ("1990s"), language ("fr"), person and theme. Empty, rows are chosen by the day alone.
public struct Taste: Hashable, Sendable {
    public var genres: [String: Double]
    public var decades: [String: Double]
    public var languages: [String: Double]
    /// By TMDB's numbers.
    public var cast: [Int: Double] = [:]
    public var directors: [Int: Double] = [:]
    public var creators: [Int: Double] = [:]
    public var keywords: [Int: Double] = [:]
    /// The names of the best liked of them.
    public var names: [Int: String] = [:]
    /// How many things it was learnt from.
    public var events = 0

    public init(genres: [String: Double] = [:], decades: [String: Double] = [:], languages: [String: Double] = [:]) {
        self.genres = genres; self.decades = decades; self.languages = languages
    }

    public var isEmpty: Bool { events == 0 && genres.isEmpty && decades.isEmpty && languages.isEmpty }

    /// daily-rows-select.ts `normalizedAffinity`: 0...1 against the strongest.
    static func share(_ map: [String: Double], _ key: String) -> Double {
        let most = map.values.map(abs).max() ?? 0
        return most == 0 ? 0 : max(0, (map[key] ?? 0) / most)
    }
}

/// A profile looking for something to watch: its TMDB key, its settings and who it is. The pages
/// are made from this, so the kids' rules hold on every one of them.
///
///     let browsing = Browsing(profile: profile, settings: await vault.settings(profile.syncId), tmdbKey: key)
///     let page = browsing.movies()
///     for await shown in await page.updates() { … }   // and `await page.load()` in a task beside it
public struct Browsing: Sendable {
    public private(set) var tmdb: TmdbBrowse
    public let cinemeta: CinemetaBrowse
    let animeCatalogs: AnimeCatalogs
    let aniList: AniListBrowse
    public private(set) var gate: KidsGate
    public private(set) var options: BrowseOptions
    public let clock: BrowseClock
    public let viewer: Viewer
    let http: HTTPClient
    let sleep: @Sendable (Int) async throws -> Void

    public init(
        profile: Profile?, settings: JSON.Object?, tmdbKey: String?, http: HTTPClient = URLSessionHTTP(), clock: BrowseClock = BrowseClock(),
        sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) }
    ) {
        options = BrowseOptions(settings: settings)
        tmdb = TmdbBrowse(http: http, key: tmdbKey, options: options, clock: clock, sleep: sleep)
        cinemeta = CinemetaBrowse(http: http)
        animeCatalogs = AnimeCatalogs(http: http, hideAdult: options.hideAdult, naming: options.animeNaming, clock: clock, sleep: sleep)
        aniList = AniListBrowse(http: http, naming: options.animeNaming, clock: clock)
        viewer = Viewer(profile)
        gate = KidsGate(tmdb: tmdb, viewer: viewer)
        self.http = http; self.clock = clock; self.sleep = sleep
    }

    /// The same profile as if its settings hid anime: a PIN can hold that.
    public var withoutAnime: Browsing {
        if options.hideAnime { return self }
        var b = self
        b.tmdb = tmdb.withoutAnime
        b.options = b.tmdb.options
        b.gate = KidsGate(tmdb: b.tmdb, viewer: viewer)
        return b
    }

    /// Titles from outside TMDB's lists that anime is to be kept out of.
    func shown(_ metas: [Meta]) -> [Meta] { options.hideAnime ? metas.filter { !$0.looksAnime } : metas }

    /// The profile's own rows (a pinned catalogue, a collection), held to the same rules.
    func held(_ rows: [RowSpec]) -> [RowSpec] {
        rows.map { r in
            RowSpec(r.key, r.title, kicker: r.kicker, addon: r.addon, ranked: r.ranked, own: true, pages: r.pages) { [gate, self] page in
                await gate.allowed(shown(try await r.fetch(page)))
            }
        }
    }

    /// One of TMDB's lists as a row.
    func row(_ key: String, _ title: String, kicker: String? = nil, _ ask: @escaping @Sendable (Int) async throws -> [BrowseTitle]) -> RowSpec {
        RowSpec(key, title, kicker: kicker) { try await ask($0).cards }
    }

    func row(_ key: String, _ title: String, kicker: String? = nil, _ kind: String, _ params: [String: String]) -> RowSpec {
        row(key, title, kicker: kicker) { [tmdb] in try await tmdb.discover(kind, params, page: $0) }
    }

    func cinemetaRow(_ key: String, _ title: String, _ type: String, genre: String? = nil) -> RowSpec {
        RowSpec(key, title, pages: false) { [self] _ in shown(try await cinemeta.top(type, genre: genre)).filter { $0.poster != nil } }
    }
}

extension Array where Element == BrowseTitle {
    /// As cards; a title without a poster has none to show.
    var cards: [Meta] { filter { $0.meta.poster != nil && !$0.adult }.map(\.meta) }
}

extension Meta {
    /// anime-detect.ts `metaLooksAnime`, as far as the title itself says.
    var looksAnime: Bool {
        ["kitsu:", "mal:", "anilist:", "anidb:"].contains(where: id.startsWith) || genres.contains { $0.lowercased() == "anime" }
    }

    /// The year it came out, from "2019", "2019-" or "2019–2023".
    var year: Int? { releaseInfo?.trimmed.take(4).toInt }
}
