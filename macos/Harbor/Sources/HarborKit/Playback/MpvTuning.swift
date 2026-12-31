import Foundation

/// What Settings › Player adds to mpv's own defaults (mpv-tuning.ts, buffer-profile.ts,
/// disk-cache.ts), and the Advanced box's free-form options.
public struct MpvTuning: Sendable {
    /// Options mpv takes only before it starts.
    public var atStart: [(String, String)] = []
    /// Set before every file, after `StreamSetup.options`, so these win.
    public var perFile: [(String, String)] = []
    /// What the viewer set by hand; the app leaves those alone from then on.
    public var ownKeys: Set<String> = []
    public var diskCache: DiskCache?
    /// How much is read ahead is the viewer's own choice, or the disk cache's (mpv.ts, hasCustomBufferPolicy).
    public var ownsBuffer: Bool { diskCache != nil || perFile.contains { Self.bufferKey.test($0.0) } }
    private static let bufferKey = JSRegex(#"^(?:cache(?:-[\w-]+)?|demuxer-(?:max|readahead)[\w-]*|stream-buffer-size)$"#, "i")

    public struct DiskCache: Hashable, Sendable {
        /// Empty: the app's own cache folder.
        public var folder: String
        public var maxBytes: Int64
    }

    public init() {}

    public init(settings s: JSON.Object?, memory: UInt64 = ProcessInfo.processInfo.physicalMemory, anime4k: Bool = false) {
        guard let s else { return }
        var quality = Self.quality[s.string("mpvQuality") ?? "balanced"] ?? []
        // mpv scales after the shaders: a bilinear kernel would undo Anime4K's work.
        if anime4k { quality.removeAll { $0.1 == "bilinear" } }
        perFile += quality
        switch s.string("mpvHwdec") {
        case "on": perFile.append(("hwdec", "yes"))
        case "off": perFile.append(("hwdec", "no"))
        default: break
        }
        if s.bool("mpvForceYuv420p") == true { perFile.append(("vf", "format=yuv420p")) }
        perFile += BufferSize(settings: s).options(memory: memory)
        if s.bool("mpvDownmixStereo") == true { perFile.append(("audio-channels", "stereo")) }
        for (k, v) in s.object("mpvTweaks") ?? JSON.Object() {
            if let v = v.text, !v.isEmpty { perFile.append((k, v)) }
        }
        var scripts: [String] = [], scriptOptions: [String] = []
        for (k, v) in Self.lines(s.string("mpvExtraOptions") ?? "") {
            ownKeys.insert(k.lowercased())
            switch k.lowercased() {
            case "scripts", "load-script": if !v.isEmpty { scripts.append(v) }
            case "script-opts": if !v.isEmpty { scriptOptions.append(v) }
            case "load-scripts": if !v.isEmpty { atStart.append((k, v)) }
            default: perFile.append((k, v))
            }
        }
        if !scripts.isEmpty { atStart.append(("scripts", scripts.joined(separator: ":"))) }
        if !scriptOptions.isEmpty { atStart.append(("script-opts", scriptOptions.joined(separator: ","))) }
        if s.bool("playerDiskCache") == true {
            let gb = s.double("playerDiskCacheMaxGb").flatMap { $0 > 0 ? min(100, $0) : nil } ?? 5
            let bytes = min(max(Int64(gb * 1_073_741_824), 512 << 20), 100 << 30)
            diskCache = DiskCache(folder: s.string("playerDiskCacheDir")?.trimmed ?? "", maxBytes: bytes)
        }
    }

    /// The disk cache's options for `folder`: three quarters ahead, a quarter behind.
    public static func options(_ c: DiskCache, folder: String) -> [(String, String)] {
        let ahead = c.maxBytes / 4 * 3
        return [
            ("demuxer-cache-dir", folder), ("cache-on-disk", "yes"), ("demuxer-max-bytes", String(ahead)),
            ("demuxer-max-back-bytes", String(c.maxBytes - ahead)), ("demuxer-readahead-secs", "1800"), ("cache-secs", "1800"),
        ]
    }

    private static let quality: [String: [(String, String)]] = [
        "performance": [
            ("scale", "bilinear"), ("cscale", "bilinear"), ("dscale", "bilinear"), ("dither", "no"), ("deband", "no"),
            ("vd-lavc-fast", "yes"), ("interpolation", "no"), ("hdr-compute-peak", "no"),
        ],
        "quality": [
            ("scale", "ewa_lanczossharp"), ("cscale", "ewa_lanczossharp"), ("dscale", "mitchell"), ("deband", "yes"),
            ("deband-iterations", "2"), ("dither-depth", "auto"), ("correct-downscaling", "yes"), ("linear-downscaling", "yes"),
            ("sigmoid-upscaling", "yes"), ("hdr-compute-peak", "yes"),
        ],
    ]

    /// "key=value", "--key=value" or "key value", one a line; `#` and `//` start a comment. What
    /// the app keeps to itself is left out.
    public static func lines(_ raw: String) -> [(String, String)] {
        raw.split(whereSeparator: \.isNewline).compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { return nil }
            let cut = line.firstIndex(of: "=") ?? line.firstIndex(where: \.isWhitespace)
            var key = (cut.map { String(line[..<$0]) } ?? line).trimmingCharacters(in: .whitespaces)
            while key.hasPrefix("-") { key.removeFirst() }
            var value = cut.map { String(line[line.index(after: $0)...]).trimmingCharacters(in: .whitespaces) } ?? "yes"
            if value.count > 1, let q = value.first, q == "\"" || q == "'", value.last == q { value = String(value.dropFirst().dropLast()) }
            return key.isEmpty || kept.contains(key.lowercased()) ? nil : (key, value)
        }
    }

    private static let kept: Set<String> = [
        // The disk cache has a switch of its own, with a limit.
        "cache-on-disk", "cache-dir", "demuxer-cache-dir",
        // Harbor's window is the only one, and it draws through the render API.
        "vo", "wid", "idle", "ytdl",
        // Other files, and a door into the player.
        "include", "config", "config-dir", "input-conf", "input-ipc-server", "input-ipc-client", "log-file", "terminal",
    ]

    enum BufferSize: String {
        case auto, small, medium, large, max

        private static let mib: Double = 1_048_576

        init(settings s: JSON.Object?) {
            self = s?.string("mpvBufferSize").flatMap(BufferSize.init(rawValue:)) ?? (s?.bool("mpvBufferBoost") == true ? .large : .auto)
        }

        /// Seconds cached, seconds read ahead, megabytes ahead and behind, and the wait before playing on after it ran out: a film starts at once.
        var numbers: (cache: Int, ahead: Int, max: Double, back: Double, wait: Int)? {
            switch self {
            case .auto: nil
            case .small: (60, 20, 150, 32, 0)
            case .medium: (300, 120, 512, 64, 4)
            case .large: (600, 600, 1024, 128, 10)
            case .max: (1800, 1800, 2048, 256, 20)
            }
        }

        func options(memory: UInt64) -> [(String, String)] {
            guard var n = numbers else { return [] }
            // An eighth of the memory at most, and never over 2 GB.
            let cap = memory == 0 ? 512 : min(2048, Swift.max(256, (Double(memory) / 8 / Self.mib).rounded(.down)))
            let total = n.max + n.back
            if total > cap {
                n.max = Swift.max(1, (n.max * cap / total).rounded(.down))
                n.back = Swift.max(0, cap - n.max)
            }
            return [
                ("cache-secs", String(n.cache)), ("demuxer-max-bytes", "\(Int(n.max))MiB"), ("demuxer-max-back-bytes", "\(Int(n.back))MiB"),
                ("demuxer-readahead-secs", String(n.ahead)), ("cache-pause-initial", "no"), ("cache-pause-wait", String(n.wait)),
            ]
        }
    }
}
