import Foundation

/// One picture adjustment of Settings › Video tuning, by its mpv option (mpv-tuning.ts).
public struct PictureDial: Sendable, Identifiable {
    public let key: String
    public let label: String
    public let desc: String
    public let range: ClosedRange<Double>
    public let step: Double
    public var id: String { key }

    public static let all: [PictureDial] = [
        .init(key: "brightness", label: trKey("Brightness"), desc: trKey("Lightens or darkens the whole picture."), range: -50...50, step: 1),
        .init(key: "contrast", label: trKey("Contrast"), desc: trKey("Adjusts the difference between dark and light areas."), range: -50...50, step: 1),
        .init(key: "saturation", label: trKey("Saturation"), desc: trKey("Makes colors more vivid or more muted."), range: -50...50, step: 1),
        .init(key: "gamma", label: trKey("Gamma (midtones)"), desc: trKey("Adjusts middle tones to make dark scenes easier to see."), range: -50...50, step: 1),
        .init(key: "sharpen", label: trKey("Sharpen"), desc: trKey("Adds definition to edges. High values can create visible halos."), range: 0...2, step: 0.05),
    ]
}

/// A set of dials picked together; choosing one starts from the plain picture.
public struct PictureLook: Sendable, Identifiable {
    public let label: String
    public let desc: String
    public let values: [String: String]
    public var id: String { label }

    public static let all: [PictureLook] = [
        .init(label: trKey("Brighten dark movies"), desc: trKey("Lifts shadows so the pitch-black scenes are actually watchable."), values: ["gamma": "12", "brightness": "4"]),
        .init(label: trKey("Punchier color"), desc: trKey("Richer, more vivid picture with a touch more contrast."), values: ["saturation": "15", "contrast": "8"]),
        .init(label: trKey("Easy on the eyes"), desc: trKey("Softer and dimmer, kinder for late-night watching."), values: ["brightness": "-4", "gamma": "-6", "saturation": "-5"]),
        .init(label: trKey("Crisp (anime & cartoons)"), desc: trKey("Sharper lines and a little more pop."), values: ["sharpen": "0.6", "saturation": "8"]),
    ]

    /// The changes that put this look on: every dial it doesn't set goes back.
    public var changes: [String: String?] {
        Dictionary(uniqueKeysWithValues: PictureDial.all.map { ($0.key, values[$0.key]) })
    }
}

/// This Mac's video settings as mpv options, in the order the current app gives them: quality,
/// dials, buffer, then the lines typed under mpv.conf, whose keys win.
public struct VideoTuning: Sendable {
    public let hwdec: String
    public let options: [(String, String)]

    public init(settings: JSON.Object?, memory: Int = Int(ProcessInfo.processInfo.physicalMemory)) {
        let s = settings ?? JSON.Object()
        hwdec = switch s.string("mpvHwdec") {
        case "off": "no"
        default: "videotoolbox"
        }
        var out: [(String, String)] = []
        switch s.string("mpvQuality") {
        case "performance":
            out += [("scale", "bilinear"), ("cscale", "bilinear"), ("dscale", "bilinear"), ("dither", "no"), ("deband", "no"),
                    ("vd-lavc-fast", "yes"), ("interpolation", "no"), ("hdr-compute-peak", "no")]
        case "quality":
            out += [("scale", "ewa_lanczossharp"), ("cscale", "ewa_lanczossharp"), ("dscale", "mitchell"), ("deband", "yes"), ("deband-iterations", "2"),
                    ("dither-depth", "auto"), ("correct-downscaling", "yes"), ("linear-downscaling", "yes"), ("sigmoid-upscaling", "yes"), ("hdr-compute-peak", "yes")]
        default: break
        }
        if s.bool("mpvForceYuv420p") == true { out.append(("vf", "format=yuv420p")) }
        for (key, value) in s["mpvTweaks"]?.object ?? JSON.Object() {
            if Self.tweaks.contains(key), let v = value.text, !v.isEmpty { out.append((key, v)) }
        }
        out += Self.buffer(s.string("mpvBufferSize"), memory: memory)
        let own = Self.lines(s.string("mpvExtraOptions") ?? "")
        let keys = Set(own.map(\.0))
        options = out.filter { !keys.contains($0.0) } + own
    }

    public static let linesField = "mpvExtraOptions"
    static let tweaks = Set(PictureDial.all.map(\.key) + ["tone-mapping"])

    /// Automatic keeps the player's own cache; the others are held to an eighth of the memory.
    static func buffer(_ size: String?, memory: Int) -> [(String, String)] {
        let mib = 1 << 20
        let (cache, ahead, bytes, back, wait): (Int, Int, Int, Int, Int)
        switch size {
        case "small": (cache, ahead, bytes, back, wait) = (60, 20, 150, 32, 0)
        case "medium": (cache, ahead, bytes, back, wait) = (300, 120, 512, 64, 4)
        case "large": (cache, ahead, bytes, back, wait) = (600, 600, 1024, 128, 10)
        case "max": (cache, ahead, bytes, back, wait) = (1800, 1800, 2048, 256, 20)
        default: return []
        }
        let cap = min(2048, max(256, memory / 8 / mib)), total = bytes + back
        let front = total <= cap ? bytes : max(1, bytes * cap / total)
        return [
            ("cache-secs", "\(cache)"), ("demuxer-readahead-secs", "\(ahead)"), ("demuxer-max-bytes", "\(front)MiB"),
            ("demuxer-max-back-bytes", "\(total <= cap ? back : max(0, cap - front))MiB"), ("cache-pause-wait", "\(wait)"),
        ]
    }

    /// Lines of mpv.conf: "key=value", or a bare "key" for yes. What would write the disk cache,
    /// run a script or open a socket is left out.
    public static func lines(_ text: String) -> [(String, String)] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { return nil }
            if line.hasPrefix("--") { line.removeFirst(2) }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let key = parts.first?.lowercased(), !key.isEmpty, !kept.contains(key) else { return nil }
            var value = parts.count > 1 ? parts[1] : "yes"
            if value.count > 1, let q = value.first, q == "\"" || q == "'", value.last == q { value = String(value.dropFirst().dropLast()) }
            return (key, value)
        }
    }

    private static let kept: Set<String> = [
        "cache-on-disk", "cache-dir", "demuxer-cache-dir", "script", "scripts", "scripts-append", "script-opts", "load-scripts", "osc",
        "input-ipc-server", "input-ipc-client", "include", "config", "config-dir", "input-conf", "vo", "wid", "ytdl", "terminal", "idle",
    ]
}

/// How the profile wants its sound, as mpv properties that can change while a film plays.
public struct SoundLook: Hashable, Sendable {
    public var normalize = false
    public var stereo = false
    public var profile = "off"
    public var device = ""

    public init(settings: JSON.Object?) {
        guard let s = settings else { return }
        normalize = s.bool("audioNormalize") ?? false
        stereo = s.bool("mpvDownmixStereo") ?? false
        profile = s.string("audioProfile") ?? "off"
        device = s.string("audioDevice") ?? ""
    }

    public var properties: [(String, String)] {
        var filters: [String] = []
        switch profile {
        case "bass": filters.append("lavfi=[bass=g=7:f=110:w=0.6]")
        case "voice": filters.append("lavfi=[equalizer=f=300:t=q:w=1:g=-3,equalizer=f=2800:t=q:w=1:g=5]")
        case "bass-reduce": filters.append("lavfi=[bass=g=-8:f=110:w=0.6]")
        case "night": filters.append("lavfi=[acompressor=ratio=3:threshold=-20dB:attack=20:release=300:makeup=4dB]")
        default: break
        }
        if normalize { filters.append("dynaudnorm=f=500:g=31:p=0.9:m=4:b=1") }
        return [
            ("af", filters.joined(separator: ",")),
            ("audio-channels", stereo ? "stereo" : "auto-safe"),
            ("audio-device", device.isEmpty ? "auto" : device),
        ]
    }
}
