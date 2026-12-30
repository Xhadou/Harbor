import Foundation

/// A film or an episode on the day it comes out (calendar-core.ts `CalendarItem`).
public struct Release: Hashable, Sendable, Identifiable {
    /// The title, as its page is opened with.
    public var title: Meta
    public var episode: SeasonEpisode?
    public var episodeTitle: String?
    /// The day here: "2026-12-22".
    public var date: String
    /// The very moment, where that is known.
    public var at: Int?
    public var isAnime: Bool
    /// The show itself is new.
    public var premiere = false
    /// Its number counts on through the seasons, so only "E5" is said.
    var plainNumber = false
    /// What the episode itself is given, out of ten.
    var vote: Double?

    public var id: String { title.id + (episode.map { ":\($0.season):\($0.episode)" } ?? (premiere ? ":premiere" : "")) }
    public var isMovie: Bool { title.type == "movie" }
    /// Out of ten, where anyone has given one.
    public var score: Double? { (vote ?? title.imdbRating.flatMap(Double.init)).flatMap { $0 > 0 ? $0 : nil } }

    /// "S02E03", "E05".
    public var number: String? { episode.map { plainNumber ? "E\(pad($0.episode, 2))" : "S\(pad($0.season, 2))E\(pad($0.episode, 2))" } }

    /// "Show S02E03: Its name", as the Mac has it on a day.
    public var label: String { ([title.name, number].compactMap { $0 }.joined(separator: " ")) + (episodeTitle.map { ": \($0)" } ?? "") + (premiere ? " (premiere)" : "") }
}

/// Where the calendar's releases come from (`calendarSource`, source-switcher.tsx).
public enum CalendarSource: String, CaseIterable, Sendable {
    case library, all, trakt, anticipated, simkl, premieres = "simkl-anticipated", anime, custom

    public var label: String {
        switch self {
        case .library: "My library"; case .all: "All upcoming"; case .trakt: "My Trakt"; case .anticipated: "Trakt anticipated"
        case .simkl: "My Simkl"; case .premieres: "Simkl premieres"; case .anime: "Anime"; case .custom: "Custom"
        }
    }

    public init(settings: JSON.Object?) { self = settings?.content("calendarSource").flatMap(CalendarSource.init) ?? .library }
}

/// What of a month is shown.
public struct ReleaseFilter: Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case all, movie, tv, anime }
    public var kind = Kind.all
    /// Only titles saved, told by their names: a list from TMDB has its own ids.
    var names: Set<String>?

    public init(_ kind: Kind = .all, onlySaved: [LibraryEntry]? = nil) {
        self.kind = kind
        names = onlySaved.map { Set($0.map { Self.key($0.item.name, movie: $0.isMovie) }) }
    }

    private static func key(_ name: String, movie: Bool) -> String {
        name.lowercased().filter { !"’‘“”'\"`".contains($0) }.replacing(#/[^a-z0-9]+/#, with: " ").trimmed + (movie ? "::movie" : "::tv")
    }

    public func callAsFunction(_ list: [Release]) -> [Release] {
        list.filter { r in
            let fits = switch kind { case .all: true; case .movie: r.isMovie && !r.isAnime; case .tv: !r.isMovie && !r.isAnime; case .anime: r.isAnime }
            return fits && (names?.contains(Self.key(r.title.name, movie: r.isMovie)) ?? true)
        }
    }
}

/// A month as the page draws it: six weeks from a Sunday or a Monday, each day with what comes out.
public struct ReleaseMonth: Hashable, Sendable {
    public struct Day: Hashable, Sendable, Identifiable {
        public let date: String
        public let day: Int
        public let inMonth: Bool
        public let isToday: Bool
        public var releases: [Release]
        public var id: String { date }
    }

    public let year: Int
    /// 1...12
    public let month: Int
    public let days: [Day]

    public init(year: Int, month: Int, releases: [Release], mondayFirst: Bool = false, clock: BrowseClock = BrowseClock()) {
        let first = ISODate.days(year: year, month: month, day: 1)
        // 1970 began on a Thursday.
        let lead = ((first + 4 - (mondayFirst ? 1 : 0)) % 7 + 7) % 7
        let by = Dictionary(grouping: releases, by: \.date)
        let today = clock.today
        let c = ISODate.civil(fromDays: first)
        self.year = c.year; self.month = c.month
        days = (0..<42).map { i in
            let d = ISODate.civil(fromDays: first - lead + i)
            let date = "\(pad(d.year, 4))-\(pad(d.month, 2))-\(pad(d.day, 2))"
            return Day(date: date, day: d.day, inMonth: d.month == c.month, isToday: date == today, releases: by[date] ?? [])
        }
    }

    /// The days that have something, for a list; from today on with `upcoming`.
    public func busy(upcoming: Bool = false) -> [Day] {
        let today = days.first(where: \.isToday)?.date
        return days.filter { d in d.inMonth && !d.releases.isEmpty && !(upcoming && today.map(d.date.isBefore) == true) }
    }
}

extension BrowseClock {
    /// The day a release falls on here, and its moment where the time of day is known
    /// (calendar-time.ts). A bare date is the same day everywhere. `days`: whoever wrote it puts a day
    /// down as midnight in Greenwich, which is that day everywhere too.
    func release(_ text: String?, days: Bool = false) -> (date: String, at: Int?)? {
        guard let text = text?.nilIfBlank else { return nil }
        if text.contains("T"), !(days && text.contains("T00:00:00")), let ms = ISODate.instantMs(text) { return (wall(ms).date, ms) }
        let date = text.take(10)
        return ISODate.dateMs(date) == nil ? nil : (date, nil)
    }
}

/// The custom calendar's choices (`customCalendar`).
public struct CustomCalendar: Hashable, Sendable {
    public var people: [Int] = []
    public var movieGenres: [Int] = []
    public var showGenres: [Int] = []
    /// Any one of the genres will do; the calendar page means all of them at once.
    var anyGenre = false
    /// TMDB's numbers of streaming services.
    public var services: [Int] = []
    public var countries: [String] = []
    public var movies = true, shows = true, anime = true
    public var traktWatchlist = false, traktAnticipated = false

    public init(settings: JSON.Object?) {
        guard let c = settings?.object("customCalendar") else { return }
        func ids(_ k: String, _ keep: (JSON.Object) -> Bool = { _ in true }) -> [Int] {
            (c.array(k) ?? []).compactMap(\.object).filter(keep).compactMap { $0.int("id") }
        }
        people = ids("trackedPeople")
        movieGenres = ids("genres") { $0.content("mediaType") == "movie" }
        showGenres = ids("genres") { $0.content("mediaType") == "tv" }
        services = ids("watchProviders")
        countries = c.strings("originCountries") ?? []
        let kinds = c.object("mediaTypes")
        movies = kinds?.bool("movie") != false; shows = kinds?.bool("tv") != false; anime = kinds?.bool("anime") != false
        traktWatchlist = c.bool("includeTraktWatchlist") ?? false; traktAnticipated = c.bool("includeTraktAnticipated") ?? false
    }
}

/// The Calendar page: what comes out in a month, from the library or a wider list, on this
/// viewer's own days.
///
///     let calendar = ReleaseCalendar(browsing: browsing, settings: settings, trakt: session)
///     let list = try await calendar.month(2026, 12, from: source, library: library) { partial in … }
///     ReleaseMonth(year: 2026, month: 12, releases: ReleaseFilter(.tv)(list), mondayFirst: true)
public actor ReleaseCalendar {
    private let browsing: Browsing
    private let clock: BrowseClock
    private let custom: CustomCalendar
    private let trackers: TrackerCalendar
    private let anizip = RequestGate(4)
    private let shows = RequestGate(6)
    private var series: [String: (at: Int, found: Show?)] = [:]
    private var films: [String: (at: Int, found: Release?)] = [:]

    private static let keptFor = 30 * 60_000
    private static let most = 80

    /// `appVersion` is told to Simkl, which asks who is calling.
    /// `choices` stand in for the custom calendar the settings hold.
    public init(browsing: Browsing, settings: JSON.Object?, choices: CustomCalendar? = nil, trakt: TrackerSession? = nil, simkl: TrackerSession? = nil, appVersion: String = "1") {
        self.browsing = browsing; clock = browsing.clock; custom = choices ?? CustomCalendar(settings: settings)
        trackers = TrackerCalendar(browsing: browsing, trakt: trakt, simkl: simkl, version: appVersion)
    }

    /// A month's releases (`month` 1...12), by date. `library` is the profile's, for the library's
    /// calendar, and `progress` hears of what has been found so far while that is looked up.
    /// Throws where nothing could be asked: no TMDB key, no sign-in (`refused(401)`), no answer.
    public func month(
        _ year: Int, _ month: Int, from source: CalendarSource, library: ProfileLibrary = ProfileLibrary(), dubbed: Bool = false,
        progress: @escaping @Sendable ([Release]) -> Void = { _ in }
    ) async throws -> [Release] {
        let prefix = "\(pad(year, 4))-\(pad(month, 2))-"
        let gate = browsing.gate, hideAnime = browsing.options.hideAnime
        @Sendable func fit(_ list: [Release]) async -> [Release] {
            var seen = Set<String>()
            let here = list.filter { $0.date.startsWith(prefix) && !(hideAnime && $0.isAnime) }.filter { source == .library || source == .simkl || seen.insert($0.id).inserted }
            return await gate.filter(here) { ($0.title.id, $0.title.type) }.stableSorted { $0.date.isBefore($1.date) }
        }
        let list: [Release]
        switch source {
        case .library:
            let listed = await trackers.traktWatchlist()
            list = await saved(Saved.of(library) + listed, prefix) { progress(await fit($0)) }
        case .simkl: list = await saved(try await trackers.simklLists(), prefix) { progress(await fit($0)) }
        case .all: list = try await everything(prefix, year, month).filter { !$0.isAnime }
        case .custom: list = try await chosen(year, month)
        case .trakt: list = try await trackers.traktCalendar(year, month)
        case .anticipated: list = try await trackers.anticipated(prefix)
        case .premieres: list = try await trackers.premieres(year, month)
        case .anime: list = dubbed ? try await dubs() : try await airing(year, month)
        }
        try Task.checkCancellation()
        return await fit(list)
    }

    // MARK: The library (calendar-library.ts)

    /// A saved title whose dates are looked up.
    struct Saved: Hashable, Sendable {
        var id: String
        var movie: Bool
        var name: String
        var mtime: Int
        /// Only watched, never put in the library: looked up last.
        var temp: Bool

        /// The titles of a library, and those watched without saving them: an anime started from
        /// its own id is in no Stremio library.
        static func of(_ l: ProfileLibrary) -> [Saved] {
            (l.saved + l.history.filter { !$0.item.removed }).map { Saved(id: $0.id, movie: $0.isMovie, name: $0.item.name, mtime: $0.date ?? 0, temp: $0.item.temp) }
        }
    }

    struct Show: Hashable, Sendable {
        struct Episode: Hashable, Sendable {
            var number: SeasonEpisode
            var name: String?
            var date: String
            var at: Int?
            var still: String?
            var overview: String?
            var vote: Double?
        }
        var name: String
        var poster: String?
        var isAnime: Bool
        var episodes: [Episode]
        /// The ids of the same show elsewhere, as an anime's own database gives them.
        var also: Set<String> = []
    }

    private func saved(_ all: [Saved], _ prefix: String, _ progress: @escaping @Sendable ([Release]) async -> Void) async -> [Release] {
        var by: [String: Saved] = [:], order: [String] = []
        for s in all where !s.id.isEmpty {
            guard var had = by[s.id] else { by[s.id] = s; order.append(s.id); continue }
            had.temp = had.temp && s.temp
            had.mtime = max(had.mtime, s.mtime)
            if had.name.isEmpty { had.name = s.name }
            by[s.id] = had
        }
        let sorted = order.map { by[$0]! }.stableSorted { a, b in a.temp != b.temp ? !a.temp : a.mtime > b.mtime }
        let shows = Array(sorted.filter { !$0.movie }.prefix(Self.most)), films = Array(sorted.filter(\.movie).prefix(Self.most))
        var foundShows = [Show?](repeating: nil, count: shows.count), foundFilms = [Release?](repeating: nil, count: films.count)

        enum Found: Sendable { case show(Int, Show?), film(Int, Release?) }
        await withTaskGroup(of: Found.self) { group in
            for (i, s) in shows.enumerated() { group.addTask { .show(i, await self.show(s.id)) } }
            for (i, s) in films.enumerated() { group.addTask { .film(i, await self.film(s)) } }
            var landed = 0
            for await f in group {
                switch f { case .show(let i, let s): foundShows[i] = s; case .film(let i, let r): foundFilms[i] = r }
                landed += 1
                if landed % 6 == 0, landed < shows.count + films.count, !Task.isCancelled { await progress(Self.releases(Array(zip(shows, foundShows)), foundFilms, prefix)) }
            }
        }
        return Self.releases(Array(zip(shows, foundShows)), foundFilms, prefix)
    }

    /// The month's episodes and films, each once.
    static func releases(_ shows: [(Saved, Show?)], _ films: [Release?], _ prefix: String) -> [Release] {
        // The same anime is often there twice, by its own id and by its IMDb or TMDB one, under
        // other names and dates: its own says it better, where it has any dates at all.
        let covered = shows.reduce(into: Set<String>()) { all, s in if let a = s.1, !a.episodes.isEmpty { all.formUnion(a.also) } }
        var out: [Release] = []
        for (s, found) in shows {
            guard let found, found.also.isEmpty ? !covered.contains(s.id.startsWith("tt") ? s.id.substringBefore(":") : s.id) : true else { continue }
            let name = found.name.isEmpty ? s.name : found.name
            for e in found.episodes where e.date.startsWith(prefix) && !(e.number.season == 0 && e.number.episode == 0) {
                out.append(Release(
                    title: Meta(id: s.id, type: "series", name: name, poster: found.poster ?? e.still, description: e.overview, imdbId: s.id.startsWith("tt") ? s.id.substringBefore(":") : nil),
                    episode: e.number, episodeTitle: e.name, date: e.date, at: e.at, isAnime: found.isAnime, vote: e.vote))
            }
        }
        out += films.compactMap { $0 }.filter { $0.date.startsWith(prefix) }

        func plain(_ s: String) -> String { s.lowercased().filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) } }
        var seen = Set<String>()
        out = out.filter { r in seen.insert("\(r.isMovie)|\(plain(r.title.name))|\(r.number ?? "")|\(r.date)").inserted }
        // TMDB puts a sequel into the season before it, so one airing can come as S1E14 and as
        // S2E3. Of several seasons of a show on one day, the newest is the real one.
        var newest: [String: Int] = [:]
        for r in out { if let e = r.episode { let k = plain(r.title.name) + r.date; newest[k] = max(newest[k] ?? 0, e.season) } }
        return out.filter { r in r.episode.map { $0.season == newest[plain(r.title.name) + r.date] } ?? true }.stableSorted { $0.date.isBefore($1.date) }
    }

    /// A month back and a year on: what is looked up once serves the months around.
    private func near(_ date: String) -> Bool {
        guard let ms = ISODate.dateMs(date.take(10)) else { return false }
        return ms >= clock.now() - 31 * dayLength && ms <= clock.now() + 400 * dayLength
    }

    private func show(_ id: String) async -> Show? {
        if let had = series[id], clock.now() - had.at < Self.keptFor { return had.found }
        do {
            let found = try await shows.run { try await self.lookUp(id) }
            series[id] = (clock.now(), found)
            return found
        } catch { return nil }
    }

    private func lookUp(_ id: String) async throws -> Show? {
        if ["kitsu:", "mal:", "anilist:"].contains(where: id.startsWith) { return try await anime(id) }
        let imdb = id.startsWith("tt") ? id.substringBefore(":") : nil
        var failure: Error?
        if let imdb {
            do { if let s = try await cinemeta(imdb) { return s } } catch { failure = error }
        }
        if browsing.tmdb.hasKey {
            var tv = Tmdb.tmdbId(id).flatMap { $0.kind == "tv" ? $0.id : nil }
            if tv == nil, let imdb { tv = try await browsing.tmdb.get("find/\(imdb)", ["external_source": "imdb_id"])["tv_results"]?[0]?["id"]?.text }
            if let tv { return try await tmdb(tv) }
        } else if let imdb { return try await tvmaze(imdb) }
        if let failure { throw failure }
        return nil
    }

    private func anime(_ id: String) async throws -> Show? {
        let parts = id.split(on: ":")
        guard parts.count > 1, let n = Int(parts[1]) else { return nil }
        let r = try await anizip.run { try await self.browsing.http.send(HTTPRequest("GET", "https://api.ani.zip/mappings?\(parts[0])_id=\(n)")) }
        if r.status == 404 { return nil }
        guard r.ok, let o = r.json?.object else { throw BrowseFailure.refused(r.status) }
        let ids = o.object("mappings")
        let tmdbId = ids?.int("themoviedb_id")
        var also = Set<String>()
        if let i = ids?.content("imdb_id") { also.insert(i) }
        if let t = tmdbId { also.insert("tmdb:tv:\(t)") }
        also.insert(id)
        let episodes = (o.object("episodes") ?? JSON.Object()).compactMap { key, e -> Show.Episode? in
            guard let e = e.object, let when = clock.release(e.content("airDateUtc") ?? e.content("airDate") ?? e.content("airdate")), near(when.date) else { return nil }
            let names = e.object("title") ?? e.object("titles")
            return Show.Episode(
                number: SeasonEpisode(season: e.int("seasonNumber") ?? 1, episode: e.int("episodeNumber") ?? Int(key) ?? 0),
                name: names?.content("en") ?? names?.content("x-jat") ?? names?.content("ja"), date: when.date, at: when.at, still: e.content("image"), overview: e.content("overview"))
        }
        // AniZip has only small stills; the show's own poster is TMDB's.
        var poster: String?
        if browsing.tmdb.hasKey, let tmdbId { poster = (try? await browsing.tmdb.get("tv/\(tmdbId)"))?.content("poster_path").map { tmdbImage($0, "w342") } }
        let titles = o.object("titles")
        return Show(name: titles?.content("en") ?? titles?.content("x-jat") ?? "", poster: poster, isAnime: true, episodes: episodes, also: also)
    }

    private func cinemeta(_ imdb: String) async throws -> Show? {
        guard let m = try await browsing.cinemeta.whole("series", imdb) else { return nil }
        let episodes = (m.array("videos") ?? []).compactMap(\.object).compactMap { v -> Show.Episode? in
            guard let when = clock.release(v.content("released") ?? v.content("firstAired"), days: true), near(when.date), let n = v.int("episode") ?? v.int("number") else { return nil }
            return Show.Episode(number: SeasonEpisode(season: v.int("season") ?? 0, episode: n), name: v.content("name") ?? v.content("title"), date: when.date, at: when.at, still: v.content("thumbnail"), overview: v.content("overview"))
        }
        return episodes.isEmpty ? nil : Show(name: m.content("name") ?? "", poster: m.content("poster"), isAnime: Self.animated(m), episodes: episodes)
    }

    static func animated(_ meta: JSON.Object) -> Bool { (meta.strings("genres") ?? meta.strings("genre") ?? []).contains { ["animation", "anime"].contains($0.lowercased()) } }

    private func tmdb(_ id: String) async throws -> Show? {
        let o = try await detail("tv/\(id)")
        var seasons = Set<Int>()
        for k in ["next_episode_to_air", "last_episode_to_air"] { if let s = o.object(k)?.int("season_number") { seasons.insert(s) } }
        for s in o.array("seasons") ?? [] { if let n = s["season_number"].looseInt, let d = s["air_date"]?.content, near(d) { seasons.insert(n) } }
        var episodes: [Show.Episode] = []
        for season in seasons.sorted() {
            for e in try await browsing.tmdb.get("tv/\(id)/season/\(season)").array("episodes") ?? [] {
                guard let e = e.object, let d = e.content("air_date")?.take(10), near(d), let n = e.int("episode_number") else { continue }
                episodes.append(Show.Episode(
                    number: SeasonEpisode(season: e.int("season_number") ?? season, episode: n), name: e.content("name"), date: d,
                    still: e.content("still_path").map { tmdbImage($0, "w780") }, overview: e.content("overview"), vote: e["vote_average"]?.double))
            }
        }
        return Show(name: name(o, "tv"), poster: o.content("poster_path").map { tmdbImage($0, "w342") }, isAnime: Self.animation(o), episodes: episodes)
    }

    private static func animation(_ o: JSON.Object) -> Bool { (o.array("genres") ?? []).contains { $0["id"].looseInt == 16 } }

    private func detail(_ path: String) async throws -> JSON.Object {
        let base = browsing.options.language.lowercased().substringBefore("-")
        return try await browsing.tmdb.get(path, browsing.options.translateTitles && !base.isEmpty && base != "en" ? ["append_to_response": "translations"] : [:])
    }

    /// The title in the profile's language, in English where TMDB has no translation, or the original.
    private func name(_ o: JSON.Object, _ kind: String) -> String {
        let (key, original) = kind == "movie" ? ("title", "original_title") : ("name", "original_name")
        let name = o.content(key) ?? o.content(original) ?? ""
        if !browsing.options.translateTitles { return o.content(original) ?? name }
        guard BrowseTitle.untranslated(o, kind, browsing.options) else { return name }
        let english = (o.object("translations")?.array("translations") ?? []).first { $0["iso_639_1"]?.text == "en" }
        return english?["data"]?.object?.content(key)?.trimmed ?? name
    }

    /// Without a TMDB key: TVmaze's list of the show.
    private func tvmaze(_ imdb: String) async throws -> Show? {
        func ask(_ path: String) async throws -> JSON? {
            let r = try await browsing.http.send(HTTPRequest("GET", "https://api.tvmaze.com/\(path)"))
            if r.status == 404 { return nil }
            guard r.ok, let j = r.json else { throw BrowseFailure.refused(r.status) }
            return j
        }
        func image(_ o: JSON.Object) -> String? { o.object("image").flatMap { $0.content("original") ?? $0.content("medium") } }
        guard let show = try await ask("lookup/shows?imdb=\(imdb.queryEncoded)")?.object, let id = show.int("id") else { return nil }
        let episodes = (try await ask("shows/\(id)/episodes")?.array ?? []).compactMap(\.object).compactMap { e -> Show.Episode? in
            guard let d = e.content("airdate")?.take(10), near(d) else { return nil }
            return Show.Episode(number: SeasonEpisode(season: e.int("season") ?? 0, episode: e.int("number") ?? 0), name: e.content("name"), date: d, still: image(e), overview: e.content("summary")?.withoutTags)
        }
        return Show(name: show.content("name") ?? "", poster: image(show), isAnime: (show.strings("genres") ?? []).contains { $0.lowercased() == "anime" }, episodes: episodes)
    }

    private func film(_ s: Saved) async -> Release? {
        if let had = films[s.id], clock.now() - had.at < Self.keptFor { return had.found }
        do {
            let found = try await shows.run { try await self.lookUpFilm(s) }
            films[s.id] = (clock.now(), found)
            return found
        } catch { return nil }
    }

    private func lookUpFilm(_ s: Saved) async throws -> Release? {
        let imdb = s.id.startsWith("tt") ? s.id.substringBefore(":") : nil
        if browsing.tmdb.hasKey {
            var id = Tmdb.tmdbId(s.id).flatMap { $0.kind == "movie" ? $0.id : nil }
            if id == nil, let imdb { id = try await browsing.tmdb.get("find/\(imdb)", ["external_source": "imdb_id"])["movie_results"]?[0]?["id"]?.text }
            if let id {
                let o = try await detail("movie/\(id)")
                guard let d = o.content("release_date")?.take(10), near(d), var m = Tmdb.titleMeta(.object(o), "movie") else { return nil }
                m.id = s.id; m.imdbId = imdb; m.name = name(o, "movie")
                return Release(title: m, date: d, isAnime: Self.animation(o))
            }
        }
        guard let imdb, let o = try await browsing.cinemeta.whole("movie", imdb), let d = (o.content("releaseDate") ?? o.content("released"))?.take(10), near(d), var m = Meta(json: .object(o)) else { return nil }
        m.id = s.id; m.imdbId = imdb
        return Release(title: m, date: d, isAnime: Self.animated(o))
    }

    // MARK: TMDB's lists (calendar.ts)

    private func range(_ year: Int, _ month: Int) -> (first: String, last: String) {
        ("\(pad(year, 4))-\(pad(month, 2))-01", "\(pad(year, 4))-\(pad(month, 2))-\(pad(ISODate.daysIn(month: month, year: year), 2))")
    }

    private static func params(_ kind: String, _ range: (first: String, last: String), _ region: String) -> [String: String] {
        var p = ["sort_by": "popularity.desc", "include_adult": "false"]
        let date = kind == "movie" ? "primary_release_date" : "first_air_date"
        p[date + ".gte"] = range.first
        p[date + ".lte"] = range.last
        if kind == "movie" {
            p["with_runtime.gte"] = "30"
            if !region.isEmpty { p["region"] = region }
        }
        return p
    }

    private static func release(_ t: BrowseTitle) -> Release? {
        guard let d = t.releaseDate?.take(10), !t.adult else { return nil }
        return Release(title: t.meta, date: d, isAnime: t.isAnime)
    }

    private func everything(_ prefix: String, _ year: Int, _ month: Int) async throws -> [Release] {
        guard browsing.tmdb.hasKey else { throw BrowseFailure.noKey }
        let r = range(year, month), region = browsing.options.region, tmdb = browsing.tmdb
        return try await Self.gathered([
            { try await tmdb.discover("movie", Self.params("movie", r, region), page: 1) }, { try await tmdb.discover("movie", Self.params("movie", r, region), page: 2) },
            { try await tmdb.movies("upcoming") },
            { try await tmdb.discover("tv", Self.params("tv", r, region), page: 1) }, { try await tmdb.discover("tv", Self.params("tv", r, region), page: 2) },
        ]).compactMap(Self.release)
    }

    /// Every list's titles, in the lists' order. One that fails leaves the rest; when all do, it is said.
    static func gathered<T: Sendable>(_ asks: [@Sendable () async throws -> [T]]) async throws -> [T] {
        let answers = await withTaskGroup(of: (Int, Result<[T], Error>).self) { group in
            for (i, ask) in asks.enumerated() {
                group.addTask { do { return (i, .success(try await ask())) } catch { return (i, .failure(error)) } }
            }
            var out = [Result<[T], Error>?](repeating: nil, count: asks.count)
            for await (i, a) in group { out[i] = a }
            return out.compactMap { $0 }
        }
        try Task.checkCancellation()
        if let first = answers.first, answers.allSatisfy({ if case .failure = $0 { true } else { false } }) { return try first.get() }
        return answers.flatMap { (try? $0.get()) ?? [] }
    }

    private func chosen(_ year: Int, _ month: Int) async throws -> [Release] {
        guard browsing.tmdb.hasKey else { throw BrowseFailure.noKey }
        let r = range(year, month), c = custom, options = browsing.options, tmdb = browsing.tmdb, trackers = trackers
        var asks: [@Sendable () async throws -> [Release]] = []
        if c.traktAnticipated { asks.append { try await trackers.anticipated(r.first.take(8)) } }
        if c.traktWatchlist, trackers.hasTrakt { asks.append { try await trackers.traktCalendar(year, month) } }
        for person in c.people {
            for kind in ["movie", "tv"] {
                asks.append {
                    let o = try await tmdb.get("person/\(person)/\(kind)_credits")
                    return ((o.array("cast") ?? []) + (o.array("crew") ?? [])).compactMap { BrowseTitle($0, kind: kind, options: options) }.compactMap(Self.release)
                }
            }
        }
        for (kind, genres, wanted) in [("movie", c.movieGenres, c.movies || c.anime), ("tv", c.showGenres, c.shows || c.anime)] {
            if !wanted || (genres.isEmpty && c.services.isEmpty && c.countries.isEmpty) { continue }
            var p = Self.params(kind, r, options.region)
            if !genres.isEmpty { p["with_genres"] = genres.map(String.init).joined(separator: c.anyGenre ? "|" : ",") }
            if !c.services.isEmpty {
                p["with_watch_providers"] = c.services.map(String.init).joined(separator: "|")
                p["watch_region"] = options.region.nilIfBlank ?? "US"
            }
            if !c.countries.isEmpty { p["with_origin_country"] = c.countries.joined(separator: "|") }
            asks.append { [p] in try await tmdb.discover(kind, p).compactMap(Self.release) }
        }
        return try await Self.gathered(asks).filter { $0.isAnime ? c.anime : ($0.isMovie ? c.movies : c.shows) }
    }

    // MARK: Anime (anilist/airing.ts, calendar-sources.ts)

    private func airing(_ year: Int, _ month: Int) async throws -> [Release] {
        let query = "query ($start: Int, $end: Int, $page: Int) { Page(page: $page, perPage: 50) { airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) { airingAt episode media { id idMal type isAdult format title { romaji english } coverImage { extraLarge large } bannerImage averageScore description } } pageInfo { hasNextPage } } }"
        let from = clock.start(year: year, month: month, day: 1) / 1000, to = clock.start(year: year, month: month + 1, day: 1) / 1000
        let aniList = browsing.aniList
        var out: [Release] = []
        // Three pages at a time: AniList stops one who asks for more at once.
        for batch in stride(from: 1, through: 10, by: 3) {
            let pages: [(Int, JSON.Object)]
            do {
                pages = try await withThrowingTaskGroup(of: (Int, JSON.Object).self) { group in
                    for page in batch...min(batch + 2, 10) {
                        group.addTask { (page, try await aniList.ask(query, ["start": JSON(from), "end": JSON(to), "page": JSON(page)])["Page"]?.object ?? JSON.Object()) }
                    }
                    var all: [(Int, JSON.Object)] = []
                    for try await p in group { all.append(p) }
                    return all.sorted { $0.0 < $1.0 }
                }
            } catch { if out.isEmpty || error is CancellationError { throw error }; break }
            for (_, p) in pages {
                for n in p.array("airingSchedules") ?? [] {
                    guard let m = n["media"]?.object, m.content("type") == "ANIME" else { continue }
                    if let r = anime(m, episode: n["episode"].looseInt, at: n["airingAt"].looseInt, poster: ["large", "extraLarge"]) { out.append(r) }
                }
            }
            if pages.contains(where: { $0.1.object("pageInfo")?.bool("hasNextPage") == false }) { break }
        }
        return out
    }

    /// The dubbed episodes, from the schedule the Mac reads.
    private func dubs() async throws -> [Release] {
        let r = try await browsing.http.send(HTTPRequest("GET", "https://raw.githubusercontent.com/RockinChaos/AniSchedule/master/raw/v2/dub-schedule.json"))
        guard r.ok, let list = r.json?.array else { throw BrowseFailure.refused(r.status) }
        return list.compactMap(\.object).flatMap { m in
            (m.object("airingSchedule")?.array("nodes") ?? []).compactMap { n in anime(m, episode: n["episode"].looseInt, at: n["airingAt"].looseInt, poster: ["extraLarge", "medium"]) }
        }
    }

    private func anime(_ m: JSON.Object, episode: Int?, at: Int?, poster: [String]) -> Release? {
        guard let episode, let at, m.bool("isAdult") != true, m.content("format") != "MOVIE",
              let id = m.int("idMal").map({ "mal:\($0)" }) ?? m.int("id").map({ "anilist:\($0)" }) else { return nil }
        let names = m.object("title"), cover = m.object("coverImage")
        let name = names?.content("english")?.trimmed ?? names?.content("romaji")?.trimmed ?? "Untitled"
        return Release(
            title: Meta(
                id: id, type: "series", name: name.replacing(#/(?i)\bSeason\s+(\d+)/#, maxReplacements: 1) { "S\($0.1)" }, poster: poster.lazy.compactMap { cover?.content($0) }.first,
                background: m.content("bannerImage"), description: m.content("description")?.withoutTags, imdbRating: m.double("averageScore").map { Num.oneDecimal($0 / 10) }),
            episode: SeasonEpisode(season: 1, episode: episode), date: clock.wall(at * 1000).date, at: at * 1000, isAnime: true, plainNumber: true)
    }
}

extension String {
    /// The words of a text that came as HTML.
    var withoutTags: String { replacing(#/(?i)<br\s*/?>/#, with: " ").replacing(#/<[^>]*>/#, with: "").replacing(#/\s+/#, with: " ").trimmed }
}

extension CinemetaBrowse {
    /// A title's own document, whole; nil when Cinemeta has none.
    func whole(_ type: String, _ id: String) async throws -> JSON.Object? {
        let r = try await http.send(HTTPRequest("GET", "\(Stremio.cinemeta)/meta/\(type)/\(id).json"))
        if r.status == 404 { return nil }
        guard r.ok, let o = r.json?.object else { throw BrowseFailure.refused(r.status) }
        return o.object("meta").flatMap { $0.content("name") == nil ? nil : $0 }
    }
}
