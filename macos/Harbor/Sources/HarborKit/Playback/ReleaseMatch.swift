import Foundation

/// How well a subtitle's release fits the film's (release-match.ts): the same rip keeps the same
/// timing, another cut or source doesn't.
public struct ReleaseTags: Hashable, Sendable {
    public enum Source: String, Sendable { case remux, bluray, webdl, webrip, hdtv, dvd, cam }

    public private(set) var group: String?
    public private(set) var source: Source?
    public private(set) var resolution: String?
    var hdr: [String] = []
    var edition: [String] = []
    var season: Int?
    var episode: Int?
    var episodeEnd: Int?
    var proper = false
    var repack = false

    /// What is known of the episode goes before what its release is called (stream-hints.ts).
    public init(_ text: String?, season: Int?, episode: Int?) {
        self.init(text)
        self.season = season ?? self.season
        self.episode = episode ?? self.episode
        episodeEnd = episode ?? episodeEnd
    }

    public init(_ text: String?) {
        let s = text ?? ""
        group = Self.group(s)
        source = Self.source(s)
        if let m = s.firstMatch(of: /(?i)\b(2160p|1080p|720p|576p|480p)\b/.words) { resolution = m.1.lowercased() } else if s.contains(/(?i)\b(4k|uhd)\b/.words) { resolution = "2160p" }
        for (k, on) in [
            ("dv", s.contains(/(?i)\b(dv|dovi|dolby[. _-]?vision)\b/.words)), ("hdr10plus", s.contains(/(?i)\b(hdr10\+|hdr10plus)/.words)),
            ("hdr", s.contains(/(?i)\bhdr(?!10\+)\b/.words)), ("hlg", s.contains(/(?i)\bhlg\b/.words)), ("sdr", s.contains(/(?i)\bsdr\b/.words)),
        ] where on { hdr.append(k) }
        for (k, on) in [
            ("extended", s.contains(/(?i)\bextended\b/.words)), ("directors", s.contains(/(?i)\b(director'?s?[. _-]?cut|dc)\b/.words)),
            ("uncut", s.contains(/(?i)\buncut\b/.words)), ("unrated", s.contains(/(?i)\bunrated\b/.words)), ("theatrical", s.contains(/(?i)\btheatrical\b/.words)),
            ("imax", s.contains(/(?i)\bimax\b/.words)), ("criterion", s.contains(/(?i)\bcriterion\b/.words)), ("finalcut", s.contains(/(?i)\bfinal[. _-]?cut\b/.words)),
        ] where on { edition.append(k) }
        let e = s.firstMatch(of: /(?i)(?:^|[^a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,3})(?:(?:[ ._-]*-?[ ._-]*e?)(\d{1,3}))?(?:[^a-z0-9]|$)/)?.output
            ?? s.firstMatch(of: /(?i)(?:^|[^a-z0-9])(\d{1,2})x(\d{1,3})(?:[ ._-]*-?[ ._-]*(\d{1,3}))?(?:[^a-z0-9]|$)/)?.output
        if let e, let a = Int(e.1), let b = Int(e.2) {
            season = a
            episode = b
            episodeEnd = max(b, e.3.flatMap { Int($0) } ?? b)
        }
        proper = s.contains(/(?i)\bproper\b/.words)
        repack = s.contains(/(?i)\brepack\b/.words)
    }

    private static let groups: Set<String> = Set("""
        EVO RARBG YTS YIFY FGT PSA TBS GALAXYRG GALAXYTV MEGUSTA ION10 EZTV NTB FLUX TEPES KOGI SMURF RZEROX D3G TGX SPARKS AMIABLE \
        GECKOS DRONES CMRG PAHE QXR TIGOLE JOY FRAMESTOR HDMANIACS WIKI DON EBP BLURANIUM 3L BMF TRUFFLE SICFOI PMTP KINGS CAKES \
        SUCCESSFULCRAB ELITE TOMMY MZABI PLAYWEB XEBEC SEV NOSIVID TVSMASH MINX EDITH TEAMHD
        """.split(separator: " ").map(String.init))
    private static let notGroups: Set<String> = [
        "MKV", "MP4", "AVI", "SRT", "ASS", "SSA", "VTT", "1080P", "720P", "2160P", "X264", "X265", "H264", "H265", "HEVC", "AAC", "DTS", "DDP5", "WEB",
    ]

    private static func group(_ s: String) -> String? {
        let words = s.uppercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        if let known = words.first(where: { groups.contains($0) }) { return known }
        guard let m = s.firstMatch(of: /[-.]([A-Za-z0-9]{3,20})(?:\.[a-z0-9]{2,4})?\s*$/) else { return nil }
        let last = m.1.uppercased()
        return notGroups.contains(last) ? nil : last
    }

    private static func source(_ s: String) -> Source? {
        if s.contains(/(?i)\bremux\b/.words) { return .remux }
        if s.contains(/(?i)\b(blu-?ray|bd-?rip|br-?rip|bd(?:25|50)|bdmv)\b/.words) { return .bluray }
        if s.contains(/(?i)\bweb-?rip\b/.words) { return .webrip }
        if s.contains(/(?i)\b(web-?dl|webdl|web|amzn|dsnp|hmax|atvp|nflx|pcok|itunes)\b/.words) { return .webdl }
        if s.contains(/(?i)\b(hdtv|pdtv|dsr)\b/.words) { return .hdtv }
        if s.contains(/(?i)\b(dvd-?rip|dvd-?r|dvd5|dvd9)\b/.words) { return .dvd }
        if s.contains(/(?i)\b(hd-?cam|hd-?ts|telesync|telecine|screener|camrip)\b/.words) { return .cam }
        return nil
    }

    private static func affinity(_ want: Source, _ got: Source) -> Double {
        if want == got { return 1 }
        switch (want, got) {
        case (.remux, .bluray), (.bluray, .remux): return 0.85
        case (.webdl, .webrip), (.webrip, .webdl): return 0.75
        case (.remux, .webdl), (.bluray, .webdl), (.webdl, .bluray), (.webdl, .remux): return 0.25
        default: return 0
        }
    }

    public struct Fit: Hashable, Sendable {
        public enum Confidence: Int, Comparable, Sendable {
            case wrong, low, medium, high
            public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        }

        public var score = 0
        public var confidence = Confidence.low
        public var sourceRank = 1
        /// The subtitle says something about its release.
        public var known = false

        /// 0 to 99, in bands that never overlap; nil where nothing is known.
        public var percent: Int? {
            guard known else { return nil }
            let e = Double(max(0, score))
            let v = switch confidence {
            case .high: 75 + min(e, 240) / 240 * 24
            case .medium: 50 + min(e, 120) / 120 * 24
            case .low: 20 + min(e, 100) / 100 * 29
            case .wrong: min(e, 100) / 100 * 19
            }
            return Int(v.rounded())
        }
    }

    /// How a subtitle named `text` fits a film released as this.
    public func fit(_ text: String) -> Fit {
        let sub = ReleaseTags(text)
        var f = Fit()
        var wrong = false, sameEpisode = false, sameCut = false
        if let s = season, let e = episode, let ss = sub.season, let se = sub.episode {
            f.known = true
            if s == ss, e >= se, e <= sub.episodeEnd ?? se { f.score += 80; sameEpisode = true } else { f.score -= 300; wrong = true }
        }
        let sameGroup = group != nil && group == sub.group
        if sameGroup { f.score += 120; f.known = true }
        if let want = source, let got = sub.source {
            f.known = true
            let a = Self.affinity(want, got)
            f.sourceRank = a >= 1 ? 3 : a >= 0.75 ? 2 : 1
            if a >= 0.75 { f.score += Int((45 * a).rounded()) } else { f.score -= 30; wrong = true }
        } else if source != nil {
            f.score += 2
        }
        if let want = resolution, let got = sub.resolution { f.known = true; f.score += want == got ? 8 : -4 }
        if !Set(hdr).isDisjoint(with: sub.hdr) { f.score += 10 }
        switch (edition.isEmpty, sub.edition.isEmpty) {
        case (false, false):
            if Set(edition).isDisjoint(with: sub.edition) { f.score -= 25; wrong = true } else { f.score += 25; sameCut = true }
        case (false, true): f.score -= 10
        case (true, false): f.score -= 15
        default: break
        }
        f.score += proper && sub.proper ? 6 : proper != sub.proper ? -3 : 0
        if repack, sub.repack { f.score += 4 }
        f.confidence = wrong ? .wrong : sameGroup || (f.sourceRank == 3 && (sameEpisode || sameCut)) ? .high : f.sourceRank >= 2 ? .medium : .low
        return f
    }
}

extension Regex {
    /// `\b` as every other language reads it: Swift's own calls "S01E02.1080p.WEB" one word.
    var words: Regex<Output> { wordBoundaryKind(.simple) }
}
