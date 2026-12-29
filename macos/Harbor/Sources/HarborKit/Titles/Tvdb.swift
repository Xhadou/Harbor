import Foundation

/// The order TheTVDB lists a show's episodes in (tvdb-order.ts): as aired, as on the discs, by one count
/// through all seasons, and so on. An episode is named by its aired place, by which it is played.
public struct TvdbOrder: Codable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case aired, dvd, absolute, tvdbabsolute, alternate, regional

        public init?(setting: String) { self.init(rawValue: setting == "official" ? "aired" : setting) }

        var usualName: String {
            switch self {
            case .aired: "Aired Order"
            case .dvd: "DVD Order"
            case .absolute: "Absolute Order"
            case .tvdbabsolute: "TVDB Absolute Order"
            case .alternate: "Alternate Order"
            case .regional: "Regional Order"
            }
        }
        /// All episodes in one row.
        var isOneCount: Bool { self == .absolute || self == .tvdbabsolute }
    }

    public struct Episode: Codable, Hashable, Sendable {
        public var id: Int
        public var season: Int
        public var episode: Int
        public var note: EpisodeNote
        /// Its number through the whole show.
        public var absolute: Int?
    }

    public struct Season: Codable, Hashable, Sendable, Identifiable {
        public var number: Int
        public var name: String
        public var episodes: [Episode]
        public var id: Int { number }
        public var isGeneric: Bool { name == "All Episodes" || EpisodeRules.isGenericSeason(name, number) }

        /// When it began and ended.
        public var dates: (from: String, to: String)? {
            let d = episodes.compactMap { $0.note.aired }
            guard let a = d.min(), let b = d.max() else { return nil }
            return (a, b)
        }
    }

    public var kind: Kind
    public var seasons: [Season]
    /// Whether the seasons' own names were asked for already.
    public internal(set) var named: Bool
    /// The number of the group that holds what TheTVDB hasn't got.
    public static let rest = -1

    /// Of an anime entry's show, the seasons it has episodes of, and the others under `name`, by
    /// their own numbers. Nil where it has none.
    public func of(_ videos: [Video], rest name: String) -> TvdbOrder? {
        let places = Set(videos.compactMap(\.place))
        var out = self, has = Set<SeasonEpisode>()
        out.seasons = seasons.compactMap { s in
            var s = s
            s.episodes = s.episodes.filter { e in
                let at = SeasonEpisode(season: e.season, episode: e.episode)
                if places.contains(at) { has.insert(at); return true }
                return false
            }
            return s.episodes.isEmpty ? nil : s
        }
        guard !out.seasons.isEmpty else { return nil }
        let left = videos.filter { v in v.place.map { !has.contains($0) } ?? true }
        if !left.isEmpty {
            out.seasons.append(Season(number: Self.rest, name: name, episodes: left.map { v in
                Episode(id: 0, season: v.season, episode: v.episode, note: EpisodeNote(aired: v.released.map { String($0.prefix(10)) }))
            }))
        }
        return out
    }
}

/// TheTVDB, with the profile's own key or, without one, through Harbor's service.
public actor Tvdb {
    private let base: String
    private let http: HTTPClient
    private let key: String?
    private let store: Store
    private let clock: @Sendable () -> Int
    private let pause: @Sendable () async -> Void
    private var token: (text: String, at: Int)?
    private var entering: Task<String?, Never>?
    private var kept: [String: (at: Int, data: JSON)] = [:]

    private struct Stored: Codable { var at: Int; var until: Int; var order: TvdbOrder }

    public nonisolated let hasKey: Bool

    public init(http: HTTPClient, key: String?, service: String, kept: Store, clock: @escaping @Sendable () -> Int = { nowMs() }, pause: @escaping @Sendable () async -> Void = { try? await Task.sleep(for: .milliseconds(350)) }) {
        self.key = key?.trimmed.nilIfBlank
        hasKey = self.key != nil
        base = hasKey ? "https://api4.thetvdb.com/v4" : service + "/api/tvdb/v4"
        self.http = http; store = kept; self.clock = clock; self.pause = pause
    }

    private func enter(_ key: String) async -> String? {
        if let t = token, clock() - t.at < 23 * 3_600_000 { return t.text }
        if let entering { return await entering.value }
        let task = Task { [http, base] () -> String? in
            guard let r = try? await http.send(HTTPRequest("POST", "\(base)/login", headers: ["Content-Type": "application/json", "Accept": "application/json"], body: JSON.object(["apikey": .string(key)]).data)), r.ok else { return nil }
            return r.json?["data"]?["token"]?.content
        }
        entering = task
        let t = await task.value
        entering = nil
        if let t { token = (t, clock()) }
        return t
    }

    func get(_ path: String) async -> JSON? {
        if let had = kept[path], clock() - had.at < 600_000 { return had.data }
        for attempt in 0..<2 {
            var headers = ["Accept": "application/json"], t: String?
            if let key {
                t = await enter(key)
                guard let t else { return nil }
                headers["Authorization"] = "Bearer \(t)"
            }
            let r = try? await http.send(HTTPRequest("GET", base + path, headers: headers))
            if r?.status == 401, t != nil { if token?.text == t { token = nil }; continue }
            if r == nil || r!.status >= 500 { if attempt == 0 { await pause() }; continue }
            guard r!.ok, let data = r!.json?["data"], !data.isNull else { return nil }
            if kept.count > 60 { kept = [:] }
            kept[path] = (clock(), data)
            return data
        }
        return nil
    }

    /// Its number for a show, by the one IMDb or TMDB has.
    func series(_ remote: String) async -> Int? {
        guard remote.wholeMatch(of: /\w+/) != nil, let hits = await get("/search/remoteid/\(remote)")?.array else { return nil }
        let h = hits.first { $0["series"]?["id"]?.looseInt != nil } ?? hits.first { $0["type"]?.string == "series" } ?? hits.first
        return (h?["series"]?["id"]?.looseInt ?? h?["tvdb_id"]?.looseInt).flatMap { $0 > 0 ? $0 : nil }
    }

    private func about(_ series: Int) async -> [JSON.Object] { await get("/series/\(series)/extended?short=true")?["seasons"]?.array?.compactMap(\.object) ?? [] }

    /// The orders it has the show in, under its own names for them.
    public func kinds(_ remote: String) async -> [(kind: TvdbOrder.Kind, name: String)] {
        guard let id = await series(remote) else { return [] }
        var names: [TvdbOrder.Kind: String] = [:]
        for s in await about(id) {
            guard let slug = s.object("type")?.content("type"), let k = TvdbOrder.Kind(setting: slug), names[k] == nil else { continue }
            names[k] = s.object("type")?.content("name") ?? k.usualName
        }
        if names[.absolute] != nil { names[.tvdbabsolute] = TvdbOrder.Kind.tvdbabsolute.usualName }
        return TvdbOrder.Kind.allCases.compactMap { k in names[k].map { (k, $0) } }
    }

    static func picture(_ v: JSON?) -> String? { v.content.map { $0.startsWith("http") ? $0 : "https://artworks.thetvdb.com\($0.startsWith("/") ? "" : "/")\($0)" } }

    private struct Row { var id: Int; var number: Int; var season: Int; var absolute: Int?; var note: EpisodeNote }

    /// All pages of it, or nil: a part of a list would put episodes in wrong places.
    private func rows(_ series: Int, _ slug: String, _ language: String? = nil) async -> [Row]? {
        var out: [Row] = []
        for page in 0..<20 {
            guard let all = await get("/series/\(series)/episodes/\(slug)\(language.map { "/\($0)" } ?? "")?page=\(page)")?["episodes"]?.array else { return nil }
            out += all.compactMap { j in
                guard let e = j.object, let id = e.int("id"), let n = e.int("number") else { return nil }
                return Row(id: id, number: n, season: e.int("seasonNumber") ?? 0, absolute: e.int("absoluteNumber").flatMap { $0 > 0 ? $0 : nil }, note: EpisodeNote(name: e.content("name"), overview: e.content("overview"), still: Self.picture(e["image"]), aired: e.content("aired"), runtime: e.int("runtime")))
            }
            if all.count < 500 { return out }
        }
        return nil
    }

    /// The show in an order, from what is kept or asked for anew; nil where TheTVDB hasn't got it so.
    public func order(_ remote: String, _ kind: TvdbOrder.Kind, language: String) async -> TvdbOrder? {
        guard let id = await series(remote) else { return nil }
        let place = "\(id).\(kind.rawValue).\(language)"
        if let s = store.string(place).flatMap({ try? JSONDecoder().decode(Stored.self, from: Data($0.utf8)) }), clock() < s.until, s.at <= clock() { return s.order }
        guard let made = await build(id, kind, language) else { return nil }
        keep(made, place)
        return made
    }

    /// The same with the seasons' names in English, which take a request each.
    public func named(_ order: TvdbOrder, _ remote: String, language: String) async -> TvdbOrder {
        guard !order.named, let id = await series(remote) else { return order }
        let slug = order.kind == .aired ? "official" : order.kind.rawValue, all = await about(id).filter { $0.object("type")?.content("type") == slug && ($0.int("number") ?? -1) >= 0 }
        var names: [Int: String] = [:]
        for start in stride(from: 0, to: all.count, by: 4) {
            let part = all[start..<min(start + 4, all.count)]
            await withTaskGroup(of: (Int, String?).self) { g in
                for s in part { if let n = s.int("number"), let sid = s.int("id") { g.addTask { (n, await self.get("/seasons/\(sid)/translations/eng")?["name"]?.content?.trimmed) } } }
                for await (n, name) in g { names[n] = name.flatMap { Self.isReadable($0) ? $0 : nil } }
            }
            if Task.isCancelled { return order }
        }
        var out = order
        out.named = true
        for i in out.seasons.indices { if let n = names[out.seasons[i].number], !EpisodeRules.isGenericSeason(n, out.seasons[i].number) { out.seasons[i].name = n } }
        keep(out, "\(id).\(order.kind.rawValue).\(language)")
        return out
    }

    /// Three days, or six hours while an episode that is out has no name yet, or one is about to be.
    private func keep(_ o: TvdbOrder, _ place: String) {
        let now = clock(), all = o.seasons.flatMap(\.episodes)
        let restless = all.contains { e in
            guard let at = e.note.aired.flatMap(ISODate.dateMs) else { return false }
            return at > now - 14 * dayLength && at < now + 14 * dayLength || at <= now && (e.note.name.map(EpisodeWords.isPlaceholder) ?? true)
        }
        if let text = try? JSONEncoder().encode(Stored(at: now, until: now + (restless ? dayLength / 4 : 3 * dayLength), order: o)) { store.set(String(decoding: text, as: UTF8.self), for: place) }
    }

    /// No Japanese, Chinese or Korean, which most can't read as a season's name.
    static func isReadable(_ s: String) -> Bool { !s.contains(/[\u{3040}-\u{30FF}\u{3400}-\u{9FFF}\u{AC00}-\u{D7AF}]/) }

    private func build(_ series: Int, _ kind: TvdbOrder.Kind, _ language: String) async -> TvdbOrder? {
        let slug = switch kind { case .aired, .absolute: "default"; case .tvdbabsolute: "absolute"; default: kind.rawValue }
        let one = kind.isOneCount, tongue = language == "eng" ? nil : language
        async let usual = rows(series, "default")
        async let theirs = slug == "default" ? nil : rows(series, slug)
        async let english = rows(series, slug, "eng")
        async let mine = tongue == nil ? nil : rows(series, slug, tongue)
        async let infos = one ? [] : about(series)
        guard let aired = await usual, let listed = slug == "default" ? aired : await theirs, !listed.isEmpty else { return nil }
        func by(_ r: [Row]?) -> [Int: EpisodeNote] { Dictionary((r ?? []).map { ($0.id, $0.note) }) { $1 } }
        let inEnglish = by(await english), inMine = by(await mine)
        // An episode is played by where it aired, whatever place it has in this order.
        let place = Dictionary(aired.filter { $0.season >= 1 }.map { ($0.id, ($0.season, $0.number)) }) { $1 }
        var groups: [Int: [(episode: TvdbOrder.Episode, listed: (Int, Int))]] = [:], seen = Set<Int>()
        for r in listed where seen.insert(r.id).inserted {
            let at = place[r.id] ?? (r.season, r.number)
            if kind == .absolute, at.0 < 1 { continue }
            var n = r.note
            n.name = EpisodeWords.first([inMine[r.id]?.name, inEnglish[r.id]?.name, r.note.name])
            n.overview = EpisodeWords.first([inMine[r.id]?.overview, inEnglish[r.id]?.overview, r.note.overview])
            groups[one ? 1 : r.season, default: []].append((.init(id: r.id, season: at.0, episode: at.1, note: n, absolute: r.absolute), (r.season, r.number)))
        }
        guard !groups.isEmpty else { return nil }
        // Where two would be the same episode, as in a part shown twice, they go by their place here.
        for (g, all) in groups where Set(all.map { "\($0.episode.season):\($0.episode.episode)" }).count < all.count && Set(all.map { "\($0.listed.0):\($0.listed.1)" }).count == all.count {
            groups[g] = all.map { x in var e = x.episode; (e.season, e.episode) = x.listed; return (e, x.listed) }
        }
        if kind == .absolute { groups[1]?.sort { ($0.episode.season, $0.episode.episode) < ($1.episode.season, $1.episode.episode) } }
        let type = kind == .aired ? "official" : kind.rawValue
        var names: [Int: String] = [:]
        for s in await infos where s.object("type")?.content("type") == type { if let n = s.int("number"), n >= 0, let name = s.content("name")?.trimmed, Self.isReadable(name) { names[n] = name } }
        let numbers = groups.keys.sorted { a, b in a <= 0 ? false : b <= 0 ? true : a < b }
        return TvdbOrder(kind: kind, seasons: numbers.map { n in .init(number: n, name: one ? "All Episodes" : names[n] ?? (n == 0 ? "Specials" : "Season \(n)"), episodes: groups[n]!.map(\.episode)) }, named: one)
    }

    /// TheTVDB's letters for a language.
    public static func language(_ code: String) -> String {
        ["en": "eng", "es": "spa", "fr": "fra", "de": "deu", "it": "ita", "ja": "jpn", "ko": "kor", "ru": "rus", "pt": "por", "zh": "zho", "ar": "ara", "nl": "nld", "pl": "pol", "tr": "tur", "sv": "swe",
         "da": "dan", "fi": "fin", "no": "nor", "cs": "ces", "hu": "hun", "el": "ell", "he": "heb", "th": "tha", "vi": "vie", "id": "ind", "uk": "ukr", "ro": "ron", "hi": "hin"][code.lowercased().substringBefore("-")] ?? "eng"
    }
}
