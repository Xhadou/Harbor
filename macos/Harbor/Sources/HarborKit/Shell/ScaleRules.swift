import CoreGraphics

/// How large the interface is drawn (hotkeys.ts `globalUiScaleUp`, App.tsx `setUiScale`).
public enum ScaleRules {
    public static let least = 0.8, most = 1.6, step = 0.05

    public static func clamped(_ k: Double) -> Double { k.isFinite && k > 0 ? min(most, max(least, (k * 100).rounded() / 100)) : 1 }
    public static func stepped(_ k: Double, by n: Int) -> Double { clamped(clamped(k) + Double(n) * step) }

    /// What a window of this size takes of it: enlarged pages keep the room the smallest window has.
    public static func fitting(_ k: Double, _ window: CGSize, least room: CGSize = CGSize(width: 640, height: 480)) -> Double {
        k <= 1 ? k : max(1, min(k, window.width / room.width, window.height / room.height))
    }

    public static func text(_ k: Double) -> String { "\(Int((k * 100).rounded()))%" }
}
