import Foundation

/// What a file's name says of it (local-library.ts parseFilename).
public struct FileName: Hashable, Sendable {
    public var title: String
    public var year: Int?
    public var isShow: Bool
    public var season: Int?
    public var episode: Int?
    public var episodeEnd: Int?
    public var resolution: String?

    static let videoKinds: Set<String> = ["mkv", "mp4", "m4v", "mov", "avi", "wmv", "webm", "ts", "m2ts", "mpg", "mpeg", "flv", "ogv"]
    private static let ending = JSRegex(#"\.(mkv|mp4|m4v|mov|avi|wmv|webm|ts|m2ts|mpg|mpeg|flv|ogv)$"#, "i")
    private static let numbers = JSRegex(#"\bs(\d{1,2})[\s._-]*e(\d{1,3})(?!\d)|\b(\d{1,2})x(\d{1,3})(?!\d)|\bseason[\s._-]*(\d{1,2})[\s._-]*(?:episode|ep)[\s._-]*(\d{1,3})(?!\d)"#, "i")
    private static let extras = JSRegex(#"(?:^|[\s._-])s(\d{1,2})[\s._-]*(?:extras?|bonus)(?:[\s._-]|$)"#, "i")
    private static let yearIn = JSRegex(#"\b(19\d{2}|20\d{2})\b"#)
    private static let sharpness = JSRegex(#"\b(2160p|1080p|720p|480p|4k|uhd)\b"#, "i")
    /// Taken out in this order, each for what stands beside it.
    private static let tidying: [(JSRegex, String)] = [
        (JSRegex(#"[._]+"#), " "),
        (JSRegex(#"\b(1080p|720p|2160p|4k|uhd|hdr|hdr10|dv|bluray|bdrip|brrip|webrip|web-dl|webdl|hdtv|dvdrip|remux|x264|x265|h264|h265|hevc|av1|10bit|atmos|ddp|dts|ac3|aac|yify|yts|rarbg|fgt|evo|psa)\b"#, "i"), " "),
        (JSRegex(#"\s+"#), " "), (JSRegex(#"^\s+|\s+$"#), ""),
        (JSRegex(#"(?:\[|\(|\{).*?(?:\]|\)|\})"#), ""),
        (JSRegex(#"(?:\[|\]|\(|\)|\{|\})"#), " "),
        (JSRegex(#"[\s\-–—_]+$"#), ""), (JSRegex(#"^[\s\-–—_]+"#), ""),
        (JSRegex(#"\s+"#), " "), (JSRegex(#"^\s+|\s+$"#), ""),
    ]

    public init(_ filename: String) {
        let stem = Self.replace(filename, Self.ending, ""), h = JSHaystack(stem)
        let span = EpisodeSpan.parse(h), tv = Self.numbers.firstMatch(h)
        let extras = span == nil && tv == nil ? Self.extras.firstMatch(h) : nil
        func number(_ m: JSMatch, _ groups: [Int]) -> Int? { groups.lazy.compactMap { m.range($0) }.first.flatMap { Int(h.string($0)) } }
        // Extras of a season are specials, one after the other.
        season = extras != nil ? 0 : span?.season ?? tv.flatMap { number($0, [1, 3, 5]) }
        episode = extras.map { number($0, [1]) } ?? span?.episode ?? tv.flatMap { number($0, [2, 4, 6]) }
        episodeEnd = span?.episodeEnd ?? episode
        isShow = span != nil || tv != nil || extras != nil
        // "Blade Runner 2049 (2017)", "1917.2019": a film's name may hold a year, and its own comes after.
        let years = Self.yearIn.allMatches(h), when = isShow ? years.first : years.last
        year = when.flatMap { number($0, [1]) }
        resolution = Self.sharpness.firstMatch(h)?.range(1).map { h.string($0).lowercased() }
        let until = [tv, extras, when].compactMap { $0?.range()?.lowerBound }.min() ?? h.units.count
        let name = Self.tidying.reduce(h.string(0..<until)) { Self.replace($0, $1.0, $1.1) }
        title = name.isEmpty ? stem : name
    }

    static func replace(_ text: String, _ rx: JSRegex, _ with: String) -> String {
        let h = JSHaystack(text)
        var out = "", at = 0
        for r in rx.allMatches(h).compactMap({ $0.range() }) {
            out += h.string(at..<r.lowerBound) + with
            at = r.upperBound
        }
        return out + h.string(at..<h.units.count)
    }
}

/// A film or an episode on this Mac's disk, with the names the current app keeps it by.
public struct LocalFile: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case movie, show }

    public struct Art: Codable, Hashable, Sendable {
        public var poster: String?
        public var logo: String?
        public var backdrop: String?
        public init(poster: String? = nil, logo: String? = nil, backdrop: String? = nil) { self.poster = poster; self.logo = logo; self.backdrop = backdrop }
        var some: Art? { poster == nil && logo == nil && backdrop == nil ? nil : self }
    }

    public var id: String
    public var path: String
    public var filename: String
    public var title: String
    public var year: Int?
    public var type: Kind
    public var resolution: String?
    public var size: Int?
    public var rating: Double?
    /// Minutes.
    public var runtime: Double?
    public var genres: [String]?
    public var poster: String?
    public var tmdbId: Int?
    public var imdbId: String?
    public var season: Int?
    public var episode: Int?
    public var episodeEnd: Int?
    public var addedAt: Int
    public var needsReview: Bool?
    public var isAnime: Bool?
    public var source: String?
    public var folder: String?
    public var localArt: Art?
    public var subtitlePaths: [String]?

    public init(path: String, filename: String, title: String, type: Kind, addedAt: Int) {
        id = Self.id(path)
        self.path = path; self.filename = filename; self.title = title; self.type = type; self.addedAt = addedAt
    }

    /// One the current app kept. Nil for what can't be a file.
    public init?(_ o: JSON.Object) {
        guard let path = o.content("path") else { return nil }
        let filename = o.content("filename") ?? (path as NSString).lastPathComponent
        self.init(path: path, filename: filename, title: o.content("title") ?? filename, type: o.string("type") == "show" ? .show : .movie, addedAt: o["addedAt"].looseInt ?? 0)
        id = o.content("id") ?? id
        year = o["year"].looseInt; resolution = o.content("resolution"); size = o["size"].looseInt
        rating = o["rating"]?.double; runtime = o["runtime"]?.double; genres = o.strings("genres"); poster = o.content("poster")
        tmdbId = o["tmdbId"].looseInt; imdbId = o.content("imdbId"); season = o["season"].looseInt; episode = o["episode"].looseInt; episodeEnd = o["episodeEnd"].looseInt
        needsReview = o.bool("needsReview") == true ? true : nil; isAnime = o.bool("isAnime") == true ? true : nil
        source = o.content("source"); folder = o.content("folder"); subtitlePaths = o.strings("subtitlePaths")
        localArt = o.object("localArt").flatMap { Art(poster: $0.content("poster"), logo: $0.content("logo"), backdrop: $0.content("backdrop")).some }
        self = rightlyNumbered
    }

    /// Its episode as its name is read today: entries from before double episodes are put right.
    var rightlyNumbered: LocalFile {
        let n = FileName(filename)
        guard n.isShow, n.season != nil, n.episode != nil else { return self }
        var out = self
        out.type = .show
        out.season = n.season; out.episode = n.episode; out.episodeEnd = n.episodeEnd
        return out
    }

    /// The path's hash (scan.ts hashPath), which its place in Continue Watching goes by.
    static func id(_ path: String) -> String {
        let h = path.utf16.reduce(Int32(5381)) { ($0 &<< 5) &+ $0 &+ Int32($1) }
        return "local-" + String(UInt32(bitPattern: h), radix: 36)
    }

    public var url: URL { URL(filePath: path) }

    // MARK: What it is of

    public var span: EpisodeSpan? {
        guard type == .show, let season, let episode else { return nil }
        return EpisodeSpan(season: season, episode: episode, episodeEnd: episodeEnd ?? EpisodeSpan.parse(filename)?.episodeEnd ?? episode)
    }

    public var identity: ServerIdentity { ServerIdentity(tmdbId: tmdbId, imdbId: imdbId, season: season, episode: episode, episodeEnd: episodeEnd) }
    public var kind: ServerTitle.Kind { type == .show ? .series : .movie }
    public var isKnown: Bool { tmdbId != nil || imdbId != nil }

    /// The id the title is opened and remembered by, or one of its own.
    public var titleId: String { identity.id(kind) ?? "local:\(id)" }
    public static func isOwnId(_ id: String) -> Bool { id.hasPrefix("local:") }

    /// The title it belongs to (group-key.ts).
    var titleKey: String {
        if let tmdbId { return "tmdb:\(type == .show ? "tv" : "movie"):\(tmdbId)" }
        if let imdbId { return imdbId }
        let plain = (title.isEmpty ? filename : title).lowercased().decomposedStringWithCompatibilityMapping
        return "title:\(type.rawValue):\(String(plain.unicodeScalars.filter { !Self.passedOver.contains($0) })):\(year.map(String.init) ?? "?")"
    }

    /// The film or the episode: two files with the same are versions of one thing.
    var versionKey: String { type == .show ? "\(titleKey):s\(season ?? 0)e\(episode ?? 0)" : titleKey }

    private static let passedOver = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".-_()[]:;,!?'\"‘’“”–—"))

    // MARK: As a source

    public static let addonId = "harbor-local-files"

    public var stream: AddonStream {
        var s = AddonStream(addonId: Self.addonId, addonName: tr("Local files"))
        s.name = filename
        s.url = path
        var hints = AddonStream.BehaviorHints()
        hints.filename = filename
        hints.videoSize = size.map(Double.init)
        hints.notWebReady = true
        s.behaviorHints = hints
        return s
    }

    public var parsed: ParsedStream {
        var p = StreamParser.parse(stream)
        // Nothing a name says puts a file on the disk in a debrid's cache.
        p.cached = [:]
        p.inLibrary = [:]
        p.size = p.size ?? size.map(Double.init)
        return p
    }

    private var rank: [Double] {
        let p = parsed, tiers: [Tier] = [.rough, .sd, .p720, .p1080, .p1080HDR, .k4, .k4HDR, .k4DV]
        let sources: [Source: Double] = [.remux: 6, .bluRay: 5, .webDL: 4, .webRip: 3, .bdRip: 3, .hdRip: 2, .dvdRip: 2, .hdtv: 1]
        return [Double(tiers.firstIndex(of: StreamScoring.tier(of: p)) ?? 0), p.remux ? 1 : 0, sources[p.source] ?? 0, p.size ?? 0]
    }

    /// The best first (versions.ts).
    public static func best(_ files: [LocalFile]) -> [LocalFile] {
        guard files.count > 1 else { return files }
        return files.map { ($0, $0.rank) }.sorted { a, b in
            zip(a.1, b.1).first { $0 != $1 }.map { $0 > $1 } ?? (a.0.filename.localizedStandardCompare(b.0.filename) == .orderedAscending)
        }.map(\.0)
    }
}
