import Foundation

/// Which anime entry a show's episode is in, for a show opened by its IMDb or TMDB number: anime addons know the
/// entries, each counted from 1 (anime-identity.ts, anime-mapping.ts).
public actor AnimeSourceNames {
    private let http: HTTPClient
    private let store: any Store
    /// Where the long list of shared shows is kept.
    private let folder: URL?
    private let now: @Sendable () -> Int
    private let gate = RequestGate(4)
    private var asking: [String: Task<Found, Never>] = [:]
    private var names: [Int: [String]] = [:]
    private var shared: SharedShows?
    private var retryAfter = 0

    static let key = "anime.entries.v2"
    static let hour = 60 * 60 * 1000

    public init(http: HTTPClient, store: any Store, folder: URL? = nil, now: @escaping @Sendable () -> Int = nowMs) {
        self.http = http; self.store = store; self.folder = folder; self.now = now
    }

    /// Nil entry: it is no anime, or not one that could be placed. `sure`: every place asked did answer.
    private struct Found: Sendable { var entry: String?; var sure = true }

    /// Whether the episode has to be looked for at all.
    public static func eligible(_ id: String, _ e: StreamEpisode?) -> Bool {
        guard let e, e.kitsuStreamId == nil else { return false }
        if SourceHistory.isAnimeListing(id) { return (e.imdbSeason ?? 0) >= 1 }
        return (id.hasPrefix("tt") || id.hasPrefix("tmdb:tv:")) && e.imdbSeason ?? e.season >= 1
    }

    /// "kitsu:1:3" for the episode. `known`: the title is surely Japanese animation, which is worth asking further for.
    public func entry(_ id: String, imdb: String?, _ e: StreamEpisode, title: String, known: Bool) async -> String? {
        let pairs = AnimeCore.coordPairs(season: Double(e.season), episode: Double(e.episode), imdbSeason: e.imdbSeason.map(Double.init), imdbEpisode: e.imdbEpisode.map(Double.init))
        guard !pairs.isEmpty else { return nil }
        // Any season below the first is a special, which has no sure number.
        let key = "\(id)|\(imdb ?? "")|" + pairs.map { "\(Int($0.0)):\(Int($0.1))" }.joined(separator: "|") + (known ? "|a" : "")
        if let had = kept(key) { return had.entry }
        let task = asking[key] ?? Task {
            Self.eligible(id, e) ? await place(id, imdb, pairs, known: known) : await newest(id, e.episode, title)
        }
        asking[key] = task
        let found = await task.value
        asking[key] = nil
        if found.sure { keep(key, found.entry) }
        return found.entry
    }

    /// The names of an anime on Kitsu, for telling its sources from another show's.
    public func names(kitsu n: Int) async -> [String] {
        if let had = names[n] { return had }
        guard let a = (try? await get("https://kitsu.io/api/edge/anime/\(n)"))??["data"]?["attributes"]?.object else { return [] }
        var seen = Set<String>()
        let t = a.object("titles")
        let all = ([t?.content("en"), t?.content("en_us"), t?.content("en_jp"), t?.content("ja_jp"), a.content("canonicalTitle")] + (a.strings("abbreviatedTitles") ?? []))
            .compactMap { $0?.trimmed.nilIfEmpty }.filter { seen.insert($0.lowercased()).inserted }
        names[n] = all
        return all
    }

    /// The Kitsu entry of a title from any of the anime listings.
    public func kitsu(_ id: String) async -> Int? {
        let parts = id.split(separator: ":")
        guard parts.count > 1, let n = Int(parts[1]) else { return nil }
        if parts[0] == "kitsu" { return n }
        return try? await relation(parts[0] == "mal" ? "myanimelist" : String(parts[0]), n)
    }

    /// Where the show's IMDb page has an episode of an entry; no numbers for a film.
    public func imdb(kitsu n: Int, episode: Int?) async -> (id: String, at: SeasonEpisode?)? {
        guard let map = try? await mapping("kitsu_id=\(n)"), let id = map["mappings"]?["imdb_id"]?.text, id.hasPrefix("tt") else { return nil }
        guard let episode else { return (id, nil) }
        guard let e = map["episodes"]?["\(episode)"], let s = e["seasonNumber"]?.looseInt, let own = e["episodeNumber"]?.looseInt, s >= 0, own >= 1 else { return nil }
        return (id, SeasonEpisode(season: s, episode: own))
    }

    // MARK: Kept

    private func kept(_ key: String) -> (entry: String?, Void)? {
        guard let o = (try? JSON(parsing: store.string(Self.key) ?? "{}"))?[key], let at = o["t"]?.looseInt else { return nil }
        let entry = o["e"]?.string
        // A show just announced is entered days later: a miss isn't believed for long.
        return now() - at < (entry == nil ? 6 : 30 * 24) * Self.hour ? (entry, ()) : nil
    }

    private func keep(_ key: String, _ entry: String?) {
        var all = (try? JSON(parsing: store.string(Self.key) ?? "{}"))?.object ?? JSON.Object()
        var o: JSON.Object = ["t": JSON(now())]
        if let entry { o["e"] = .string(entry) }
        all[key] = .object(o)
        if all.count > 400 { all = JSON.Object(all.map { ($0.key, $0.value) }.sorted { $0.1["t"]?.looseInt ?? 0 > $1.1["t"]?.looseInt ?? 0 }.prefix(400).map { $0 }) }
        store.set(JSON.object(all).serialized, for: Self.key)
    }

    // MARK: Asking

    /// Nil: there is no such thing there.
    private func get(_ url: String, within seconds: Double = 8) async throws -> JSON? {
        let http = http
        return try await asked(within: seconds) {
            let r = try await http.send(HTTPRequest("GET", url))
            if r.status == 404 { return nil }
            guard r.ok else { throw HTTPStatus(status: r.status) }
            return r.json
        }
    }

    private func asked(within seconds: Double, _ ask: @escaping @Sendable () async throws -> JSON?) async throws -> JSON? {
        try await gate.run {
            try await withThrowingTaskGroup(of: JSON?.self) { group in
                group.addTask { try await ask() }
                group.addTask { try await Task.sleep(for: .seconds(seconds)); throw Unreachable() }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        }
    }

    private func mapping(_ query: String) async throws -> JSON? { try await get("https://api.ani.zip/mappings?\(query)", within: 4) }
    private func relation(_ source: String, _ n: Int, to: String = "kitsu") async throws -> Int? {
        let http = http
        return try await asked(within: 8) { try await Anime.arm(source, n, http).map { .object($0) } }?[to]?.looseInt
    }

    private func place(_ id: String, _ imdb: String?, _ pairs: [(Double, Double)], known: Bool) async -> Found {
        do {
            var kitsu: Int?, map: JSON?
            if SourceHistory.isAnimeListing(id) {
                let parts = id.split(separator: ":")
                kitsu = parts[0] == "kitsu" ? Int(parts[1]) : try await relation(parts[0] == "mal" ? "myanimelist" : String(parts[0]), Int(parts[1]) ?? 0)
            } else {
                map = try await mapping(id.hasPrefix("tt") ? "imdb_id=\(id.substringBefore(":"))" : "themoviedb_id=\(id.split(separator: ":").last ?? "")")
                if map == nil, let imdb, imdb.hasPrefix("tt"), !id.hasPrefix("tt") { map = try await mapping("imdb_id=\(imdb)") }
                let m = map?["mappings"]
                kitsu = m?["kitsu_id"]?.looseInt
                for (field, source) in [("anidb_id", "anidb"), ("anilist_id", "anilist"), ("mal_id", "myanimelist")] where kitsu == nil {
                    if let n = m?[field]?.looseInt { kitsu = try await relation(source, n) }
                }
                if kitsu == nil, known, let imdb = id.hasPrefix("tt") ? id : imdb, let a = await sharedShows()?.anidb(imdb: imdb.substringBefore(":")) { kitsu = try await relation("anidb", a) }
            }
            guard let kitsu else { return Found() }
            if map?["mappings"]?["kitsu_id"]?.looseInt != kitsu { map = try await mapping("kitsu_id=\(kitsu)") }
            if let n = Self.number(map, pairs) { return Found(entry: "kitsu:\(kitsu):\(n)") }
            return Found(entry: try await sibling(of: kitsu, map, pairs))
        } catch { return Found(sure: false) }
    }

    /// Seasons of one show are entries of their own: the one that has this season.
    private func sibling(of kitsu: Int, _ map: JSON?, _ pairs: [(Double, Double)]) async throws -> String? {
        let ids = map?["mappings"], season = Int(pairs[0].0)
        let places = [ids?["thetvdb_id"]?.text, ids?["imdb_id"]?.text].compactMap { $0?.nilIfEmpty }
        guard !places.isEmpty, let shows = await sharedShows() else { return nil }
        let mine = if let own = ids?["anidb_id"]?.looseInt { own } else { try await relation("kitsu", kitsu, to: "anidb") }
        for place in places {
            for anidb in shows.entries(of: place, season: season, but: mine).prefix(4) {
                guard let other = try await relation("anidb", anidb), other != kitsu else { continue }
                if let n = Self.number(try await mapping("kitsu_id=\(other)"), pairs) { return "kitsu:\(other):\(n)" }
            }
        }
        return nil
    }

    /// A season so new that nobody maps its episodes yet: the entry of the listing, or the one of just that name.
    private func newest(_ id: String, _ episode: Int, _ title: String) async -> Found {
        guard SourceHistory.isAnimeListing(id) else { return Found() }
        if let n = await kitsu(id) { return Found(entry: "kitsu:\(n):\(episode)") }
        let want = Self.plain(title)
        guard !want.isEmpty, let hits = try? await get("https://kitsu.io/api/edge/anime?filter%5Btext%5D=\(title.trimmed.queryEncoded)&page%5Blimit%5D=8&sort=-userCount") else { return Found(sure: false) }
        let same = (hits["data"]?.array ?? []).filter {
            let a = $0["attributes"]
            return Self.plain(a?["titles"]?["en"]?.string?.trimmed.nilIfEmpty ?? a?["canonicalTitle"]?.string ?? "") == want
        }
        let best = same.first { $0["attributes"]?["subtype"]?.string == "TV" } ?? same.first
        return Found(entry: best?["id"]?.looseInt.map { "kitsu:\($0):\(episode)" })
    }

    static func plain(_ s: String) -> String {
        s.folding(options: .diacriticInsensitive, locale: nil).lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: " ")
    }

    /// The episode's number in the entry, whose keys are just that (`findAnimeEntryNumber`).
    static func number(_ map: JSON?, _ pairs: [(Double, Double)]) -> Int? {
        guard let episodes = map?["episodes"]?.object, !episodes.isEmpty else { return nil }
        func own(_ key: String, _ e: JSON) -> Int? { Int(key).flatMap { $0 > 0 ? $0 : nil } ?? e["absoluteEpisodeNumber"]?.int.flatMap { $0 > 0 ? $0 : nil } }
        for (season, n) in pairs {
            let there = episodes.filter { $0.value["seasonNumber"]?.double == season }
            if let hit = there.first(where: { $0.value["episodeNumber"]?.double == n }) { return own(hit.key, hit.value) }
            // It has the season and not the episode: never a guess.
            if !there.isEmpty { return nil }
        }
        guard episodes.allSatisfy({ $0.value["seasonNumber"]?.double == nil && $0.value["episodeNumber"]?.double == nil }) else { return nil }
        for (season, n) in pairs where season == 1 {
            if let hit = episodes.first(where: { Double($0.key) == n || $0.value["absoluteEpisodeNumber"]?.double == n }) { return own(hit.key, hit.value) }
        }
        return nil
    }

    // MARK: Shows that several entries share

    /// anime-lists' file, a week old at most. It is long, so only what is asked of it is kept.
    private func sharedShows() async -> SharedShows? {
        let file = folder?.appending(path: "shared-anime.json"), week = 7 * 24 * Self.hour
        if shared == nil, let file, let data = try? Data(contentsOf: file) { shared = SharedShows(data) }
        if let s = shared, now() - s.at < week { return s }
        guard now() >= retryAfter else { return shared }
        retryAfter = now() + 60_000
        let http = http
        var q = HTTPRequest("GET", "https://raw.githubusercontent.com/Anime-Lists/anime-lists/master/anime-list-master.xml")
        q.patience = 15
        guard let r = try? await http.send(q), r.ok else { return shared }
        let at = now(), text = r.text
        let read = await Task.detached { SharedShows(xml: text, at: at) }.value
        guard !read.isEmpty else { return shared }
        shared = read
        if let file, let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? read.data.write(to: file, options: .atomic)
        }
        return read
    }
}

/// Which entries of AniDB are a season of which show on TheTVDB and IMDb.
struct SharedShows: Sendable {
    var at = 0
    /// By the show's number at either: pairs of entry and season.
    private var seasons: [String: [[Int]]] = [:]
    private var byImdb: [String: Int] = [:]

    var isEmpty: Bool { seasons.isEmpty }

    init(xml: String, at: Int) {
        self.at = at
        for tag in xml.matches(of: /<anime\b([^>]*)>/) {
            let line = tag.output.1
            guard let anidb = line.firstMatch(of: /\banidbid="(\d+)"/).flatMap({ Int($0.output.1) }) else { continue }
            let tvdb = line.firstMatch(of: /\btvdbid="(\d+)"/).map { String($0.output.1) }, imdb = line.firstMatch(of: /\bimdbid="(tt\d+)"/).map { String($0.output.1) }
            if let imdb, byImdb[imdb].map({ $0 > anidb }) ?? true { byImdb[imdb] = anidb }
            guard let season = (line.firstMatch(of: /\bdefaulttvdbseason="(\d+)"/) ?? line.firstMatch(of: /\btmdbseason="(\d+)"/)).flatMap({ Int($0.output.1) }) else { continue }
            for show in [tvdb, imdb].compactMap({ $0 }) { seasons[show, default: []].append([anidb, season]) }
        }
    }

    init?(_ data: Data) {
        guard let o = try? JSON(parsing: data), let at = o["t"]?.int, let s = o["s"]?.object else { return nil }
        self.at = at
        for (k, v) in s { seasons[k] = (v.array ?? []).map { ($0.array ?? []).compactMap(\.int) }.filter { $0.count == 2 } }
        for (k, v) in o["i"]?.object ?? JSON.Object() { byImdb[k] = v.int }
    }

    var data: Data {
        let s = JSON.Object(seasons.map { ($0, .array($1.map { .array($0.map { JSON($0) }) })) }), i = JSON.Object(byImdb.map { ($0, JSON($1)) })
        return JSON.object(["t": JSON(at), "s": .object(s), "i": .object(i)]).data
    }

    func anidb(imdb: String) -> Int? { byImdb[imdb] }

    func entries(of show: String, season: Int, but mine: Int?) -> [Int] {
        var seen = Set<Int>()
        return (seasons[show] ?? []).filter { $0[1] == season && $0[0] != mine }.map { $0[0] }.filter { seen.insert($0).inserted }
    }
}
