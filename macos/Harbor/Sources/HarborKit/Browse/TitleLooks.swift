import CryptoKit
import Foundation

// How titles are shown, by the profile's settings: which of an anime's names, whose words tell
// the story, and the language of the artwork.

/// `animeTitleLanguage` (anime-title.ts): the one of an anime's names its card carries.
public enum AnimeNaming: String, Hashable, Sendable {
    case english, romaji, native

    public func pick(english: String?, romaji: String?, native: String?) -> String? {
        switch self {
        case .english: english ?? romaji ?? native
        case .romaji: romaji ?? english ?? native
        case .native: native ?? romaji ?? english
        }
    }

    /// Of an anime as MyAnimeList lists it: the name there is the romaji one.
    func ofMal(_ n: JSON.Object) -> String? {
        let other = n.object("alternative_titles")
        return pick(english: other?.content("en")?.nilIfBlank, romaji: n.content("title"), native: other?.content("ja")?.nilIfBlank)
    }
}

/// `tmdbImageLangs` (tmdb-image-lang.ts): the languages artwork is wanted in, best first; nil
/// stands for the title's own.
public struct ArtLanguages: Hashable, Sendable {
    public var wanted: [String?] = ["en", nil]
    /// The language of the titles, the next choice after those.
    var titles = ""

    public init() {}

    init(names: [String], titles: String) {
        var out: [String?] = []
        for n in names {
            let one = n.trimmed.lowercased() == "original" ? nil : BrowseOptions.code(n)
            if one == nil, n.trimmed.lowercased() != "original" { continue }
            if !out.contains(one) { out.append(one) }
        }
        if !out.isEmpty { wanted = out }
        self.titles = titles.lowercased().substringBefore("-")
    }

    /// Whether the usual English artwork isn't what is wanted, so that a title's own list of it is asked for.
    public var differs: Bool {
        guard let first = wanted.first, let first else { return true }
        return first != "en" || !(titles.isEmpty || titles == "en")
    }

    /// The best of TMDB's posters or logos for this profile: by language, then as voted.
    func best(_ images: [JSON]?, original: String?) -> String? {
        let own = original?.lowercased().substringBefore("-")
        var order: [String?] = []
        func add(_ c: String?) { if !order.contains(c) { order.append(c) } }
        for c in wanted { if let c { add(c) } else { if let own { add(own) }; add(nil) } }
        if !titles.isEmpty { add(titles) }
        add("en")
        if let own { add(own) }
        add(nil)
        let all = (images ?? []).compactMap(\.object).filter { $0.content("file_path") != nil }
        func rank(_ o: JSON.Object) -> Int { order.firstIndex(of: o.content("iso_639_1")) ?? order.count }
        return all.stableSorted { a, b in
            rank(a) != rank(b) ? rank(a) < rank(b) : (a.double("vote_average") ?? 0) > (b.double("vote_average") ?? 0)
        }.first?.content("file_path")
    }
}

extension Meta {
    /// customizable-rows.tsx `isUnreleased`: a date still to come, or a year after this one.
    public func unreleased(now: Int) -> Bool { comesLater(released: released, year: releaseInfo, now: now) }
}

public func comesLater(released: String?, year: String?, now: Int) -> Bool {
    if let released, let at = ISODate.instantMs(released) ?? ISODate.instantMs(released + "T00:00:00Z") { return at > now }
    guard let y = year?.trimmed.take(4).toInt else { return false }
    return y > Calendar.current.component(.year, from: Date(timeIntervalSince1970: Double(now) / 1000))
}

extension Browsing {
    /// A title's poster in the artwork's language, as TMDB lists them; nil where it has none.
    public func poster(of id: String, type: String) async -> String? {
        guard tmdb.hasKey, let (kind, number, _) = await tmdbNumber(id, type), let o = try? await tmdb.get("\(kind)/\(number)", ["append_to_response": "images", "include_image_language": Self.everyLanguage(options.art)]) else { return nil }
        return options.art.best(o.object("images")?.array("posters"), original: o.content("original_language")).map { tmdbImage($0, "w342") }
    }

    /// TMDB's number for a title under any id here, and the language it was made in where that was said.
    func tmdbNumber(_ id: String, _ type: String) async -> (kind: String, number: String, language: String?)? {
        if let t = Tmdb.tmdbId(id) { return (t.kind, t.id, nil) }
        guard id.startsWith("tt"), let t = try? await title(imdb: id, type: type) else { return nil }
        return (t.kind, String(t.number), t.language)
    }

    /// TMDB wants the languages named; the title's own isn't known yet, so the common ones go along.
    static func everyLanguage(_ art: ArtLanguages) -> String {
        var out: [String] = []
        for c in art.wanted.compactMap({ $0 }) + [art.titles, "en", "ja", "ko", "zh", "fr", "es", "de", "it", "hi", "pt", "ru", "tr", "sv", "da", "no", "ar", "pl", "nl"] where !c.isEmpty && !out.contains(c) { out.append(c) }
        return (out + ["null"]).joined(separator: ",")
    }

    /// The language each title was made in, by TMDB: for Home's languages. Empty where TMDB doesn't
    /// know the title; one that couldn't be asked about is left out.
    public func languages(of titles: [(id: String, type: String)]) async -> [String: String] {
        var out: [String: String] = [:]
        await withTaskGroup(of: (String, String)?.self) { group in
            // TMDB is asked six at a time as it is; a few more wait their turn.
            var rest = titles.makeIterator()
            func next() { if let t = rest.next() { group.addTask { await language(t.id, t.type).map { (t.id, $0) } } } }
            for _ in 0..<8 { next() }
            for await found in group {
                if let (id, l) = found { out[id] = l }
                if !Task.isCancelled { next() }
            }
        }
        return out
    }

    private func language(_ id: String, _ type: String) async -> String? {
        do {
            if let t = Tmdb.tmdbId(id) { return try await tmdb.get("\(t.kind)/\(t.id)").content("original_language") ?? "" }
            return id.startsWith("tt") ? try await title(imdb: id, type: type)?.language ?? "" : ""
        } catch { return nil }
    }

    /// The names of these anime ("kitsu:…"), by id; one that couldn't be asked about is left out.
    public func animeNames(of ids: [String]) async -> [String: String] {
        await withTaskGroup(of: (String, String)?.self) { group in
            for id in ids {
                guard id.hasPrefix("kitsu:"), let n = Int(id.dropFirst(6).prefix { $0 != ":" }) else { continue }
                group.addTask { await animeName(kitsu: n).map { (id, $0) } }
            }
            var out: [String: String] = [:]
            for await found in group { if let (id, name) = found { out[id] = name } }
            return out
        }
    }

    /// How subtitle sites count this episode of an anime site's own entry.
    public func animeNumbers(_ videoId: String, episode: Int?) async -> AnimeNumbers? { await AnimeNumberBook.shared.find(videoId, episode: episode, http: http) }

    /// An anime's name as the profile wants it, from Kitsu's own list of them (anime-title.ts).
    public func animeName(kitsu: Int) async -> String? {
        guard let r = try? await http.send(HTTPRequest("GET", "https://kitsu.io/api/edge/anime/\(kitsu)", headers: ["Accept": "application/vnd.api+json"])), r.ok,
              let a = r.json?["data"]?["attributes"]?.object else { return nil }
        let t = a.object("titles")
        return options.animeNaming.pick(english: t?.content("en"), romaji: t?.content("en_jp"), native: t?.content("ja_jp")) ?? a.content("canonicalTitle")
    }
}

// MARK: The big picture on Home

/// `heroFeed`: what fills it. The service the released app asked is gone, so these are the lists
/// it was made from.
public enum HeroFeed: String, CaseIterable, Sendable { case trending, trakt, simkl, classic }

extension Browsing {
    /// Films and shows by turns, best first; empty where the list can't be had, which leaves Home's own rows.
    public func hero(_ feed: HeroFeed, profile: String, trackers: Trackers, outside: HTTPClient) async -> [Meta] {
        switch feed {
        case .classic: return []
        case .trending:
            if tmdb.hasKey {
                async let films = try? tmdb.trending("movie"), shows = try? tmdb.trending("tv")
                func fit(_ l: [BrowseTitle]?) -> [Meta] {
                    (l ?? []).filter { t in !t.adult && t.meta.background != nil && (options.homeLanguages.isEmpty || t.language.map(options.homeLanguages.contains) != false) }.map(\.meta)
                }
                return await Self.byTurns(fit(films), fit(shows))
            }
            async let films = try? cinemeta.top("movie"), shows = try? cinemeta.top("series")
            return await Self.byTurns(shown(films ?? []), shown(shows ?? []))
        case .trakt:
            async let films = try? trackers.ask(profile, .trakt, "GET", "/movies/trending?extended=full&limit=12")
            async let shows = try? trackers.ask(profile, .trakt, "GET", "/shows/trending?extended=full&limit=12")
            return await Self.byTurns(Self.trakt(films ?? nil, "movie"), Self.trakt(shows ?? nil, "show"))
        case .simkl:
            let app = "client_id=\(simklClientId)&app-name=harbor&app-version=1"
            guard let r = try? await outside.send(HTTPRequest("GET", "https://data.simkl.in/discover/trending/today_100.json?\(app)", headers: ["User-Agent": "Harbor"])), r.ok, let o = r.json?.object else { return [] }
            return Self.byTurns(Self.simkl(o.array("movies"), "movie"), Self.simkl(o.array("tv"), "series"))
        }
    }

    static func byTurns(_ a: [Meta], _ b: [Meta]) -> [Meta] {
        (0..<max(a.count, b.count)).flatMap { i in [a, b].compactMap { $0.indices.contains(i) ? $0[i] : nil } }
    }

    static func trakt(_ list: JSON?, _ kind: String) -> [Meta] {
        (list?.array ?? []).compactMap { e in
            guard let o = e[kind]?.object, let imdb = o.object("ids")?.content("imdb"), imdb.startsWith("tt"), let name = o.content("title") else { return nil }
            return Meta(id: imdb, type: kind == "movie" ? "movie" : "series", name: name, description: o.content("overview"),
                        releaseInfo: o.int("year").map(String.init), imdbId: imdb, genres: [])
        }
    }

    static func simkl(_ list: [JSON]?, _ type: String) -> [Meta] {
        (list ?? []).compactMap { e in
            guard let o = e.object, let imdb = o.object("ids")?.content("imdb"), imdb.startsWith("tt"), let name = o.content("title") else { return nil }
            return Meta(id: imdb, type: type, name: name, description: o.content("overview"), releaseInfo: o.content("release_date").map { String($0.suffix(4)) }, imdbId: imdb)
        }
    }
}

// MARK: Whose word counts

/// `addonOnlyMetadata` and `metadataSources` (metadata-sources.ts): with Harbor's built-in details
/// switched off, which installed addon, fanart.tv or TMDB says what on a title's page. The first with something to say wins.
public struct MetaSources: Hashable, Sendable {
    public enum Section: String, CaseIterable, Sendable { case title, description, backdrop, logo, episodes, cast, trailers }
    public struct Source: Hashable, Sendable, Identifiable {
        public let id: String
        public let name: String
        /// The addon it is; nil for TMDB and fanart.tv.
        public let base: String?
    }

    /// Only the installed addons, and services the profile has a key for, are asked.
    public let strict: Bool
    private let saved: [String: [String]]
    private let addons: [Source]
    private let tmdb: Bool
    private let fanart: Bool

    public init(_ settings: JSON.Object?, addons: [Addon], tmdb: Bool, fanart: Bool = false) {
        strict = settings?.bool("addonOnlyMetadata") ?? false
        saved = (settings?.object("metadataSources") ?? JSON.Object()).reduce(into: [:]) { $0[$1.0] = $1.1.array?.compactMap(\.string) }
        var seen = Set<String>()
        self.addons = addons.filter { $0.resourceNames.contains("meta") }.map { Source(id: "addon:" + Self.key($0), name: $0.name, base: $0.base) }.filter { seen.insert($0.id).inserted }
        self.tmdb = tmdb
        self.fanart = fanart
    }

    /// `metadataAddonOrder` (metadata-addons.ts): the addons named there first and in that order, the rest as they were.
    public static func ordered(_ addons: [Addon], _ settings: JSON.Object?) -> [Addon] {
        let order = (settings?["metadataAddonOrder"]?.array ?? []).compactMap(\.string)
        guard !order.isEmpty else { return addons }
        return addons.map { ($0, order.firstIndex(of: key($0)) ?? .max) }.stableSorted { $0.1 < $1.1 }.map(\.0)
    }

    /// addon-configuration-key.ts: the address told apart without being written down, since it may hold a key.
    static func key(_ a: Addon) -> String {
        let base = a.base.hasSuffix("/manifest.json") ? String(a.base.dropLast("/manifest.json".count)) : a.base
        return SHA256.hash(data: Data(base.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The sources of a section in the profile's order, ones it never placed last.
    public func chain(_ s: Section) -> [Source] {
        let all = addons + (fanart && (s == .backdrop || s == .logo) ? [Source(id: "fanart", name: "Fanart.tv", base: nil)] : [])
            + (tmdb && s != .episodes ? [Source(id: "tmdb", name: "TMDB", base: nil)] : [])
        let kept = (saved[s.rawValue] ?? []).compactMap { id in all.first { $0.id == id } }
        var seen = Set<String>()
        return (kept + all).filter { seen.insert($0.id).inserted }
    }

    /// Whether the profile put the section's sources in an order of its own.
    public func isPlaced(_ s: Section) -> Bool { saved[s.rawValue]?.isEmpty == false }

    /// `metadataSources` with the section in this order; nil gives it back its usual one.
    public static func placing(_ settings: JSON.Object?, _ s: Section, _ ids: [String]?) -> JSON {
        var o = settings?.object("metadataSources") ?? JSON.Object()
        o[s.rawValue] = ids.map { .array($0.map(JSON.string)) }
        return .object(o)
    }

    /// What the sources say of a title, each section from the first that has it. `tmdb` are TMDB's words for it, `fanart` what fanart.tv has.
    public func resolve(_ m: Meta, client: AddonClient, tmdb found: TitleExtras?, fanart art: FanartPictures? = nil) async -> Meta {
        let asked = await withTaskGroup(of: (String, Meta?).self) { group in
            for a in addons { if let base = a.base { group.addTask { (a.id, try? await client.meta(at: base, type: m.type, id: m.id)) } } }
            var out: [String: Meta] = [:]
            for await (id, one) in group { out[id] = one }
            return out
        }
        var theirs = asked
        if let f = found { theirs["tmdb"] = Meta(name: f.name ?? "", background: f.backdrop, logo: f.logo, description: f.overview) }
        if let art { theirs["fanart"] = Meta(name: "", background: art.backdrop, logo: art.logo) }
        func first<T>(_ s: Section, _ pick: @escaping (Meta) -> T?) -> T? { chain(s).lazy.compactMap { theirs[$0.id].flatMap(pick) }.first }
        var out = m
        if let v = first(.title, { $0.name.nilIfBlank }) { out.name = v }
        out.description = first(.description) { $0.description?.nilIfBlank } ?? m.description
        out.background = first(.backdrop) { $0.background?.nilIfBlank } ?? m.background
        out.logo = first(.logo) { $0.logo?.nilIfBlank } ?? m.logo
        out.videos = first(.episodes) { $0.videos.isEmpty ? nil : $0.videos } ?? m.videos
        return out
    }

    /// Whether TMDB's cast or trailers stand before the addons'.
    public func tmdbLeads(_ s: Section) -> Bool { chain(s).first?.id == "tmdb" }
}
