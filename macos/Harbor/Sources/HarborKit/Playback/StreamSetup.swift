import Foundation

// How a source is handed to mpv (src-tauri/src/mpv.rs, mpv_http.rs): the headers it wants, how
// much is read ahead, how long a silent connection is waited on, and what the profile's settings
// add to that.

/// What about a stream decides how mpv is set up for it.
public struct StreamOpening: Hashable, Sendable {
    public var url: String
    public var headers: [String: String]
    public var live: Bool
    /// 4K, a remux or a very large file (startup-profile.ts).
    public var highBitrate: Bool
    /// From a playlist anyone may have written: what it leads to must be on the network too, and
    /// never a file of this Mac.
    public var networkOnly: Bool

    public init(url: String, headers: [String: String] = [:], live: Bool = false, highBitrate: Bool = false, networkOnly: Bool = false) {
        self.url = url; self.headers = headers; self.live = live; self.highBitrate = highBitrate; self.networkOnly = networkOnly
    }
}

public enum StreamSetup {
    /// What hosts see unless the source names another; some answer browsers and players differently.
    public static let userAgent = "VLC/3.0.20 LibVLC/3.0.20"

    /// One header as mpv's string list wants it: a comma in a value would end the entry.
    public static func headerField(_ name: String, _ value: String) -> String {
        "\(name): \(value)".replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ",", with: "\\,")
    }

    public static func http(_ headers: [String: String]) -> (userAgent: String, fields: [String]) {
        var agent = userAgent
        var fields: [String] = []
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) {
            // A line break would add a header of its own.
            guard !k.contains(where: \.isNewline), !v.contains(where: \.isNewline) else { continue }
            if k.lowercased() == "user-agent" { agent = v } else { fields.append(headerField(k, v)) }
        }
        return (agent, fields)
    }

    /// On this Mac or its network: a server that may think for minutes before its first byte.
    public static func isLocalNetwork(_ url: String) -> Bool {
        guard let host = URLComponents(string: url)?.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")),
              url.contains("://") else { return false }
        if host == "localhost" || host == "::1" { return true }
        // Four numbers only: "10.example.com" is someone's server.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard parts.count == 4, host.filter({ $0 == "." }).count == 3 else { return false }
        return parts[0] == 127 || parts[0] == 10 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    /// Set before every file, so nothing of the last one's stays.
    public static func options(_ s: StreamOpening, memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> [(String, String)] {
        let (agent, fields) = http(s.headers)
        let kinds = s.networkOnly ? "protocol_whitelist=[http,https,httpproxy,tls,tcp,crypto,data,udp,rtp,rtsp,rtmp,rtmps,rtmpt,srt,mmsh,mmst]" : ""
        var o = [("user-agent", agent), ("http-header-fields", fields.joined(separator: ","))]
        if s.live {
            o += [
                ("cache-secs", "30"), ("cache-pause-wait", "1"), ("demuxer-max-bytes", "64MiB"), ("demuxer-max-back-bytes", "16MiB"),
                ("demuxer-readahead-secs", "20"), ("network-timeout", "60"),
                ("stream-lavf-o", "reconnect=1,reconnect_delay_max=5,reconnect_on_network_error=1"),
                ("demuxer-lavf-o", "http_seekable=0,http_persistent=0" + (kinds.isEmpty ? "" : ",\(kinds)")), ("stream-buffer-size", "16MiB"),
                // A channel plays all day: the cheap scalers.
                ("scale", "bilinear"), ("dscale", "bilinear"), ("cscale", "bilinear"), ("deband", "no"),
                ("correct-downscaling", "no"), ("linear-downscaling", "no"), ("sigmoid-upscaling", "no"),
                ("hdr-compute-peak", "no"), ("interpolation", "no"),
            ]
            return o
        }
        let high = s.highBitrate, whole = steadyBytes(memory: memory)
        o += [
            ("cache-secs", high ? "45" : "30"), ("cache-pause-wait", high ? "2" : "1"),
            ("demuxer-max-bytes", mib(min((high ? 256 : 128) << 20, whole.ahead))), ("demuxer-max-back-bytes", mib(min((high ? 64 : 32) << 20, whole.back))),
            ("demuxer-readahead-secs", high ? "45" : "30"),
            // How long a silent connection is waited on before reconnecting.
            ("network-timeout", isLocalNetwork(s.url) ? "600" : "20"),
            // No reconnect_streamed: on encrypted HLS every segment's normal end would be retried.
            ("stream-lavf-o", "reconnect=1,reconnect_on_network_error=1,reconnect_on_http_error=429,reconnect_delay_max=10,reconnect_delay_total_max=60"),
            ("demuxer-lavf-o", kinds), ("stream-buffer-size", high ? "32MiB" : "16MiB"),
        ]
        return o
    }

    /// A sixteenth of the memory, 256 MB to 1 GB: three quarters ahead, a quarter behind (buffer-profile.ts).
    private static func steadyBytes(memory: UInt64) -> (ahead: Int, back: Int) {
        let total = memory == 0 ? 256 << 20 : Int(min(1 << 30, max(256 << 20, memory / 16)))
        return (total * 3 / 4, total - total * 3 / 4)
    }
    private static func mib(_ bytes: Int) -> String { bytes % (1 << 30) == 0 ? "\(bytes >> 30)GiB" : "\(Int((Double(bytes) / 1_048_576).rounded()))MiB" }

    /// Once the picture is there, five minutes are read ahead, so a weak or uneven connection is bridged.
    public static func steady(highBitrate high: Bool, memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> [(String, String)] {
        let whole = steadyBytes(memory: memory)
        return [
            ("cache-secs", "300"), ("cache-pause-wait", high ? "2" : "1"),
            ("demuxer-max-bytes", mib(whole.ahead)), ("demuxer-max-back-bytes", mib(whole.back)),
            ("demuxer-readahead-secs", "300"), ("stream-buffer-size", high ? "64MiB" : "32MiB"),
        ]
    }

    private static let highWords = JSRegex(#"(?:^|[^a-z0-9])(?:2160p?|4320p?|4k|8k|uhd|remux)(?:[^a-z0-9]|$)"#, "i")

    public static func isHighBitrate(_ s: ParsedStream) -> Bool {
        if let size = s.size, size >= 12 * 1_073_741_824 { return true }
        let words = [s.resolution.rawValue, s.source.rawValue, s.parsedTitle, s.stream.title].compactMap { $0 }.joined(separator: " ")
        return s.remux || highWords.test(JSHaystack(words))
    }

    /// The headers a source asks its player to send.
    public static func headers(of s: AddonStream) -> [String: String] {
        let from = s.behaviorHints?.proxyHeaders?["request"]?.object ?? s.behaviorHints?.headers
        var out: [String: String] = [:]
        for (k, v) in from ?? JSON.Object() { if let t = v.text { out[k] = t } }
        return out
    }

    /// The addons whose links are worth resolving once, so that seeking doesn't ask them again
    /// (playback-redirect.ts). Never one that wants headers.
    public static func isRedirectCandidate(_ url: String, headers: [String: String]) -> Bool {
        guard headers.isEmpty, let u = URLComponents(string: url), u.scheme == "https", u.user == nil, u.password == nil, u.port == nil else { return false }
        return ["addon.debridio.com", "sooti.click", "mediafusion.elfhosted.com"].contains(u.host ?? "")
    }
}

/// A torrent as addons name one (magnet.ts, stremio-stream.ts).
public struct TorrentSource: Hashable, Sendable {
    public var infoHash: String
    public var fileIdx: Int?
    public var trackers: [String]

    public init(infoHash: String, fileIdx: Int? = nil, trackers: [String] = []) {
        self.infoHash = infoHash.lowercased(); self.fileIdx = fileIdx; self.trackers = trackers
    }

    /// Nil when the source is no torrent. A link beside the hash plays by the link.
    public init?(_ s: AddonStream) {
        guard let hash = s.infoHash?.trimmed, hash.count == 40, hash.allSatisfy(\.isHexDigit), (s.url ?? "").isEmpty else { return nil }
        self.init(infoHash: hash, fileIdx: s.fileIdx.flatMap { $0 >= 0 ? Int(exactly: $0) : nil }, trackers: Self.trackers(s.sources))
    }

    public var magnet: String { "magnet:?xt=urn:btih:\(infoHash)" }

    static func trackers(_ sources: [String]?) -> [String] {
        (sources ?? []).compactMap { s in
            if s.hasPrefix("tracker:") { return String(s.dropFirst(8)) }
            return ["udp://", "http://", "https://", "ws://", "wss://"].contains(where: s.hasPrefix) ? s : nil
        }
    }

    public struct File: Hashable, Sendable {
        public var index: Int
        public var path: String
        public var length: Int64
        public init(index: Int, path: String, length: Int64) { self.index = index; self.path = path; self.length = length }
    }

    static let video = JSRegex(#"\.(mkv|mp4|m4v|avi|mov|webm|ts|wmv|flv|mpg|mpeg|m2ts)$"#, "i")

    /// The file to play: the one the addon named unless it is another episode's, else the episode
    /// asked for, else (a film) the largest video. Nil when no file is surely the episode.
    public func pick(_ files: [File], episode: EpisodeHint?) -> Int? {
        if let fileIdx {
            guard let at = files.firstIndex(where: { $0.index == fileIdx }) else { return fileIdx }
            return files[EpisodeFile.correctedIndex(files.map(\.path), chosen: at, hint: episode)].index
        }
        let fields = EpisodeFileFields<File>(name: \.path, size: { Double($0.length) }, isVideo: { Self.video.test(JSHaystack($0)) })
        if case .file(let f) = EpisodeFile.pick(files, fileIdx: nil, hint: episode, fields: fields) { return f.index }
        return nil
    }
}

/// Whether the profile lets torrents play from this Mac.
public struct TorrentRules: Hashable, Sendable {
    public var enabled: Bool
    /// By this Mac's own engine, and not only by a server elsewhere.
    public var local: Bool
    public init(enabled: Bool) { self.enabled = enabled; local = enabled }

    /// Off until they are switched on in Settings, as on a fresh install of the released app.
    public init(settings: JSON.Object?) {
        #if os(iOS)
        // The settings are the Mac's as well: a phone plays torrents through a debrid service alone.
        local = false; enabled = false
        #else
        let on = !(settings?.bool("torrentsDisabled") ?? true), remote = RemoteServer(settings: settings)
        local = on && (settings?.bool("directTorrentStream") ?? true) && remote?.strict != true
        enabled = local || on && remote != nil
        #endif
    }

    /// One seeder or none never gets a film started.
    public func allows(_ s: ParsedStream) -> Bool {
        guard enabled, TorrentSource(s.stream) != nil else { return false }
        return s.seeders.map { $0 >= 2 } ?? true
    }
}

/// Where torrent pieces are kept, for how long and how much of them.
public struct TorrentStore: Hashable, Sendable {
    public var folder: String?
    /// 0: gone as soon as the film is closed.
    public var hours: Int
    /// 0: as much as there is.
    public var gigabytes: Int

    public init(settings s: JSON.Object?) {
        folder = s?.string("streamCacheDir")?.trimmed
        if folder?.isEmpty == true { folder = nil }
        hours = max(0, s?.int("streamCacheRetentionHours") ?? 12)
        gigabytes = max(0, s?.int("streamCacheMaxGb") ?? 20)
    }
}

/// What is tried in turn when a source does not start (use-auto-retry.ts): the same link again,
/// then through Harbor's own proxy, then repacked by ffmpeg.
public enum SourceAttempt: Int, Hashable, Sendable {
    case first, again, proxied, repacked

    /// Nil: give up and say so. `refused` is what the server answered: a link that is gone stays
    /// gone however it is asked for, and one that is refused is not mended by repacking it.
    public func next(local: Bool, torrent: Bool, live: Bool, hasEngine: Bool, refused: Int? = nil) -> SourceAttempt? {
        if local { return nil }
        switch self {
        case .first: return .again
        case .again:
            if let refused, (400..<500).contains(refused), refused != 403 { return nil }
            return !torrent && !live && hasEngine ? .proxied : nil
        case .proxied: return refused == nil ? .repacked : nil
        case .repacked: return nil
        }
    }
}

/// An end too early to be the film's own: the connection broke off (playback-end.ts). `cameBack`: the app was stopped
/// for a while, and its server may have let go of it in the last minutes too.
public func endedEarly(positionSec: Double, durationSec: Double?, cameBack: Bool = false) -> Bool {
    guard let d = durationSec, d.isFinite, d > 0 else { return false }
    return positionSec / d < 0.85 || cameBack && d - positionSec > 15
}
