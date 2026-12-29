import Foundation

/// The frame rate a subtitle was written for, where it isn't the film's (player/subtitle-fps.ts).
public enum SubtitleRate {
    public static let presets: [(label: String, value: Double)] = [
        ("23.976", 24_000 / 1_001), ("24", 24), ("25", 25), ("29.97", 30_000 / 1_001), ("30", 30), ("50", 50), ("59.94", 60_000 / 1_001), ("60", 60),
    ]

    public static func parse(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")
        return Double(t).flatMap { $0.isFinite && (1...240).contains($0) ? $0 : nil }
    }

    public static func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }
    public static func preset(_ v: Double) -> String? { presets.first { same($0.value, v) }?.label }

    /// "23.976", "25", "24.5".
    public static func text(_ v: Double?, digits: Int = 6) -> String {
        guard let v, v.isFinite, v > 0 else { return "-" }
        if let p = preset(v) { return p }
        var s = String(format: "%.\(digits)f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// A subtitle made of pictures has times of its own, which mpv leaves as they are.
    public static func isPictures(_ codec: String?) -> Bool {
        let c = (codec ?? "").uppercased()
        return ["PGS", "HDMV", "DVD_SUB", "DVD SUBTITLE", "DVB", "VOBSUB", "XSUB"].contains { c.contains($0) }
    }

    /// Why it can't be changed now, in the released app's words; nil when it can.
    public static func refusal(hasTrack: Bool, pictures: Bool, second: Bool, synced: Bool, film: Double?) -> String? {
        if !hasTrack { return trKey("Select a subtitle track first.") }
        if pictures { return trKey("Subtitle FPS conversion is only available for text-based subtitles.") }
        if second { return trKey("Subtitle FPS is unavailable while a secondary subtitle is active.") }
        if synced { return trKey("Turn off Auto Sync before changing subtitle FPS.") }
        if film == nil { return trKey("Video FPS is unavailable.") }
        return nil
    }
}
