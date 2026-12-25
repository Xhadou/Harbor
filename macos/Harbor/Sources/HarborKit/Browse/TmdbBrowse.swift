import Foundation

/// What a profile's settings say about browsing (settings/defaults.ts).
public struct BrowseOptions: Hashable, Sendable {
    public var region = "US"
    /// TMDB's language tag ("fr-FR"); empty for TMDB's own default.
    public var language = ""
    /// Off, titles keep their original names.
    public var translateTitles = true
    /// `hideContent.anime`: no Japanese animation outside the Anime page.
    public var hideAnime = false
    /// `hideContent.adult`: on unless switched off.
    public var hideAdult = true
    /// `animeExcludeOrigins`: countries kept out of the Anime page's big picture ("CN").
    public var hiddenOrigins: Set<String> = []
    /// `animeHideWatchedPicks`: what was watched stays out of it too.
    public var hideWatchedAnime = true
    /// The streaming services ticked in Settings, by the Mac's names ("netflix").
    public var services: [String] = []
    /// `feedLocaleBias`: titles in the profile's languages come first on Discover.
    public var localeBias = true
    /// Those languages: "en", "fr".
    public var languages: Set<String> = ["en"]
    /// `translateDescriptions`: off, stories stay in English.
    public var translateOverviews = true
    /// `animeTitleLanguage`
    public var animeNaming = AnimeNaming.english
    /// `tmdbImageLangs`
    public var art = ArtLanguages()
    /// `homeLanguages`: the only ones Home shows, by their two letters; none for all.
    public var homeLanguages: Set<String> = []

    /// The language asked for is another than TMDB's own.
    var translates: Bool { let l = language.lowercased().substringBefore("-"); return !l.isEmpty && l != "en" }

    public init() {}

    public init(settings s: JSON.Object?) {
        guard let s else { return }
        region = s.content("region")?.uppercased() ?? "US"
        language = s.content("tmdbLanguage")?.trimmed ?? ""
        translateTitles = s.bool("translateTitles") ?? true
        hideAnime = s.object("hideContent")?.bool("anime") ?? false
        hideAdult = s.object("hideContent")?.bool("adult") ?? true
        hiddenOrigins = Set(s.strings("animeExcludeOrigins") ?? [])
        hideWatchedAnime = s.bool("animeHideWatchedPicks") ?? true
        services = StreamingService.ticked(s.object("streaming")).map(\.key)
        localeBias = s.bool("feedLocaleBias") ?? true
        translateOverviews = s.bool("translateDescriptions") ?? true
        animeNaming = s.string("animeTitleLanguage").flatMap(AnimeNaming.init) ?? .english
        art = ArtLanguages(names: s.strings("tmdbImageLangs") ?? [], titles: language)
        homeLanguages = Set(s.strings("homeLanguages") ?? [])
        languages = Set((s.strings("preferredLanguages") ?? []).compactMap(Self.code) + [Self.code(language.substringBefore("-"))].compactMap { $0 })
        if languages.isEmpty { languages = Set([Self.regionLanguage[region]].compactMap { $0 }) }
    }

    /// feed/locale.ts `toCode`: a language by its name or its two letters.
    static func code(_ name: String) -> String? {
        let v = name.trimmed.lowercased()
        if v.count == 2, v.allSatisfy({ $0.isASCII && $0.isLetter }) { return v }
        return names[v]
    }

    private static let names = [
        "english": "en", "spanish": "es", "french": "fr", "german": "de", "italian": "it", "portuguese": "pt", "japanese": "ja", "korean": "ko",
        "chinese": "zh", "mandarin": "zh", "cantonese": "zh", "hindi": "hi", "tamil": "ta", "telugu": "te", "arabic": "ar", "russian": "ru",
        "swedish": "sv", "danish": "da", "norwegian": "no", "dutch": "nl", "polish": "pl", "turkish": "tr", "thai": "th", "indonesian": "id",
        "vietnamese": "vi", "hebrew": "he", "greek": "el", "finnish": "fi", "czech": "cs", "hungarian": "hu", "romanian": "ro", "ukrainian": "uk",
        "filipino": "tl", "tagalog": "tl", "malay": "ms",
    ]
    private static let regionLanguage = [
        "US": "en", "GB": "en", "CA": "en", "AU": "en", "NZ": "en", "IE": "en", "ES": "es", "MX": "es", "AR": "es", "CO": "es", "CL": "es", "PE": "es",
        "FR": "fr", "BE": "fr", "DE": "de", "AT": "de", "IT": "it", "BR": "pt", "PT": "pt", "JP": "ja", "KR": "ko", "CN": "zh", "TW": "zh", "HK": "zh",
        "IN": "hi", "RU": "ru", "SE": "sv", "DK": "da", "NO": "no", "NL": "nl", "PL": "pl", "TR": "tr",
    ]
}

/// Why a page has nothing to show.
public enum BrowseFailure: Error, Hashable, Sendable {
    /// The page needs a TMDB key and the profile has none.
    case noKey
    /// Nothing answered.
    case unreachable
    /// It answered, and not with a list: the status (401 is a refused key).
    case refused(Int)

    static func of(_ e: Error) -> BrowseFailure {
        if let f = e as? BrowseFailure { return f }
        if let s = e as? HTTPStatus { return .refused(s.status) }
        return .unreachable
    }
}

/// A title from one of TMDB's lists: the card, and what a page sorts or filters it by.
public struct BrowseTitle: Hashable, Sendable {
    public var meta: Meta
    /// "movie" or "tv"
    public var kind: String
    public var number: Int
    public var releaseDate: String?
    public var popularity: Double
    public var votes: Int
    public var score: Double
    public var genreIds: [Int]
    public var language: String?
    public var countries: [String]
    public var adult: Bool

    /// tmdb-meta-mappers.ts `isAnimeItem`: Japanese animation.
    public var isAnime: Bool { genreIds.contains(16) && (language == "ja" || countries.contains("JP")) }

    /// `english` stands in for a name TMDB had no translation of, `story` for an overview that stays in English.
    init?(_ e: JSON, kind: String, options: BrowseOptions, english: String? = nil, story: String? = nil) {
        guard let o = e.object, var m = Tmdb.titleMeta(e, kind), let n = o.int("id") else { return nil }
        self.kind = kind
        number = n
        releaseDate = o.content(kind == "movie" ? "release_date" : "first_air_date")
        popularity = o.double("popularity") ?? 0
        votes = o.int("vote_count") ?? 0
        score = o.double("vote_average") ?? 0
        genreIds = (o.array("genre_ids") ?? []).compactMap(\.looseInt)
        language = o.content("original_language")
        countries = o.strings("origin_country") ?? []
        adult = o.bool("adult") ?? false
        let original = o.content(kind == "movie" ? "original_title" : "original_name")
        let anime = genreIds.contains(16) && (language == "ja" || countries.contains("JP"))
        if options.translateTitles {
            if let english, Self.untranslated(o, kind, options) { m.name = english }
        } else if !anime, let original { m.name = original } else if anime, options.translates, let english { m.name = english }
        if options.translates, let story, !options.translateOverviews || m.description == nil { m.description = story }
        m.released = releaseDate
        m.genres = Genres.names(genreIds, kind)
        meta = m
    }

    /// tmdb-title-fallback.ts `shouldUseEnglishTitle`: TMDB gives the original name where it has no
    /// translation, so only a name that still equals it shows that one is missing.
    static func untranslated(_ o: JSON.Object, _ kind: String, _ options: BrowseOptions) -> Bool {
        let target = options.language.lowercased().substringBefore("-")
        guard options.translateTitles, !target.isEmpty, target != "en",
              let name = o.content(kind == "movie" ? "title" : "name")?.trimmed,
              let original = o.content(kind == "movie" ? "original_title" : "original_name")?.trimmed, name.sameUnits(original),
              let from = o.content("original_language")?.lowercased() else { return false }
        return from != "en" && from != target
    }
}

/// Lets so many requests through at once, the rest in the order they came. One that is cancelled
/// gives up its place.
actor RequestGate {
    private var free: Int
    private var waiting: [(id: Int, turn: CheckedContinuation<Bool, Never>)] = []
    private var nextId = 0
    init(_ limit: Int) { free = limit }

    private func enter() async throws {
        if free > 0 { free -= 1; return }
        let id = nextId
        nextId += 1
        let mine = await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled { c.resume(returning: false) } else { waiting.append((id, c)) }
            }
        } onCancel: { Task { await self.abandon(id) } }
        if !mine { throw CancellationError() }
    }

    private func abandon(_ id: Int) {
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: i).turn.resume(returning: false)
    }

    private func leave() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().turn.resume(returning: true) }
    }

    func run<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        try await enter()
        defer { leave() }
        try Task.checkCancellation()
        return try await work()
    }
}

/// The work's answer, or nil when it fails or takes longer than this.
func within<T: Sendable>(_ ms: Int, _ work: @escaping @Sendable () async throws -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { try? await work() }
        group.addTask { try? await Task.sleep(for: .milliseconds(ms)); return nil }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

/// TMDB's lists for the pages that browse (tmdb-client.ts, tmdb-catalogs.ts): six requests at a
/// time, a busy server asked again, a public list kept for five minutes. One is made for a
/// profile, with its key and settings. The key is in the address, so no error carries that out.
public actor TmdbBrowse {
    public nonisolated let options: BrowseOptions
    public nonisolated let clock: BrowseClock
    private nonisolated let key: String?
    private let http: HTTPClient
    private let gate = RequestGate(6)
    private let sleep: @Sendable (Int) async throws -> Void
    private var kept: [String: (until: Int, page: Packed)] = [:]
    private var order: [String] = []
    private var asking: [String: Task<JSON.Object, Error>] = [:]

    private static let keptFor = 5 * 60_000
    private static let mostKept = 128

    public init(
        http: HTTPClient = URLSessionHTTP(), key: String?, options: BrowseOptions = BrowseOptions(), clock: BrowseClock = BrowseClock(),
        sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) }
    ) {
        self.http = http; self.key = key?.nilIfBlank; self.options = options; self.clock = clock; self.sleep = sleep
    }

    public nonisolated var hasKey: Bool { key != nil }

    /// The same key and settings, with no anime in any list.
    nonisolated var withoutAnime: TmdbBrowse {
        var o = options
        o.hideAnime = true
        return TmdbBrowse(http: http, key: key, options: o, clock: clock, sleep: sleep)
    }

    /// An answer whole. The extra parameters are sent in the order of their names.
    func get(_ path: String, _ params: [String: String] = [:]) async throws -> JSON.Object {
        guard let key else { throw BrowseFailure.noKey }
        var all = params
        if all["language"] == nil, !options.language.isEmpty { all["language"] = options.language }
        let query = all.sorted { $0.key < $1.key }.map { "&\($0.key)=\($0.value.formURLEncoded)" }.joined()
        let url = "https://api.themoviedb.org/3/\(path)?api_key=\(key)\(query)"
        guard Self.isList(path) else { return try await ask(url) }
        if let hit = kept[url] {
            if hit.until > clock.now(), let page = hit.page.json?.object { return page }
            kept[url] = nil
            order.removeAll { $0 == url }
        }
        if let same = asking[url] { return try await same.value }
        let task = Task { try await self.ask(url) }
        asking[url] = task
        defer { asking[url] = nil }
        let page = try await task.value
        if kept[url] == nil { order.append(url) }
        kept[url] = (clock.now() + Self.keptFor, Packed(.object(page)))
        if order.count > Self.mostKept { kept[order.removeFirst()] = nil }
        return page
    }

    /// The lists kept so far go: whoever asks for a page anew wants TMDB's answer of now.
    public func forget() { kept = [:]; order = [] }

    private func ask(_ url: String) async throws -> JSON.Object {
        var last = BrowseFailure.unreachable
        for attempt in 0..<4 {
            let answer: HTTPResponse
            do {
                answer = try await gate.run { [http] in try await http.send(HTTPRequest("GET", url, headers: ["Accept": "application/json"])) }
            } catch is CancellationError { throw CancellationError() } catch { throw BrowseFailure.unreachable }
            if answer.status == 429 || (500..<600).contains(answer.status) {
                last = .refused(answer.status)
                if attempt < 3 { try await sleep(min(2000, 250 << attempt)) }
                continue
            }
            guard answer.ok, let o = answer.json?.object else { throw BrowseFailure.refused(answer.status) }
            return o
        }
        throw last
    }

    /// Only the public lists are kept, never a search (tmdb-catalog-cache.ts).
    private static func isList(_ path: String) -> Bool {
        let p = path.split(on: "/")
        switch p.count {
        case 2: return p[0] == "discover" || (["movie", "tv"].contains(p[0]) && ["popular", "top_rated", "now_playing", "upcoming", "on_the_air", "airing_today"].contains(p[1]))
        case 3: return p[0] == "trending"
        default: return false
        }
    }

    /// One page of a list, in the profile's language. Titles without a poster stay in: the page decides.
    func titles(_ path: String, kind: String, _ params: [String: String] = [:]) async throws -> [BrowseTitle] {
        var p = params
        if !options.translateTitles && !options.translateOverviews { p["language"] = "en-US" }
        return try await read(try await get(path, p)["results"]?.array ?? [], path: path, kind: { _ in kind }, params: p)
    }

    /// The results as titles, with the English name where TMDB had no translation.
    func read(_ results: [JSON], path: String, kind: (JSON) -> String?, params: [String: String], list: String = "results") async throws -> [BrowseTitle] {
        var english: [String: String] = [:], stories: [String: String] = [:]
        let translated = options.translates && params["language"] != "en-US"
        // Where one of the two stays in English, that one comes from the English list.
        if translated && !(options.translateTitles && options.translateOverviews) || results.contains(where: { e in kind(e).map { k in e.object.map { BrowseTitle.untranslated($0, k, options) } ?? false } ?? false }) {
            var p = params
            p["language"] = "en-US"
            for e in (try? await get(path, p))?[list]?.array ?? [] {
                if let o = e.object, let id = o.text("id"), let name = o.content("title") ?? o.content("name") { english[id] = name.trimmed; stories[id] = o.content("overview") }
            }
        }
        return results.compactMap { e in
            kind(e).flatMap { k in let id = e["id"]?.text; return BrowseTitle(e, kind: k, options: options, english: id.flatMap { english[$0] }, story: id.flatMap { stories[$0] }) }
        }.filter { !(options.hideAnime && $0.isAnime) }
    }

    public func discover(_ kind: String, _ params: [String: String], page: Int = 1) async throws -> [BrowseTitle] {
        try await titles("discover/\(kind)", kind: kind, params.merging(["page": String(page)]) { $1 })
    }

    public func trending(_ kind: String, page: Int = 1, today: Bool = false) async throws -> [BrowseTitle] {
        try await titles("trending/\(kind)/\(today ? "day" : "week")", kind: kind, ["page": String(page)])
    }

    /// `now_playing` is asked as the Mac asks it: in cinemas in this region, not only TMDB's own list.
    public func movies(_ list: String, region: String? = nil, page: Int = 1) async throws -> [BrowseTitle] {
        let region = region ?? options.region
        if list == "now_playing" {
            return try await discover("movie", [
                "region": region, "with_release_type": "3", "release_date.gte": clock.utcDate(-75), "release_date.lte": clock.utcDate(7),
                "with_runtime.gte": "60", "sort_by": "popularity.desc",
            ], page: page)
        }
        return try await titles("movie/\(list)", kind: "movie", ["region": region, "page": String(page)])
    }

    public func shows(_ list: String, page: Int = 1) async throws -> [BrowseTitle] {
        try await titles("tv/\(list)", kind: "tv", ["page": String(page)])
    }
}

/// Cinemeta's own top lists, for a profile without a TMDB key.
public struct CinemetaBrowse: Sendable {
    let http: HTTPClient
    public init(http: HTTPClient = URLSessionHTTP()) { self.http = http }

    /// `type` is "movie" or "series".
    public func top(_ type: String, genre: String? = nil, skip: Int = 0) async throws -> [Meta] {
        try await AddonClient(http: http).catalog(Stremio.cinemeta, type: type, id: Stremio.catalogPath("top", genre: genre, skip: skip))
    }

    public func search(_ type: String, _ query: String) async throws -> [Meta] {
        try await AddonClient(http: http).catalog(Stremio.cinemeta, type: type, id: "top/search=" + query.queryEncoded)
    }
}

extension String {
    /// As in an address's path: a space is `%20`.
    var queryEncoded: String { formURLEncoded.replacingOccurrences(of: "+", with: "%20") }

    /// playback-history.ts `watchTitleKey`: a name without its year, case or punctuation.
    var watchKey: String {
        lowercased().replacingOccurrences(of: #"\(\d{4}\)"#, with: "", options: .regularExpression)
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}

/// A picture of TMDB's in one of its widths: "w342".
func tmdbImage(_ path: String, _ width: String) -> String { "https://image.tmdb.org/t/p/\(width)\(path)" }
