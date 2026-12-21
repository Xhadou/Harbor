import Foundation

/// Which file of a torrent or a debrid listing is the episode asked for.
public struct EpisodeHint: Sendable, Hashable {
    public var season: Int?
    public var episode: Int?
    public init(season: Int?, episode: Int?) {
        self.season = season
        self.episode = episode
    }
}

public enum EpisodeFilePick<T> {
    case file(T)
    case failure(EpisodeFileFailure)
}

public enum EpisodeFileFailure: String, Sendable {
    case noVideoFile = "no-video-file"
    case episodeUnconfirmed = "episode-unconfirmed"
}

public struct EpisodeFileFields<T> {
    public var name: (T) -> String
    public var size: (T) -> Double
    public var isVideo: (String) -> Bool
    public init(name: @escaping (T) -> String, size: @escaping (T) -> Double, isVideo: @escaping (String) -> Bool) {
        self.name = name
        self.size = size
        self.isVideo = isVideo
    }
}

public enum EpisodeFile {
    private static let videoExt = JSRegex(#"\.(mkv|mp4|avi|mov|m4v|webm|ts|flv|wmv|m2ts|mpg|mpeg|ogv|3gp)(\?|#|$)"#, "i")
    private static let seasonDir = JSRegex(#"^(?:season|s)[ ._-]*0*(\d{1,3})$"#, "i")
    private static let bareEpisode = JSRegex(#"^(?:e|ep|episode)?[ ._-]*0*(\d{1,4})(?=$|[ ._-])"#, "i")
    private static let extension_ = JSRegex(#"\.[a-z0-9]{2,4}$"#, "i")

    private static func pathSegments(_ name: String) -> [String] {
        var parts: [String] = []
        var current: [UInt16] = []
        for u in name.utf16 {
            if u == 0x5C || u == 0x2F {
                if !current.isEmpty { parts.append(String(decoding: current, as: UTF16.self)) }
                current = []
            } else {
                current.append(u)
            }
        }
        if !current.isEmpty { parts.append(String(decoding: current, as: UTF16.self)) }
        return parts
    }

    private static func baseName(_ name: String) -> String { pathSegments(name).last ?? name }

    /// A bare `03.mkv` or `E03.mkv` names an episode only directly inside a `Season 2` or `S02` folder.
    public static func span(of name: String) -> EpisodeSpan? {
        var segments = pathSegments(name)
        let base = segments.popLast() ?? name
        if let span = EpisodeSpan.parse(base) { return span }
        let stem = extension_.replacingFirst(in: base, with: "")
        let bh = JSHaystack(stem)
        let dirText = JS.trim(segments.last ?? "")
        let dh = JSHaystack(dirText)
        guard let bare = bareEpisode.firstMatch(bh), let dir = seasonDir.firstMatch(dh) else { return nil }
        let season = Int(JS.parseInt(dh.units[dir.range(1)!]) ?? 0)
        let episode = Int(JS.parseInt(bh.units[bare.range(1)!]) ?? 0)
        return season > 0 && episode > 0 ? EpisodeSpan(season: season, episode: episode, episodeEnd: episode) : nil
    }

    public static func fileRegex(season: Int, episode: Int) -> JSRegex {
        let s = pad2(season), e = pad2(episode)
        return JSRegex(
            "s0*\(season)[^0-9]?e0*\(episode)(?![0-9])|(?<![A-Za-z0-9])\(s)\(e)(?![0-9])|\\b\(season)x0*\(episode)(?![0-9])", "i")
    }

    private static func pad2(_ n: Int) -> String { n >= 0 && n < 10 ? "0\(n)" : "\(n)" }

    public static func variantMatch(_ text: String, season: Int?, episode: Int) -> Bool {
        let h = JSHaystack(text)
        let span = EpisodeSpan.parse(h)
        if let span, let season { return span.contains(season: season, episode: episode) }
        if let season, fileRegex(season: season, episode: episode).test(h) { return true }
        if let season, JSRegex("season\\s*0*\(season)\\s*(?:episode|ep|e)\\s*0*\(episode)(?![0-9])", "i").test(h) { return true }
        let hasSeasonToken = season == nil
            || JSRegex("(?:^|[^a-z0-9])(?:s0*\(season!)|season\\s*0*\(season!))(?![0-9])", "i").test(h)
        return hasSeasonToken && JSRegex("(?:^|[^a-z0-9])e0*\(episode)(?![0-9])", "i").test(h)
    }

    public static func matchIndex(_ names: [String], hint: EpisodeHint?) -> Int {
        guard let hint, let season = hint.season, let episode = hint.episode else { return -1 }
        let re = fileRegex(season: season, episode: episode)
        for (i, name) in names.enumerated() {
            if !videoExt.test(name) { continue }
            let matched = span(of: name).map { $0.contains(season: season, episode: episode) } ?? re.test(baseName(name))
            if matched { return i }
        }
        return -1
    }

    private static func namesOtherEpisode(_ name: String, _ season: Int, _ episode: Int) -> Bool {
        span(of: name).map { !$0.contains(season: season, episode: episode) } ?? false
    }

    public static func pick<T>(_ files: [T], fileIdx: Int?, hint: EpisodeHint?, fields: EpisodeFileFields<T>) -> EpisodeFilePick<T> {
        if files.isEmpty { return .failure(.noVideoFile) }
        let seriesHint = hint.flatMap { h in h.season.flatMap { s in h.episode.map { (s, $0) } } }
        let indexed: T? = fileIdx.flatMap { $0 >= 0 && $0 < files.count ? files[$0] : nil }
        if let indexed {
            let name = fields.name(indexed)
            if seriesHint == nil || (fields.isVideo(name) && matchIndex([name], hint: hint) == 0) { return .file(indexed) }
        }
        let videos = files.filter { fields.isVideo(fields.name($0)) }
        let pool = videos.isEmpty ? files : videos
        let mi = matchIndex(pool.map(fields.name), hint: hint)
        if mi >= 0 { return .file(pool[mi]) }
        guard let (season, episode) = seriesHint else {
            return .file(StreamScoring.stableSorted(pool) { fields.size($1) - fields.size($0) }[0])
        }
        // Absolute-numbered and single-episode releases name no season, so a lone or indexed video naming no
        // other episode still counts.
        func plausible(_ f: T) -> Bool {
            let name = fields.name(f)
            return fields.isVideo(name) && !namesOtherEpisode(name, season, episode)
        }
        if let indexed, plausible(indexed) { return .file(indexed) }
        if videos.count == 1, plausible(videos[0]) { return .file(videos[0]) }
        return .failure(.episodeUnconfirmed)
    }

    /// Addons sometimes send one file index for every episode of a season pack. When the file at `chosen` is
    /// named as another episode and another file names the one asked for, that file is used.
    public static func correctedIndex(_ names: [String], chosen: Int, hint: EpisodeHint?) -> Int {
        guard let hint, let season = hint.season, let episode = hint.episode else { return chosen }
        let name = chosen >= 0 && chosen < names.count ? names[chosen] : ""
        guard let span = span(of: name), !span.contains(season: season, episode: episode) else { return chosen }
        let match = matchIndex(names, hint: hint)
        return match >= 0 ? match : chosen
    }
}
