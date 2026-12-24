import Foundation

/// A colour as the picker moves it: hue in degrees, the other two 0...1 (color-picker.tsx).
public struct ColourMix: Hashable, Sendable {
    public var hue, saturation, brightness: Double

    public init(hue: Double, saturation: Double, brightness: Double) {
        self.hue = min(360, max(0, hue)); self.saturation = min(1, max(0, saturation)); self.brightness = min(1, max(0, brightness))
    }

    /// Black for what isn't "#rrggbb".
    public init(_ hex: String) {
        let n = Self.whole(hex).flatMap { Int($0.dropFirst(), radix: 16) } ?? 0
        let r = Double(n >> 16 & 255) / 255, g = Double(n >> 8 & 255) / 255, b = Double(n & 255) / 255
        let most = max(r, g, b), d = most - min(r, g, b)
        var h = 0.0
        if d > 0 { h = most == r ? (g - b) / d : most == g ? (b - r) / d + 2 : (r - g) / d + 4 }
        self.init(hue: (h < 0 ? h + 6 : h) * 60, saturation: most == 0 ? 0 : d / most, brightness: most)
    }

    public var hex: String {
        func part(_ n: Double) -> Double {
            let k = (n + hue / 60).truncatingRemainder(dividingBy: 6)
            return brightness - brightness * saturation * max(0, min(k, 4 - k, 1))
        }
        return "#" + [part(5), part(3), part(1)].map { v in
            let s = String(Int((v * 255).rounded()), radix: 16)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }

    /// The colour as typed, once it is whole: "#rrggbb" in small letters.
    public static func whole(_ typed: String) -> String? {
        let t = typed.trimmed.lowercased(), hex = t.hasPrefix("#") ? t : "#" + t
        return hex.wholeMatch(of: /#[0-9a-f]{6}/) != nil ? hex : nil
    }

    /// `hex` read again, keeping the hue and saturation a grey or black doesn't have.
    public func follow(_ hex: String) -> ColourMix {
        if self.hex == hex.lowercased() { return self }
        var next = ColourMix(hex)
        if next.saturation == 0 || next.brightness == 0 { next.hue = hue }
        if next.brightness == 0 { next.saturation = saturation }
        return next
    }
}
