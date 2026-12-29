import Foundation

/// What a provider is asked for (SubSearchQuery in subtitles/types.ts).
public struct SubtitleQuery: Hashable, Sendable {
    public var type: String
    public var imdb: String?
    public var tmdb: String?
    /// The id the viewer opened, and the others the title is known by.
    public var id: String?
    public var ids: [String]
    public var title: String?
    public var year: Int?
    public var season: Int?
    public var episode: Int?
    public var langs: [String]
    public var hash: String?
    public var size: Int64?
    public var file: String?

    public init(type: String, imdb: String? = nil, tmdb: String? = nil, id: String? = nil, ids: [String] = [], title: String? = nil, year: Int? = nil,
                season: Int? = nil, episode: Int? = nil, langs: [String] = [], hash: String? = nil, size: Int64? = nil, file: String? = nil) {
        self.type = episode != nil ? "series" : type == "movie" ? "movie" : "series"
        self.imdb = imdb; self.tmdb = tmdb; self.id = id; self.ids = ids; self.title = title; self.year = year
        self.season = season; self.episode = episode; self.langs = langs; self.hash = hash; self.size = size; self.file = file
    }

    /// The providers that go by IMDb need its numbers for the episode, which an anime's own entry
    /// may count otherwise (subtitleProviderQuery). Two that disagree change nothing.
    var byImdb: SubtitleQuery {
        guard episode != nil else { return self }
        let own = imdb.map { $0.contains(/^\d+$/) ? "tt" + $0 : $0 }
        let mapped = Set((ids + [id ?? ""]).filter { $0.contains(/^tt\d+:\d+:\d+$/) }).filter { m in own.map { m.substringBefore(":") == $0 } ?? true }
        guard mapped.count == 1, let p = mapped.first?.split(on: ":") else { return self }
        var q = self
        q.imdb = p[0]; q.season = Int(p[1]); q.episode = Int(p[2])
        return q
    }

    var isSeries: Bool { type == "series" || (season != nil && episode != nil) }
    var wanted: [String] { langs.map(SubLang.normalize).filter { !$0.isEmpty } }
    var tt: String? { SubtitleProviders.tt(imdb) }
}

/// The sources built into the released app besides OpenSubtitles and the add-ons: Wyzie, and with
/// their keys SubDL and SubSource, which bring Podnapisi and Gestdown along
/// (subtitles/providers, autosync/sub-source-*.ts).
struct SubtitleProviders: Sendable {
    let http: any SubtitleHTTP
    let keys: SubtitleKeys
    let memory: SubtitleProviderMemory

    typealias Item = OnlineSubtitle

    // MARK: Pieces

    static func tt(_ raw: String?) -> String? {
        let digits = (raw ?? "").filter { $0.isASCII && $0.isNumber }
        return digits.isEmpty ? nil : "tt" + String(repeating: "0", count: max(0, 7 - digits.count)) + digits
    }

    /// `URLSearchParams.toString()`.
    static func params(_ pairs: [(String, String)]) -> String {
        func e(_ s: String) -> String {
            s.utf8.map { b in
                switch b {
                case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2A, 0x2D, 0x2E, 0x5F: String(UnicodeScalar(b))
                case 0x20: "+"
                default: String(format: "%%%02X", b)
                }
            }.joined()
        }
        return pairs.map { "\(e($0))=\(e($1))" }.joined(separator: "&")
    }

    /// `encodeURIComponent`.
    static func component(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")) ?? s
    }

    static func text(_ v: JSON?) -> String? {
        switch v {
        case .string(let s): JS.trim(s).isEmpty ? nil : JS.trim(s)
        case .number: v?.looseDouble.map(JS.string)
        default: nil
        }
    }

    static func number(_ v: JSON?) -> Double? {
        switch v {
        case .number: v?.looseDouble
        case .string(let s): JS.trim(s).isEmpty ? (s.isEmpty ? nil : 0) : Double(JS.trim(s)).flatMap { $0.isFinite ? $0 : nil }
        case .bool(let b): b ? 1 : 0
        default: nil
        }
    }

    static func yes(_ v: JSON?) -> Bool {
        switch v { case .bool(let b): b; case .number: v?.looseDouble == 1; case .string(let s): s == "1" || s == "true"; default: false }
    }

    private static let hints: [(JSRegex, String)] = [
        (JSRegex(#"\bzip\b"#), "zip"), (JSRegex(#"\b(?:vtt|webvtt)\b"#), "vtt"), (JSRegex(#"\bass\b"#), "ass"), (JSRegex(#"\bssa\b"#), "ssa"),
        (JSRegex(#"\b(?:srt|subrip)\b"#), "srt"), (JSRegex(#"\bsub\b"#), "sub"),
    ]
    static func format(_ url: String, _ hint: String?) -> String? {
        let h = JS.lowercased(JS.trim(hint ?? ""))
        if let f = hints.first(where: { $0.0.test(h) }) { return f.1 }
        let ext = SubtitleArchive.ext(url)
        return ["zip", "vtt", "ass", "ssa", "srt", "sub"].contains(ext) ? ext : nil
    }

    private func ask(_ url: String, _ who: Item.Source?, json: Bool = true) async -> SubtitleAnswer? {
        let accept = json ? "application/json" : "application/xml"
        guard let r = try? await http.get(keys.signed(url, headers: ["User-Agent": "Harbor", "Accept": accept]), timeout: 12, limit: 8 << 20, local: false) else { return nil }
        if r.status == 429, let who { await memory.pause(who, for: who == .subdl || who == .subsource ? r.pause() : 30) }
        return r.ok ? r : nil
    }

    // MARK: Wyzie

    func wyzie(_ q: SubtitleQuery) async -> [Item] {
        var p: [(String, String)] = []
        if let i = q.imdb, !i.isEmpty { p.append(("id", i.hasPrefix("tt") ? i : "tt" + i)) } else if let t = q.tmdb, !t.isEmpty { p.append(("id", t)) }
        else if let t = q.title, !t.isEmpty { p.append(("query", t)) } else { return [] }
        if let s = q.season { p.append(("season", "\(s)")) }
        if let e = q.episode { p.append(("episode", "\(e)")) }
        p.append(("source", "all"))
        if !q.langs.isEmpty { p.append(("language", q.langs.map(SubLang.normalize).joined(separator: ","))) }
        guard let rows = await ask("https://sub.wyzie.io/search?" + Self.params(p), nil)?.json?.array else { return [] }
        return rows.compactMap(\.object).compactMap { r in
            guard let url = r["url"]?.string, !url.isEmpty else { return nil }
            let lang = r["language"]?.string, name = r["display"]?.string
            var s = Item(id: "wyzie:\(Self.text(r["id"]) ?? url)", url: url, lang: SubLang.normalize(!SubLang.isKnown(lang) && SubLang.isKnown(name) ? name : lang), source: .wyzie)
            s.langName = name
            s.title = r["release"]?.string
            s.release = s.title
            s.format = r["format"]?.string.flatMap { $0.isEmpty ? nil : $0.lowercased() }
            s.encoding = r["encoding"]?.string
            s.fps = r["fps"]?.looseDouble
            s.hearingImpaired = r["isHearingImpaired"]?.bool == true || r["hi"]?.bool == true
            s.downloads = r["downloads"]?.looseDouble
            s.author = r["author"]?.string ?? r["uploader"]?.string
            return s
        }
    }

    // MARK: Podnapisi

    private static let podnapisi = "https://www.podnapisi.net"

    func podnapisi(_ q: SubtitleQuery) async -> [Item]? {
        if let h = q.hash, !h.isEmpty, let r = await ask("\(Self.podnapisi)/subtitles/search/old?sMH=\(Self.component(h))&sXML=1", .podnapisi, json: false) {
            let rows = SubtitleXML.rows(r.body)
            if !rows.isEmpty { return rows.map { podnapisi($0, q) } }
        }
        guard let title = q.title, !title.isEmpty else { return [] }
        var p = [("keywords", title), ("movie_type", q.isSeries ? "tv-series" : "movie")]
        if let y = q.year, y != 0 { p.append(("year", "\(y)")) }
        if let s = q.season { p.append(("seasons", "\(s)")) }
        if let e = q.episode { p.append(("episodes", "\(e)")) }
        p += q.wanted.map { ("language", $0) }
        guard let r = await ask("\(Self.podnapisi)/subtitles/search/advanced?" + Self.params(p), .podnapisi) else { return nil }
        let want = Set(q.wanted)
        return (r.json?.object?["data"]?.array ?? []).compactMap(\.object).map { o in
            let lang = SubLang.normalize(o["language"]?.string)
            let release = o["releases"]?.array?.first?.string
            let path = o["download"]?.string ?? o["url"]?.string.map { $0 + "/download" }
            var s = Item(id: "podnapisi:\(Self.text(o["id"]) ?? "\(lang):\(release ?? "")")",
                         url: path.map { Self.podnapisi + ($0.hasPrefix("/") ? $0 : "/" + $0) } ?? "", lang: lang, source: .podnapisi)
            s.langName = SubLang.name(lang)
            s.release = release
            s.fps = o["fps"]?.looseDouble
            s.hearingImpaired = o["hearing_impaired"]?.bool == true ? true : nil
            s.foreignOnly = o["foreign"]?.bool == true ? true : nil
            s.langConfirmed = want.isEmpty || want.contains(lang) ? true : nil
            return s
        }
    }

    private func podnapisi(_ o: [String: String], _ q: SubtitleQuery) -> Item {
        let pid = o["pid"] ?? o["id"], lang = SubLang.normalize(o["language"] ?? o["languageId"]), flags = (o["flags"] ?? "").lowercased()
        var s = Item(id: "podnapisi:\(pid ?? "\(lang):\(o["release"] ?? "")")", url: pid.map { "\(Self.podnapisi)/subtitles/\($0)/download" } ?? "", lang: lang, source: .podnapisi)
        s.langName = SubLang.name(lang)
        s.release = o["release"]
        s.fps = o["fps"].flatMap { Double($0) }.flatMap { $0 == 0 ? nil : $0 }
        s.downloads = o["downloads"].flatMap { Double($0) }.flatMap { $0 == 0 ? nil : $0 }
        s.hearingImpaired = flags.contains("h") ? true : nil
        s.foreignOnly = flags.contains("f") ? true : nil
        s.langConfirmed = q.wanted.isEmpty || q.wanted.contains(lang) ? true : nil
        s.exactFile = true
        return s
    }

    // MARK: Gestdown

    func gestdown(_ q: SubtitleQuery) async -> [Item]? {
        let base = "https://api.gestdown.info"
        guard let season = q.season, let episode = q.episode, let title = q.title, !title.isEmpty else { return [] }
        guard let found = await ask("\(base)/shows/search/\(Self.component(title))", nil)?.json?.object,
              let show = found["id"]?.string ?? found["shows"]?.array?.first?.object?["id"]?.string, !show.isEmpty else { return [] }
        var out: [Item] = []
        for code in q.wanted.isEmpty ? ["en"] : q.wanted {
            guard let r = try? await http.get(HTTPRequest("GET", "\(base)/subtitles/get/\(show)/\(season)/\(episode)/\(Self.component(code))",
                                                          headers: ["User-Agent": "Harbor", "Accept": "application/json"]), timeout: 12, limit: 8 << 20, local: false) else { continue }
            if r.status == 423 { return nil }
            if r.status == 429 { await memory.pause(.gestdown, for: 30); return nil }
            guard r.ok else { continue }
            for o in (r.json?.object?["matchingSubtitles"]?.array ?? []).compactMap(\.object) {
                guard o["completed"]?.bool == true, let path = o["downloadUri"]?.string, !path.isEmpty else { continue }
                let lang = SubLang.normalize(o["language"]?.string ?? code)
                var s = Item(id: "gestdown:\(o["subtitleId"]?.string ?? path)", url: base + path, lang: lang, source: .gestdown)
                s.langName = SubLang.name(lang)
                s.release = o["version"]?.string
                s.format = "srt"
                s.hearingImpaired = o["hearingImpaired"]?.bool == true ? true : nil
                s.fromTrusted = true
                s.langConfirmed = true
                s.episodeConfirmed = true
                out.append(s)
            }
        }
        return out
    }

    // MARK: SubDL

    static func subdlAddress(_ q: SubtitleQuery) -> String? {
        var p = [("subs_per_page", "30"), ("comment", "1"), ("releases", "1"), ("hi", "1"), ("unpack", "1"), ("client", "stremio")]
        let file = q.file.map(JS.trim).flatMap { $0.isEmpty ? nil : $0 }
        if let file { p.append(("file_name", file)) }
        if let tt = q.tt { p.append(("imdb_id", tt)) } else if let t = q.tmdb, !t.isEmpty { p.append(("tmdb_id", t)) }
        else if let t = q.title, !t.isEmpty { p.append(("film_name", t)) } else if file == nil { return nil }
        p.append(("type", q.isSeries ? "tv" : "movie"))
        let langs = q.wanted.map { (["pt-br": "BR", "es-419": "ES", "zh": "ZH"][$0] ?? SubLang.base($0)).uppercased() }
        if !langs.isEmpty { p.append(("languages", langs.joined(separator: ","))) }
        if let s = q.season { p.append(("season_number", "\(s)")) }
        if let e = q.episode { p.append(("episode_number", "\(e)")) }
        if let y = q.year { p.append(("year", "\(y)")) }
        return "https://api.subdl.com/api/v1/subtitles?" + params(p)
    }

    func subdl(_ q: SubtitleQuery) async -> [Item]? {
        guard keys.subdl != nil else { return nil }
        guard let url = Self.subdlAddress(q) else { return [] }
        guard let o = await ask(url, .subdl)?.json?.object else { return nil }
        if o["status"]?.bool == false { return o["error"].map { $0.isNull || $0.string == "" } ?? true ? [] : nil }
        let first = o["results"]?.array?.first?.object
        let sameTitle = q.tt.map { Self.tt(Self.text(first?["imdb_id"])) == $0 } ?? q.tmdb.map { !$0.isEmpty && Self.text(first?["tmdb_id"]) == $0 } ?? false
        var out: [Item] = []
        for row in (o["subtitles"]?.array ?? []).compactMap(\.object) {
            let files = (row["unpack_files"]?.array ?? []).compactMap(\.object).filter { f in
                guard let e = q.episode else { return true }
                guard Self.number(f["episode"]) ?? Self.number(row["episode"]) == Double(e) else { return false }
                return q.season == nil || Self.number(f["season"]) ?? Self.number(row["season"]) == Double(q.season!)
            }
            if files.isEmpty { subdl(row, nil, q, sameTitle).map { out.append($0) } } else { out += files.compactMap { subdl(row, $0, q, sameTitle) } }
        }
        return out
    }

    private static func resolve(_ raw: String?, _ base: String) -> String? {
        guard let raw, let u = URL(string: raw, relativeTo: URL(string: base))?.absoluteURL, ["http", "https"].contains(u.scheme?.lowercased()) else { return nil }
        return u.absoluteString
    }

    private static func match(_ o: JSON.Object?) -> Item.Match? {
        guard let o else { return nil }
        let raw = number(o["match_score"] ?? o["matchScore"])
        let sure = text(o["match_confidence"] ?? o["confidence"]).flatMap { Item.Match.Sure(rawValue: $0.lowercased()) }
        let type = text(o["match_type"] ?? o["matchType"])?.lowercased()
        let by = type.flatMap { ["hash", "filename", "id", "episode", "title", "release"].contains($0) ? [$0] : nil }
        let why = o["match_reasons"] ?? o["reasons"]
        let reasons = why?.array.map { $0.compactMap(text) } ?? text(why).map { [$0] }
        let degraded = o["degraded"]?.bool
        guard raw != nil || sure != nil || by != nil || reasons != nil || degraded != nil else { return nil }
        return .init(score: raw.map { $0 > 1 ? $0 / 100 : $0 }, sure: sure, by: by, reasons: reasons, degraded: degraded)
    }

    private static func rating(_ v: JSON?, explicit: Bool) -> Item.Rating? {
        if explicit, case .number = v { return .init(score: v?.looseDouble) }
        guard let o = v?.object else { return nil }
        let good = number(o["good"]), bad = number(o["bad"])
        let total = number(o["total"]) ?? (good != nil || bad != nil ? (good ?? 0) + (bad ?? 0) : nil)
        let score = (explicit ? number(o["score"]) : nil) ?? (total != nil && total != 0 && good != nil ? good! / total! : nil)
        return score == nil && good == nil && bad == nil && total == nil ? nil : .init(score: score, good: good, bad: bad, total: total)
    }

    private func subdl(_ row: JSON.Object, _ file: JSON.Object?, _ q: SubtitleQuery, _ sameTitle: Bool) -> Item? {
        typealias P = SubtitleProviders
        let raw = P.text(file?["url"]) ?? P.text(row["url"])
        guard let url = P.resolve(raw, "https://dl.subdl.com/") else { return nil }
        let lang = SubLang.normalize(P.text(file?["language"]) ?? P.text(file?["lang"]) ?? P.text(row["language"]) ?? P.text(row["lang"]))
        let season = P.number(file?["season"]) ?? P.number(row["season"]), episode = P.number(file?["episode"]) ?? P.number(row["episode"])
        let format = P.format(url, P.text(file?["format"]) ?? P.text(row["format"]))
        let name = P.text(file?["name"]) ?? P.text(row["name"])
        let kind = P.text(row["production_type"]).map { ["0": "standard", "1": "translation", "2": "original", "3": "machine-translated"][$0] ?? $0 }
        let sameEpisode = q.episode != nil && episode == Double(q.episode!) && (q.season == nil || season == Double(q.season!))
        let id = P.text(file?["file_n_id"]) ?? P.text(file?["md5"]) ?? P.text(row["n_id"]) ?? raw ?? name ?? "\(lang):\(JS.string(season ?? 0)):\(JS.string(episode ?? 0))"

        var s = Item(id: "subdl:\(id)", url: url, lang: lang, source: .subdl)
        s.langName = SubLang.name(lang)
        s.format = format == "zip" ? nil : format
        s.release = P.text(file?["release_name"]) ?? P.text(file?["name"]) ?? P.text(row["release_name"])
            ?? (row["releases"]?.array?.compactMap(P.text)).flatMap { $0.isEmpty ? nil : $0.joined(separator: " ") } ?? P.text(row["name"])
        s.hearingImpaired = P.yes(file?["hi"].flatMap { $0.isNull ? nil : $0 } ?? row["hi"]) ? true : nil
        s.forced = P.yes(file?["forced"].flatMap { $0.isNull ? nil : $0 } ?? row["forced"]) ? true : nil
        s.machineTranslated = P.yes(row["machine_translated"]) || kind == "machine-translated" ? true : nil
        s.fps = P.number(row["fps"]) ?? P.number(row["framerate"]).flatMap { [2: 23.976, 6: 23.98, 5: 24, 3: 25, 4: 29.97, 7: 30][$0] }
        s.downloads = P.number(row["downloads"]).flatMap { $0 == 0 ? nil : $0 }
        s.fromTrusted = P.yes(row["trusted"]) ? true : nil
        s.langConfirmed = q.wanted.isEmpty || q.wanted.contains(lang) ? true : nil
        s.episodeConfirmed = sameEpisode ? true : nil
        s.idConfirmed = sameTitle ? true : nil
        s.author = P.text(row["author"]) ?? P.text(row["uploader"])
        s.uploadedAt = P.text(row["uploaded_at"]) ?? P.text(row["created_at"])
        s.rating = P.rating(row["rating"], explicit: true)
        s.productionType = kind
        s.releaseType = P.text(row["quality"])
        s.archive = file == nil && (format == "zip" || P.yes(row["full_season"])) ? true : nil
        s.rawFilename = name
        s.fileSize = P.number(file?["size"]) ?? P.number(row["size"])
        s.checksum = P.text(file?["md5"]) ?? P.text(row["md5"])
        s.season = season
        s.episode = episode

        let said = P.match(file ?? row) ?? P.match(row)
        var by = said?.by ?? [], reasons = said?.reasons ?? []
        if sameTitle, !by.contains("id") { by.append("id"); reasons.append("SubDL returned the requested provider ID") }
        if sameEpisode, !by.contains("episode") { by.append("episode"); reasons.append("SubDL unpack metadata matched the requested episode") }
        if said != nil || !by.isEmpty {
            s.match = .init(score: said?.score ?? (sameTitle ? sameEpisode ? 0.85 : 0.7 : 0.6), sure: said?.sure ?? (sameTitle ? sameEpisode ? .high : .medium : .low),
                            by: by, reasons: reasons, degraded: said?.degraded)
        }
        return s
    }

    // MARK: SubSource

    private static let subsource = "https://api.subsource.net/api/v1"
    private static let nonWords = JSRegex(#"[^\p{L}\p{N}]+"#, "gu"), video = JSRegex(#"\.(?:mkv|mp4|m4v|avi|mov|ts|m2ts|webm)$"#, "i")

    static func subsourceTitles(_ q: SubtitleQuery) -> String? {
        var p: [(String, String)]
        if let tt = q.tt { p = [("searchType", "imdb"), ("imdb", tt)] } else if let t = q.title.map(JS.trim), !t.isEmpty { p = [("searchType", "text"), ("q", t)] } else { return nil }
        p.append(("type", q.isSeries ? "series" : "movie"))
        if let y = q.year { p.append(("year", "\(y)")) }
        if let s = q.season { p.append(("season", "\(s)")) }
        return "\(subsource)/movies/search?" + params(p)
    }

    static func subsourceSubtitles(_ movie: String, _ lang: String?, release: String?) -> String {
        var p = [("movieId", movie), ("limit", "100"), ("sort", "rating")]
        if let lang {
            p.append(("language", ["fa": "farsi_persian", "pt-br": "brazilian_portuguese", "es-419": "spanish_latin_america"][lang]
                    ?? SubLang.name(lang).lowercased().split(whereSeparator: \.isWhitespace).joined(separator: "_")))
        }
        if let release { p.append(("releaseInfo", release)) }
        return "\(subsource)/subtitles?" + params(p)
    }

    /// A film's file name, as SubSource's releases are written.
    static func release(_ file: String?) -> String? {
        let raw = JS.trim(file ?? "").split(maxSplits: 1, omittingEmptySubsequences: false) { $0 == "?" || $0 == "#" }.first.map(String.init) ?? ""
        let name = raw.split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? ""
        let out = JS.trim(video.replacingFirst(in: name, with: ""))
        return out.isEmpty ? nil : out
    }

    private func subsourceRows(_ url: String) async -> [JSON.Object]? {
        guard let o = await ask(url, .subsource)?.json?.object, o["success"]?.bool != false else { return nil }
        return (o["data"]?.array ?? []).compactMap(\.object)
    }

    private static func pick(_ q: SubtitleQuery, _ rows: [JSON.Object]) -> JSON.Object? {
        let some = rows.filter { r in
            guard let t = text(r["type"])?.lowercased() else { return true }
            return q.isSeries ? ["series", "tv", "tvseries", "show"].contains(t) : t == "movie"
        }
        if let want = q.tt { return some.first { tt(text($0["imdbId"])) == want } }
        if let want = q.tmdb, !want.isEmpty { return some.first { text($0["tmdbId"]) == want } }
        func plain(_ s: String?) -> String { JS.trim(nonWords.replacingAll(in: JS.lowercased(s ?? ""), with: " ")) }
        let want = plain(q.title)
        guard !want.isEmpty else { return nil }
        let scored = some.compactMap { r -> (JSON.Object, Int, Double)? in
            let score = plain(text(r["title"])) == want ? 2 : plain(text(r["alternateTitle"])) == want ? 1 : 0
            guard score > 0, q.year == nil || number(r["releaseYear"]) == Double(q.year!), q.season == nil || number(r["season"]) == Double(q.season!) else { return nil }
            return (r, score, number(r["movieId"]) ?? .greatestFiniteMagnitude)
        }
        return scored.min { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }?.0
    }

    func subsource(_ q: SubtitleQuery) async -> [Item]? {
        guard keys.subsource != nil else { return nil }
        guard let url = Self.subsourceTitles(q) else { return [] }
        guard let titles = await subsourceRows(url) else { return nil }
        guard let movie = Self.pick(q, titles), let id = Self.text(movie["movieId"]) else { return [] }
        let release = Self.release(q.file)
        var asks: [(url: String, exact: Bool)] = []
        for lang in q.wanted.isEmpty ? [nil] : q.wanted.map(Optional.some) {
            if let release { asks.append((Self.subsourceSubtitles(id, lang, release: release), true)) }
            asks.append((Self.subsourceSubtitles(id, lang, release: nil), false))
        }
        let answers = await withTaskGroup(of: (Int, [JSON.Object]?).self) { group in
            for (i, a) in asks.enumerated() { group.addTask { (i, await subsourceRows(a.url)) } }
            return await group.reduce(into: [Int: [JSON.Object]]()) { $0[$1.0] = $1.1 }
        }
        guard !answers.isEmpty else { return nil }
        var out: [Item] = [], seen = Set<String>()
        for (i, a) in asks.enumerated() {
            for row in answers[i] ?? [] {
                if let s = subsource(row, movie, q, exact: a.exact), seen.insert("\(s.id)|\(s.lang)").inserted { out.append(s) }
            }
        }
        return out
    }

    private func subsource(_ row: JSON.Object, _ movie: JSON.Object, _ q: SubtitleQuery, exact: Bool) -> Item? {
        typealias P = SubtitleProviders
        guard let id = P.text(row["subtitleId"]) else { return nil }
        let lang = SubLang.normalize(P.text(row["language"])), kind = P.text(row["productionType"]), k = kind?.lowercased() ?? ""
        let same = q.tt.map { P.tt(P.text(movie["imdbId"])) == $0 } ?? q.tmdb.map { !$0.isEmpty && P.text(movie["tmdbId"]) == $0 } ?? false
        var s = Item(id: "subsource:\(id)", url: "\(P.subsource)/subtitles/\(P.component(id))/download", lang: lang, source: .subsource)
        s.langName = SubLang.name(lang)
        s.release = row["releaseInfo"]?.array.map { $0.compactMap(P.text) }.map { $0.isEmpty ? nil : $0.joined(separator: " ") } ?? P.text(row["releaseInfo"])
        s.hearingImpaired = P.yes(row["hearingImpaired"]) ? true : nil
        s.forced = k == "forced" ? true : nil
        s.foreignOnly = P.yes(row["foreignParts"]) || k == "forced" ? true : nil
        s.machineTranslated = k.contains("machine") || k.contains(/\bai\b/) ? true : nil
        s.fps = P.number(row["framerate"])
        s.downloads = P.number(row["downloads"]).flatMap { $0 == 0 ? nil : $0 }
        s.fromTrusted = k == "retail" ? true : nil
        s.langConfirmed = q.wanted.isEmpty || q.wanted.contains(lang) ? true : nil
        s.idConfirmed = same ? true : nil
        let names = (row["contributors"]?.array ?? []).compactMap { P.text($0.object?["displayname"]) }
        s.author = names.isEmpty ? P.text(row["uploaderId"]) : names.joined(separator: ", ")
        s.uploadedAt = P.text(row["createdAt"])
        s.rating = P.rating(row["rating"], explicit: false)
        s.productionType = kind
        s.releaseType = P.text(row["releaseType"])
        s.archive = true
        s.fileSize = P.number(row["size"])
        s.season = P.number(movie["season"]) ?? q.season.map(Double.init)
        s.needsKey = true
        s.match = .init(score: exact ? 0.95 : same ? 0.8 : 0.6, sure: exact ? .high : same ? .medium : .low, by: [same ? "id" : "title"] + (exact ? ["release"] : []),
                        reasons: [same ? "SubSource matched the requested provider ID" : "SubSource matched the title search"] + (exact ? ["SubSource matched its exact release-info filter"] : []))
        return s
    }
}

/// Podnapisi's answer to a search by file, which it only gives as XML.
private final class SubtitleXML: NSObject, XMLParserDelegate {
    private var rows: [[String: String]] = [], row: [String: String]?, text = ""

    static func rows(_ data: Data) -> [[String: String]] {
        let p = XMLParser(data: data), d = SubtitleXML()
        p.shouldResolveExternalEntities = false
        p.delegate = d
        return p.parse() ? d.rows : []
    }

    func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "subtitle" { row = [:] }
        text = ""
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "subtitle" { row.map { rows.append($0) }; row = nil } else if row != nil, row![name] == nil, !text.trimmed.isEmpty { row![name] = text.trimmed }
        text = ""
    }
}
