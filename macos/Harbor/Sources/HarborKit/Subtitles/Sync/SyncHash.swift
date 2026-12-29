import Foundation

/// The film's very file, known to OpenSubtitles by its hash: a subtitle made for it needs no moving
/// (autosync/opensubtitles.ts). Takes the viewer's own key.
public struct SyncHash: Sendable {
    struct Row: Equatable {
        var file: Int
        var lang: String
        var downloads: Double
        var exact, trusted, byMachine, hearingImpaired: Bool
        var imdb: String?

        init?(_ j: JSON) {
            guard let a = j.object?["attributes"]?.object, let f = (a["files"]?.array ?? []).lazy.compactMap({ $0.object?["file_id"]?.looseDouble }).first(where: { $0 > 0 }) else { return nil }
            file = Int(f)
            lang = JS.lowercased(a["language"]?.text ?? "")
            downloads = a["download_count"]?.looseDouble ?? 0
            exact = a["moviehash_match"]?.bool == true; trusted = a["from_trusted"]?.bool == true
            byMachine = a["ai_translated"]?.bool == true || a["machine_translated"]?.bool == true
            hearingImpaired = a["hearing_impaired"]?.bool == true
            imdb = SyncHash.tt(a["feature_details"]?.object?["imdb_id"]?.text)
        }

        var rank: Double { downloads + (trusted ? 100_000 : 0) - (byMachine ? 50_000 : 0) - (hearingImpaired ? 5 : 0) }
    }

    /// Answers and pauses, shared by every film opened.
    public actor Memory {
        private var kept: [String: (until: Date, rows: [Row])] = [:]
        private var pausedUntil = Date.distantPast
        public init() {}
        func get(_ k: String) -> [Row]? { kept[k].flatMap { $0.until > .now ? $0.rows : nil } }
        func put(_ k: String, _ rows: [Row]) { kept[k] = (.now + (rows.isEmpty ? 6 : 720) * 3600, rows) }
        func pause(_ seconds: Double) { pausedUntil = .now + max(1, seconds) }
        var isPaused: Bool { pausedUntil > .now }
    }

    private static let api = "https://api.opensubtitles.com/api/v1"
    let key: String
    let http: any SubtitleHTTP
    let memory: Memory

    public init(key: String, http: any SubtitleHTTP, memory: Memory) { self.key = key; self.http = http; self.memory = memory }

    static func tt(_ raw: String?) -> String? {
        let d = (raw ?? "").filter { $0.isASCII && $0.isNumber }
        return d.isEmpty ? nil : "tt" + String(repeating: "0", count: max(0, 7 - d.count)) + d
    }

    /// The one that is surely right, or none.
    static func pick(_ rows: [Row], langs: [String], imdb: String?) -> Row? {
        let want = Set(langs.map { SubLang.normalize($0) }.filter { !$0.isEmpty }), id = tt(imdb)
        let top = rows.filter { $0.exact && (want.isEmpty || want.contains(SubLang.normalize($0.lang))) && (id == nil || $0.imdb == nil || $0.imdb == id) }
            .stableSorted({ -$0.rank }).first
        return top.flatMap { ($0.trusted || $0.downloads >= 50) && !$0.byMachine ? $0 : nil }
    }

    func look(_ film: SyncRequest, hash: String) async -> SyncHashHit? {
        let langs = film.languages.map { SubLang.normalize($0) }.filter { !$0.isEmpty }, k = "\(hash)|\(langs.sorted().joined(separator: ","))"
        var rows = await memory.get(k)
        if rows == nil, await !memory.isPaused {
            let q = langs.isEmpty ? "" : "&languages=" + langs.joined(separator: "%2C")
            guard let r = try? await http.get(HTTPRequest("GET", "\(Self.api)/subtitles?moviehash=\(hash)\(q)", headers: headers), timeout: 8, limit: 8 << 20, local: false) else { return nil }
            if r.status == 429 { await memory.pause(r.headers.first { $0.key.lowercased() == "retry-after" }.flatMap { Double($0.value) } ?? 5); return nil }
            guard r.ok, let data = r.json?.object?["data"]?.array else { return nil }
            rows = data.compactMap(Row.init)
            await memory.put(k, rows!)
        }
        guard let row = Self.pick(rows ?? [], langs: film.languages, imdb: film.imdb) else { return nil }
        return SyncHashHit(raw: row.trusted ? 1 : min(1, row.downloads / 200), swap: SyncSwap(url: "os:file:\(row.file)", format: .srt, lang: SubLang.normalize(row.lang), source: "opensubtitles"))
    }

    /// Where a file it named is, good for a few minutes; other addresses as they are.
    public func address(_ url: String) async -> String? {
        guard url.hasPrefix("os:file:") else { return url }
        guard let id = Int(url.dropFirst(8)), await !memory.isPaused else { return nil }
        var h = headers
        h["Content-Type"] = "application/json"
        let ask = HTTPRequest("POST", Self.api + "/download", headers: h, body: (["file_id": JSON(id)] as JSON).data)
        guard let r = try? await http.get(ask, timeout: 12, limit: 1 << 20, local: false) else { return nil }
        if r.status == 429 { await memory.pause(5) }
        return r.ok ? r.json?.object?["link"]?.string : nil
    }

    private var headers: [String: String] { ["Api-Key": key, "User-Agent": "Harbor autosync", "Accept": "application/json"] }
}
