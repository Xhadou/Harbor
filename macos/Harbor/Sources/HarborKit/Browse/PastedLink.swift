import CryptoKit
import Foundation

/// A link pasted into the search box, which is played rather than searched for (torrent/magnet.ts).
public enum PastedLink: Hashable, Sendable {
    /// Nil when it says it is a magnet link and holds no torrent.
    case magnet(MagnetLink?)
    /// The address of a video file.
    case video(String)

    public init?(_ text: String) {
        let v = text.trimmed
        if v.lowercased().hasPrefix("magnet:") || MagnetLink.hash(v) != nil || v.wholeMatch(of: /[a-zA-Z2-7]{32}/) != nil {
            self = .magnet(MagnetLink(v))
        } else if Self.isVideo(v) { self = .video(v) } else { return nil }
    }

    private static let kinds: Set<String> = ["mp4", "m4v", "mkv", "webm", "mov", "avi", "ts", "m3u8", "mpd", "flv", "wmv", "mpg", "mpeg", "m2ts"]

    private static func isVideo(_ v: String) -> Bool {
        guard v.range(of: "^https?://[^/?#\\s]", options: [.regularExpression, .caseInsensitive]) != nil else { return false }
        let path = v.substringBefore("#").substringBefore("?")
        guard let dot = path.lastIndex(of: "."), path.drop(while: { $0 != "/" }).dropFirst(2).contains("/") else { return false }
        return kinds.contains(path[path.index(after: dot)...].lowercased())
    }

    /// What it goes by where nobody knows its title: nothing of the link, whose address may hold a sign-in.
    public var ownId: String {
        let it = switch self { case .video(let address): address; case .magnet(let m): m?.infoHash ?? "" }
        return Self.mark + SHA256.hash(data: Data(it.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static let mark = "pasted:"
    public static func isOwnId(_ id: String) -> Bool { id.hasPrefix(mark) }

    /// The file's own name in a video's address; nil where it has none.
    public static func fileName(_ address: String) -> String? {
        let last = address.trimmed.substringBefore("#").substringBefore("?").split(separator: "/").dropFirst(2).last.map(String.init)
        return last.map { $0.removingPercentEncoding ?? $0 }?.nilIfBlank
    }
}

/// What a magnet link says: the torrent, its name and where to ask for it.
public struct MagnetLink: Hashable, Sendable {
    public var infoHash: String
    public var name: String?
    public var trackers: [String]

    public init(infoHash: String, name: String? = nil, trackers: [String] = []) { self.infoHash = infoHash; self.name = name; self.trackers = trackers }

    /// A magnet link, or a torrent's bare hash in either spelling.
    init?(_ text: String) {
        let v = text.trimmed
        if let h = Self.hash(v) { self.init(infoHash: h); return }
        guard v.lowercased().hasPrefix("magnet:") else { return nil }
        var hash: String?, name: String?, trackers: [String] = []
        for field in v.substringBefore("#").drop(while: { $0 != "?" }).dropFirst().split(separator: "&") {
            let at = field.firstIndex(of: "=") ?? field.endIndex, raw = field[at...].dropFirst().replacingOccurrences(of: "+", with: " ")
            let value = raw.removingPercentEncoding ?? raw
            switch field[..<at] {
            case "xt":
                guard hash == nil, let r = value.range(of: "urn:btih:", options: .caseInsensitive) else { break }
                hash = Self.hash(String(value[r.upperBound...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }))
            case "dn": if name == nil { name = value.nilIfBlank }
            case "tr": if !value.isEmpty { trackers.append(value) }
            default: break
            }
        }
        guard let hash else { return nil }
        self.init(infoHash: hash, name: name, trackers: trackers)
    }

    /// The forty hex digits, from them or from the thirty-two letters some write instead.
    static func hash(_ s: String) -> String? {
        if s.wholeMatch(of: /[0-9a-fA-F]{40}/) != nil { return s.lowercased() }
        guard s.wholeMatch(of: /[a-zA-Z2-7]{32}/) != nil else { return nil }
        var out = "", held = 0, bits = 0
        for c in s.uppercased().utf8 {
            held = held << 5 | Int(c >= 65 ? c - 65 : c - 24)
            bits += 5
            while bits >= 4 { bits -= 4; out.append(String(held >> bits & 15, radix: 16)); held &= (1 << bits) - 1 }
        }
        return out
    }

    /// The release's name read as a person would say it: "Dune · 2021 · 1080p" (cleanReleaseName).
    public struct Reading: Hashable, Sendable {
        public var title: String
        public var year: Int?, season: Int?, episode: Int?
        public var resolution: String?
    }

    /// Which episode a file is by its name alone; "S01E02.mkv" names no title.
    public static func episode(ofFile path: String) -> (season: Int?, episode: Int?) {
        let p = PTT.parse(JSHaystack(path.split(separator: "/").last.map(String.init) ?? path))
        return (p.season, p.episode)
    }

    public var reading: Reading? {
        guard let name else { return nil }
        let p = PTT.parse(JSHaystack(name)), title = String(decoding: p.title, as: UTF16.self).trimmed
        return title.isEmpty ? nil : Reading(title: title, year: p.year, season: p.season, episode: p.episode, resolution: p.resolution)
    }

    /// The name with its dots and brackets gone, where nothing could be read of it.
    public var plainName: String? {
        guard var n = name else { return nil }
        for (what, with) in [("(?i)\\.[a-z0-9]{2,4}$", ""), ("\\[[^\\]]*\\]", " "), ("[._]+", " "), ("\\s+", " ")] {
            n = n.replacingOccurrences(of: what, with: with, options: .regularExpression)
        }
        n = n.trimmed
        return n.isEmpty ? nil : n.count > 70 ? n.prefix(67).trimmingCharacters(in: .whitespaces) + "…" : n
    }

    /// The torrent as a source, `file` being the one of its videos to play.
    public func stream(file: TorrentSource.File?) -> AddonStream {
        var s = AddonStream(addonId: "", addonName: "")
        s.infoHash = infoHash
        s.fileIdx = file.map { Double($0.index) }
        s.sources = trackers.map { "tracker:" + $0 }
        s.title = name
        if let f = file?.path.split(separator: "/").last.map(String.init) ?? name {
            var h = AddonStream.BehaviorHints()
            h.filename = f
            s.behaviorHints = h
        }
        return s
    }
}

extension TorrentSource {
    /// The videos in it, the largest first.
    public static func videos(_ files: [File]) -> [File] { files.filter { video.test(JSHaystack($0.path)) }.stableSorted { $0.length > $1.length } }
}

/// The title a pasted torrent belongs to.
public struct MagnetMatch: Hashable, Sendable {
    public var meta: Meta
    public var season: Int?, episode: Int?
}

extension Browsing {
    /// By the name the release has, among Cinemeta's films and shows (resolveMagnetMeta). A season alone
    /// already says it is a show: a pack of a whole season names no episode.
    public func title(of link: MagnetLink) async -> MagnetMatch? {
        guard let r = link.reading, r.title.count >= 2 else { return nil }
        async let f = try? cinemeta.search("movie", r.title), s = try? cinemeta.search("series", r.title)
        let films = await f ?? [], shows = await s ?? [], ofShow = r.season != nil
        guard let best = magnetBest(ofShow ? shows : films, r.title, r.year) ?? magnetBest(ofShow ? films : shows, r.title, r.year) else { return nil }
        return MagnetMatch(meta: best, season: r.season, episode: r.episode)
    }
}

/// pickBestMeta: the same name, else one that begins or holds the other; the year tells namesakes apart.
func magnetBest(_ list: [Meta], _ title: String, _ year: Int?) -> Meta? {
    let want = plainLetters(title)
    guard !want.isEmpty else { return nil }
    var best: (meta: Meta, score: Int)?
    for m in list {
        let name = plainLetters(m.name)
        if name.isEmpty { continue }
        var score = name == want ? 100 : name.hasPrefix(want) || want.hasPrefix(name) ? 60 : name.contains(want) || want.contains(name) ? 30 : -1
        if score < 0 { continue }
        if let year, let its = m.releaseInfo.flatMap({ Int($0.prefix(4)) }) { score += its == year ? 20 : abs(its - year) <= 1 ? 8 : 0 }
        if score > best?.score ?? -1 { best = (m, score) }
    }
    return best?.meta
}

/// Latin letters and digits alone, a space between words.
func plainLetters(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression).trimmed }
