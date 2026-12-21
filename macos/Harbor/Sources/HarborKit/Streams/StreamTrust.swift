import Foundation

public enum MediaKind: String, Sendable {
    case movie, series
}

/// What the viewer asked for, which the sources are held against.
public struct TrustOptions: Sendable {
    public var kind: MediaKind?
    public var expectedTitle: String?
    public var expectedYear: Int?
    public var expectedSeason: Int?
    public var expectedEpisode: Int?
    public var releaseDate: String?
    public var allowSeasonPacks: Bool?
    public var allowCam: Bool?
    public var strict: Bool?
    public var disabled: Bool?
    public var isAnime: Bool?
    public var expectedTitles: [String]?

    public init(
        kind: MediaKind? = nil, expectedTitle: String? = nil, expectedYear: Int? = nil, expectedSeason: Int? = nil,
        expectedEpisode: Int? = nil, releaseDate: String? = nil, allowSeasonPacks: Bool? = nil, allowCam: Bool? = nil,
        strict: Bool? = nil, disabled: Bool? = nil, isAnime: Bool? = nil, expectedTitles: [String]? = nil
    ) {
        self.kind = kind
        self.expectedTitle = expectedTitle
        self.expectedYear = expectedYear
        self.expectedSeason = expectedSeason
        self.expectedEpisode = expectedEpisode
        self.releaseDate = releaseDate
        self.allowSeasonPacks = allowSeasonPacks
        self.allowCam = allowCam
        self.strict = strict
        self.disabled = disabled
        self.isAnime = isAnime
        self.expectedTitles = expectedTitles
    }
}

/// Throws out the sources that cannot be what was asked for: stubs, fakes, trailers, another film or episode.
public enum StreamTrust {
    private static let blacklist = [".exe", ".zip", ".rar", ".lnk", ".scr", ".bat", ".iso", ".img"]
    private static let trailer = JSRegex(
        #"(?<![A-Za-z0-9])(?:trailer|teaser|tlr|trl|tra(?:iler)?|sneak[\s.\-_]?peek|preview|behind[\s.\-_]?the[\s.\-_]?scenes|featurette|making[\s.\-_]?of|deleted[\s.\-_]?scene|bloopers?|gag[\s.\-_]?reel|extras?|promo)(?![A-Za-z0-9])"#,
        "i")
    private static let placeholderBanner = JSRegex(
        #"(?:\#u{1F6AB}|\#u{26A0}\#u{FE0F}?|\#u{2757}|\#u{2139}\#u{FE0F}?)\s*(?:no\s+streams?\s+(?:found|available)|streams?\s+filtered|streams?\s+blocked|filtered)"#,
        "iu")
    private static let statusLine = JSRegex(
        #"\b(?:expires?\s+in|days?\s+left|premium\s+(?:active|expir(?:ed|ing))|api\s+limit|quota\s+used)\b"#, "i")
    private static let videoExtension = JSRegex(#"\.(mkv|mp4|m4v|avi|webm|mov|ts)(?:\?|$)"#, "i")
    private static let fakeStudio = JSRegex(#"(?:^|[^a-z0-9])(?:dragon[\s._-]?money|telesynch)(?:$|[^a-z0-9])"#, "i")
    private static let shortFormat = JSRegex(
        #"\b(short|shorts|mini|mini[\s.\-_]?episode|ova|special|specials|skit|sketch|chibi|micro|webisode|vignette|interlude)\b"#,
        "i")
    private static let fakeGroups: Set<String> = ["LAMA", "DJT", "TELLY", "RUDE", "TELESYNC", "TELESYNCH", "DRAGONMONEY"]
    private static let tinyStubFloor = 5.0 * 1_048_576

    private static let mib = 1_048_576.0
    private static let gib = 1_073_741_824.0

    private typealias Floors = [Resolution: (cinema: Double, normal: Double, older: Double)]
    private static let movieMinSize: Floors = [
        .k4: (JS.round(2.5 * gib), JS.round(1.5 * gib), 600 * mib),
        .p1080: (JS.round(1.2 * gib), 700 * mib, 250 * mib),
        .p720: (600 * mib, 400 * mib, 120 * mib),
        .p480: (250 * mib, 150 * mib, 50 * mib),
        .sd: (200 * mib, 100 * mib, 25 * mib),
    ]
    private static let episodeMinSize: Floors = [
        .k4: (JS.round(1.0 * gib), 600 * mib, 200 * mib),
        .p1080: (400 * mib, 250 * mib, 100 * mib),
        .p720: (200 * mib, 120 * mib, 40 * mib),
        .p480: (80 * mib, 50 * mib, 12 * mib),
        .sd: (50 * mib, 30 * mib, 8 * mib),
    ]
    private static let animeEpisodeMinSize: Floors = [
        .k4: (600 * mib, 400 * mib, 150 * mib),
        .p1080: (220 * mib, 150 * mib, 50 * mib),
        .p720: (100 * mib, 60 * mib, 20 * mib),
        .p480: (40 * mib, 28 * mib, 8 * mib),
        .sd: (25 * mib, 18 * mib, 5 * mib),
    ]

    public static func apply(
        _ streams: [ParsedStream], _ opts: TrustOptions = TrustOptions(), clock: StreamClock
    ) -> (keep: [ParsedStream], rejected: [Rejection]) {
        if opts.disabled == true { return (streams, []) }
        var keep: [ParsedStream] = []
        var rejected: [Rejection] = []
        let inCinemaWindow = isInCinemaWindow(opts.releaseDate, clock)
        let older = isOlderCatalog(opts.releaseDate, opts.expectedYear, clock)
        let strict = opts.strict ?? true
        for s in streams {
            if let reason = check(s, opts, strict, inCinemaWindow, older, clock) {
                rejected.append(Rejection(stream: s, reason: reason))
            } else {
                keep.append(s)
            }
        }
        return (keep, rejected)
    }

    private static func isShortFormat(_ s: ParsedStream) -> Bool {
        let raw = s.stream.hintedFilename ?? ""
        return shortFormat.test(JSHaystack("\(raw) \(s.stream.title ?? "") \(s.stream.name ?? "")"))
    }

    private static func pickFloor(_ table: Floors, _ r: Resolution, _ cinema: Bool, _ older: Bool) -> Double {
        let f = table[r] ?? table[.sd]!
        if older { return f.older }
        if cinema { return f.cinema }
        return f.normal
    }

    private static func nonEmpty(_ s: String?) -> Bool { s.map { !$0.isEmpty } ?? false }

    private static func check(
        _ s: ParsedStream, _ opts: TrustOptions, _ strict: Bool, _ inCinemaWindow: Bool, _ older: Bool,
        _ clock: StreamClock
    ) -> String? {
        let st = s.stream
        let hasPlayable = nonEmpty(st.url) || nonEmpty(st.infoHash) || nonEmpty(st.ytId) || nonEmpty(st.externalUrl)
            || nonEmpty(st.nzbUrl)
        let titleNameDesc = JSHaystack("\(st.title ?? "") \(st.name ?? "") \(st.description ?? "")")
        if !hasPlayable { return "no-playable-source" }
        if placeholderBanner.test(titleNameDesc) { return "addon-placeholder-banner" }
        if !nonEmpty(st.infoHash), !(st.url.map { videoExtension.test($0) } ?? false) {
            if statusLine.test(titleNameDesc), (st.behaviorHints?.videoSize ?? 0) == 0 || st.behaviorHints?.videoSize?.isNaN == true,
                !nonEmpty(st.behaviorHints?.filename)
            {
                return "addon-status-card"
            }
        }

        let filenameRaw = st.hintedFilename ?? ""
        let filename = JS.lowercased(filenameRaw)
        let haystack = JSHaystack(JS.lowercased("\(filenameRaw) \(st.title ?? "") \(st.name ?? "")"))
        for ext in blacklist where JS.endsWith(filename, ext) { return "suspicious-extension:\(ext)" }
        if trailer.test(haystack) { return "trailer-or-extra" }
        if let g = s.releaseGroupNormalized, fakeGroups.contains(g) { return "known-fake-group" }
        if fakeStudio.test(haystack) { return "known-fake-group" }

        if let size = s.size, size < tinyStubFloor { return "size-stub" }

        let movie = opts.kind == .movie
        let series = opts.kind == .series
        if movie, let size = s.size {
            let floor = pickFloor(movieMinSize, s.resolution, inCinemaWindow, older)
            if size < floor { return "movie-stub-too-small-for-\(s.resolution.rawValue)" }
        }

        if movie, let size = s.size, inCinemaWindow, !s.source.isTheaterCapture {
            let sizeMB = size / mib
            if sizeMB < 250 { return "new-release-virus-\(JS.string(JS.round(sizeMB)))mb" }
            if sizeMB < 500, !isShortFormat(s) { return "new-release-stub-\(JS.string(JS.round(sizeMB)))mb" }
        }

        if movie, opts.isAnime != true {
            if s.seasonPack || s.season != nil || s.episode != nil { return "series-result-for-movie" }
        }

        if strict, movie, opts.isAnime != true, inCinemaWindow, opts.expectedYear != nil, s.year == nil,
            s.source == .other, s.resolution == .sd
        {
            return "cinema-bare-untagged"
        }

        if strict, movie, nonEmpty(opts.expectedTitle), !s.parsedTitle.isEmpty {
            let titles = [opts.expectedTitle!] + (opts.expectedTitles ?? [])
            if !titles.contains(where: { titleMatches($0, s.parsedTitle, s.year, opts.expectedYear, clock: clock) }) {
                return "title-mismatch"
            }
        }

        if strict, movie, inCinemaWindow, let ey = opts.expectedYear, let y = s.year, y != ey {
            return "cinema-year-mismatch:\(y)-vs-\(ey)"
        }

        if strict, movie, let expectedTitle = opts.expectedTitle, !expectedTitle.isEmpty {
            if let seq = sequelMarker(expectedTitle), seq >= 2 {
                let h = "\(st.hintedFilename ?? "") \(st.title ?? "")"
                if !hasSequelToken(JS.lowercased(h), seq) { return "filename-missing-sequel" }
            }
        }

        if strict, movie, inCinemaWindow {
            if s.source == .bluRay || s.remux { return "fresh-cinema-fake-bluray" }
            let web = s.source == .webDL || s.source == .webRip || s.source == .bdRip || s.source == .hdRip
            if s.resolution == .k4, web { return "fresh-cinema-fake-4k-web" }
            if s.resolution == .p1080 || s.resolution == .p720, web { return "fresh-cinema-fake-web" }
            if s.source == .hdtv, s.resolution == .k4 || s.resolution == .p1080 { return "fresh-cinema-fake-hdtv" }
        }

        if series, let size = s.size, !isShortFormat(s) {
            let table = opts.isAnime == true ? animeEpisodeMinSize : episodeMinSize
            let floor = pickFloor(table, s.resolution, inCinemaWindow, older)
            if size < floor { return "episode-stub-too-small-for-\(s.resolution.rawValue)" }
        }

        if strict, series, opts.isAnime != true, nonEmpty(opts.expectedTitle), !s.parsedTitle.isEmpty {
            let titles = [opts.expectedTitle!] + (opts.expectedTitles ?? [])
            if !titles.contains(where: { titleMatches($0, s.parsedTitle, s.year, opts.expectedYear, clock: clock) }) {
                return "title-mismatch"
            }
        }

        if strict, series, opts.isAnime == true, let titles = opts.expectedTitles, !titles.isEmpty, !s.parsedTitle.isEmpty {
            if !titles.contains(where: { titleTokensPresent($0, s.parsedTitle) }) { return "anime-title-mismatch" }
        }

        // A native library row's fileIdx is Harbor's own guess, so its filename is still checked.
        let hasFileIdx = st.fileIdx != nil && !JS.endsWith(st.addonId, "-library")
        if strict, series, opts.isAnime != true, opts.expectedEpisode != nil, s.seasonPack, opts.allowSeasonPacks != true,
            !hasFileIdx
        {
            return "season-pack-not-episode"
        }

        if strict, opts.isAnime != true, !hasFileIdx, let es = opts.expectedSeason, let ss = s.season, ss != es, !s.seasonPack {
            return "season-mismatch:\(ss)-vs-\(es)"
        }

        if strict, opts.isAnime != true, !hasFileIdx, !s.seasonPack, let ee = opts.expectedEpisode, let ep = s.episode {
            let season = opts.expectedSeason ?? s.season ?? 0
            let inSpan = s.season == season && ee >= ep && ee <= (s.episodeEnd ?? ep)
            if !inSpan { return "episode-mismatch:\(ep)-vs-\(ee)" }
        }

        if s.scamScore >= 5, opts.allowCam != true, !older { return "scam-score-\(s.scamScore)" }
        return nil
    }

    // MARK: Titles

    private static let romanToNumber: [String: Int] = [
        "ii": 2, "iii": 3, "iv": 4, "v": 5, "vi": 6, "vii": 7, "viii": 8, "ix": 9, "x": 10,
    ]
    private static let stopwords: Set<String> = [
        "the", "a", "an", "of", "and", "in", "to", "for", "on", "at", "by", "is", "or", "as", "from", "with", "into", "movie",
        "film",
    ]
    private static let numberToRoman = [2: "ii", 3: "iii", 4: "iv", 5: "v", 6: "vi", 7: "vii", 8: "viii", 9: "ix", 10: "x"]
    private static let numberToWord = [
        2: "two", 3: "three", 4: "four", 5: "five", 6: "six", 7: "seven", 8: "eight", 9: "nine", 10: "ten",
    ]

    private static let alnumTokens = JSRegex(#"[a-z0-9]+"#, "i")

    private static func hasSequelToken(_ haystack: String, _ seq: Int) -> Bool {
        let h = JSHaystack(haystack)
        let digit = String(seq), roman = numberToRoman[seq], word = numberToWord[seq]
        for m in alnumTokens.allMatches(h) {
            let tok = JS.lowercased(h.string(m.range()!))
            if tok == digit || tok == roman || tok == word { return true }
        }
        return false
    }

    private static let numberNameTail = JSRegex(#"(?:\bno\.?|\bnr\.?|\bnumber|#|n\#u{B0}|\#u{2116})\s*(?:\d{1,2}|[ivx]+)\s*$"#, "i")
    private static let yearInParens = JSRegex(#"\(\d{4}\)"#)
    private static let partWords = JSRegex(#"\b(part|chapter|vol|volume)\b"#, "i")
    private static let trailingNumber = JSRegex(#"(?:\s|^)(\d{1,2}|[ivx]+)\s*$"#, "i")
    private static let digitsOnly = JSRegex(#"^\d+$"#)

    static func sequelMarker(_ title: String) -> Int? {
        let u = Array(title.utf16)
        let cleaned = StreamParser.replaceAll(partWords, StreamParser.replaceAll(yearInParens, u, with: []), with: [])
        let trimmed = JSHaystack(units: JS.trim(cleaned))
        if numberNameTail.test(trimmed) { return nil }
        guard let m = trailingNumber.firstMatch(trimmed) else { return nil }
        let tok = JS.lowercased(trimmed.string(m.range(1)!))
        if digitsOnly.test(tok) {
            guard let n = JS.parseInt(tok), n >= 2, n <= 20 else { return nil }
            return Int(n)
        }
        return romanToNumber[tok]
    }

    private static let combiningMarks = JSRegex(#"[\u0300-\u036F]"#)
    private static let letterRuns = JSRegex(#"[\p{L}\p{N}]+"#, "u")

    private static func tokenize(_ text: String) -> [String] {
        let lower = JS.normalizedNFKD(JS.lowercased(text))
        let stripped = StreamParser.replaceAll(combiningMarks, Array(lower.utf16), with: [])
        let h = JSHaystack(units: stripped)
        var out: [String] = []
        for m in letterRuns.allMatches(h) where m.end - m.start >= 3 {
            let w = h.string(m.range()!)
            if !stopwords.contains(w) { out.append(w) }
        }
        return out
    }

    private static func countOverlap(_ words: [String], _ lookup: Set<String>) -> Int {
        var hits = 0
        for w in words {
            if lookup.contains(w) {
                hits += 1
                continue
            }
            let wl = w.utf16.count
            for l in lookup where wl >= 4 && l.utf16.count >= 4 && (JS.startsWith(w, l) || JS.startsWith(l, w)) {
                hits += 1
                break
            }
        }
        return hits
    }

    public static func titleMatches(
        _ expected: String, _ parsed: String, _ parsedYear: Int?, _ expectedYear: Int?, clock: StreamClock
    ) -> Bool {
        let expectedSeq = sequelMarker(expected)
        let parsedSeq = sequelMarker(parsed)
        let tolerance = yearTolerance(expectedYear, clock)
        if let e = expectedSeq, let p = parsedSeq, p != e { return false }
        if expectedSeq != nil, parsedSeq == nil {
            guard let py = parsedYear, let ey = expectedYear else { return false }
            if abs(py - ey) > tolerance { return false }
        }
        if expectedSeq == nil, let p = parsedSeq, p >= 2 {
            guard let py = parsedYear, let ey = expectedYear else { return false }
            if abs(py - ey) > tolerance { return false }
        }
        let expectedTokens = tokenize(expected), parsedTokens = tokenize(parsed)
        if expectedTokens.isEmpty || parsedTokens.isEmpty { return true }
        let overlap = countOverlap(expectedTokens, Set(parsedTokens))
        let reverse = countOverlap(parsedTokens, Set(expectedTokens))
        let expectedRatio = Double(overlap) / Double(expectedTokens.count)
        let parsedRatio = Double(reverse) / Double(parsedTokens.count)
        // A one- or two-word title that a longer name merely contains is not that title.
        if expectedTokens.count <= 2, parsedTokens.count - overlap > 2 { return false }
        return expectedRatio >= 0.5 || parsedRatio >= 0.5 || overlap >= 2
    }

    public static func titleTokensPresent(_ expected: String, _ parsed: String) -> Bool {
        let expectedTokens = tokenize(expected), parsedTokens = tokenize(parsed)
        if expectedTokens.isEmpty || parsedTokens.isEmpty { return true }
        let overlap = countOverlap(expectedTokens, Set(parsedTokens))
        let reverse = countOverlap(parsedTokens, Set(expectedTokens))
        let expectedRatio = Double(overlap) / Double(expectedTokens.count)
        let parsedRatio = Double(reverse) / Double(parsedTokens.count)
        return expectedRatio >= 0.5 || parsedRatio >= 0.5 || overlap >= 2
    }

    private static func yearTolerance(_ expectedYear: Int?, _ clock: StreamClock) -> Int {
        guard let y = expectedYear else { return 1 }
        let age = clock.year - y
        if age >= 30 { return 4 }
        if age >= 15 { return 3 }
        if age >= 5 { return 2 }
        return 1
    }

    private static func isInCinemaWindow(_ releaseDate: String?, _ clock: StreamClock) -> Bool {
        guard let rd = releaseDate, !rd.isEmpty, let t = clock.parse(rd) else { return false }
        let days = (clock.nowMilliseconds - t) / (1000 * 60 * 60 * 24)
        return days > -90 && days < 60
    }

    private static func isOlderCatalog(_ releaseDate: String?, _ expectedYear: Int?, _ clock: StreamClock) -> Bool {
        if let rd = releaseDate, !rd.isEmpty, let t = clock.parse(rd) {
            let days = (clock.nowMilliseconds - t) / (1000 * 60 * 60 * 24)
            return days > 365 * 2
        }
        if let y = expectedYear { return clock.year - y > 2 }
        return false
    }
}
