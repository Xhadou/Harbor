import Foundation

/// How much of a film is held in memory, for Settings › Video tuning to say (buffer-profile.ts).
public struct BufferProfile: Equatable, Sendable {
    /// Seconds read ahead, and played only once they are there.
    public var ahead: Int
    public var wait: Int
    /// Bytes held, ahead and behind together.
    public var bytes: Int
    /// Less than the size asks for: the computer hasn't the memory.
    public var capped = false

    private static let mib = 1 << 20, gib = 1 << 30

    /// What the setting comes to on a computer with this much memory (0: not known).
    public init(settings s: JSON.Object?, memory: UInt64 = ProcessInfo.processInfo.physicalMemory) {
        let memory = Int(clamping: memory)
        guard let n = MpvTuning.BufferSize(settings: s).numbers else {
            self.init(ahead: 300, wait: 1, bytes: memory <= 0 ? 256 * Self.mib : min(Self.gib, max(256 * Self.mib, memory / 16)))
            return
        }
        let cap = memory <= 0 ? 512 * Self.mib : min(2 * Self.gib, max(256 * Self.mib, memory / 8))
        let whole = Int(n.max + n.back) * Self.mib
        self.init(ahead: n.ahead, wait: n.wait, bytes: min(whole, cap), capped: whole > cap)
    }

    init(ahead: Int, wait: Int, bytes: Int, capped: Bool = false) {
        self.ahead = ahead; self.wait = wait; self.bytes = bytes; self.capped = capped
    }

    /// "1 GB", "1.1 GB", "640 MB".
    public var size: String {
        guard bytes >= Self.gib else { return "\(Int((Double(bytes) / Double(Self.mib)).rounded())) MB" }
        return bytes % Self.gib == 0 ? "\(bytes / Self.gib) GB" : String(format: "%.1f GB", Double(bytes) / Double(Self.gib))
    }
}

extension MpvTuning {
    /// What Settings' choices come to, one mpv option a line, without the viewer's own lines (compileMpvOptions).
    public static func generated(_ settings: JSON.Object?, memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> String {
        var s = settings ?? JSON.Object()
        s["mpvExtraOptions"] = nil
        var o = MpvTuning(settings: s, memory: memory).perFile
        if let d = s.string("audioDevice"), !d.isEmpty, d != "auto" { o.append(("audio-device", d)) }
        if s.string("playerDisplayPanel") == "oled", s.bool("playerHdrToSdr") ?? true { o.append(("target-contrast", "inf")) }
        return o.map { "\($0.0)=\($0.1)" }.joined(separator: "\n")
    }

    private static let risk = JSRegex(#"^(scripts?|load-script|input-cmdlist|ytdl-raw-options)$"#, "i")

    /// The keys among the viewer's lines that load scripts or reach outside. Those that would let
    /// others into the player are left out before mpv sees them, so nothing has to be said of them.
    public static func risky(_ raw: String) -> [String] { lines(raw).map(\.0).filter { risk.test($0) } }
}

/// A tone-mapping curve as Settings draws it: how bright a highlight comes out (mpv-panel/dials.tsx).
public enum ToneCurve {
    static let peak = 2.5

    /// 33 points from the darkest to the brightest, each 0 to 1.
    public static func points(_ kind: String) -> [Double] { (0...32).map { min(max(y(kind, Double($0) / 32), 0), 1) } }

    static func y(_ kind: String, _ u: Double) -> Double {
        let v = u * peak
        switch kind {
        case "reinhard": return v / (v + 1) / (peak / (peak + 1))
        case "hable":
            let f = { (n: Double) in (n * (0.15 * n + 0.05) + 0.004) / (n * (0.15 * n + 0.5) + 0.06) - 0.02 / 0.3 }
            return f(v) / f(peak)
        case "mobius": return mobius(v, 0.3)
        case "spline": return mobius(v, 0.15)
        default: return mobius(v, 0.5)
        }
    }

    /// Straight up to `j`, then bent so that the brightest comes out as white.
    private static func mobius(_ v: Double, _ j: Double) -> Double {
        guard v > j else { return v }
        let a = -j * j * (peak - 1) / (j * j - 2 * j + peak), b = (j * j - 2 * j * peak + peak) / (peak - 1)
        return (b * b + 2 * b * j + j * j) / (b - a) * (v + a) / (v + b)
    }
}
