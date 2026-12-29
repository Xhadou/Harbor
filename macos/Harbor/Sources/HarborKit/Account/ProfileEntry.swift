import Foundation

/// Entering the app as a profile (profile-entry.ts). One move of the camera, in the dark: the window
/// goes black round the chosen picture as it comes to the middle, thin strands of light in its own
/// colours shoot out of it, the camera pushes in and the strands streak past; at the hit the frame
/// flashes, the black lifts, and the app is there with the last strands crossing it. The profile
/// changes while the window is black. Choosing on "Who's watching?" plays all of it, a switch from
/// inside the app a shorter cut.
///
/// This is the arithmetic only: when things happen, and what the camera does at any moment.
public struct ProfileEntry: Sendable {
    /// Milliseconds from the press.
    public let appear, gather, rush, fillAt, coverIn, commitAt, flight, uncoverAt, endAt: Double

    private init(appear: Double, gather: Double, rush: Double, coverIn: Double, flight: Double) {
        (self.appear, self.gather, self.rush, self.coverIn, self.flight) = (appear, gather, rush, coverIn, flight)
        fillAt = appear + gather + rush
        // As soon as the black is whole: the new profile's pages get the rest of the push to draw.
        commitAt = coverIn + 20
        uncoverAt = fillAt + (flight * 0.35).rounded()
        endAt = fillAt + flight
    }

    public static let launch = ProfileEntry(appear: 0, gather: 460, rush: 900, coverIn: 440, flight: 1150)
    public static let change = ProfileEntry(appear: 200, gather: 0, rush: 560, coverIn: 300, flight: 700)

    /// The camera starts pushing in.
    public var start: Double { appear + gather }

    // MARK: The camera

    private static let swell = 1.36, power = 1.6
    /// The picture's copy keeps growing this long past the hit, though by then it is not seen.
    private static let tail = 150.0

    /// How far the camera has pushed in when the picture would fill the window (a logarithm).
    public static func depth(size: Double, cover: Double) -> Double { log(cover / (size * swell)) }

    /// How far it has pushed in at `ms`: gathering pace to the hit, then on at that pace and never stopping.
    public func camera(_ depth: Double, _ ms: Double) -> Double {
        if ms <= start { return 0 }
        if ms <= fillAt { return depth * pow((ms - start) / rush, Self.power) }
        let past = ms - fillAt
        return depth + depth * Self.power / rush * past * (1 + 0.35 * past / flight)
    }

    public struct Light: Equatable, Sendable {
        /// The camera's push and its pace a second.
        public var zoom, speed: Double
        /// How black the window is; the strands out of the picture; the ball of light it turns into; the hit; all light together.
        public var cover, ignite, glow, flash, light: Double
        /// The picture turning into the strands: its bright parts flare, its columns are drawn out, they
        /// narrow, they leave its colours for the palette's; and whether it is drawn here at all.
        public var flare, stretch, comb, tint, shown: Double
    }

    public func light(_ depth: Double, _ ms: Double) -> Light {
        func at(_ from: Double, _ to: Double) -> Double { smooth(start + rush * from, start + rush * to, ms) }
        return Light(
            zoom: camera(depth, ms), speed: (camera(depth, ms + 8) - camera(depth, ms - 8)) / 0.016,
            cover: min(smooth(0, coverIn, ms), 1 - smooth(fillAt + 40, fillAt + flight * 0.5, ms)),
            ignite: smooth(max(0, start - 220), start + rush * 0.4, ms),
            glow: at(0, 0.5) * (1 - smooth(fillAt - 60, fillAt + 220, ms)),
            flash: ms < fillAt ? smooth(fillAt - 90, fillAt, ms) : exp(-(ms - fillAt) / (flight * 0.11)),
            light: 1 - smooth(fillAt + flight * 0.6, endAt, ms),
            flare: smooth(start - 80, start + rush * 0.12, ms) * (1 - at(0.2, 0.42)),
            stretch: pow(at(0.02, 0.3), 2), comb: at(0.2, 0.5), tint: at(0.42, 0.95),
            shown: ms < start ? 0 : 1 - at(0.5, 0.68))
    }

    public struct Disc: Equatable, Sendable {
        public var offset, x, y, size, opacity: Double
    }

    /// The picture's own path: to the middle of the window, then growing by the camera's law. Where the
    /// light draws it too (`merged`), this copy only hands over in the first moments of the push.
    public func disc(x: Double, y: Double, size: Double, cover: Double, merged: Bool = false) -> [Disc] {
        let total = discLasts, held = size * Self.swell, depth = Self.depth(size: size, cover: cover)
        var out: [Disc] = []
        if appear > 0 {
            for i in 0...6 {
                let p = Double(i) / 6
                out.append(Disc(offset: p * appear / total, x: 0, y: 0, size: held * (0.62 + 0.38 * (1 - pow(1 - p, 3))), opacity: min(1, p * 1.6)))
            }
        }
        if gather > 0 {
            for i in (appear > 0 ? 1 : 0)...10 {
                let p = Double(i) / 10, e = p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
                out.append(Disc(offset: (appear + p * gather) / total, x: x * (1 - e), y: y * (1 - e), size: size * (1 + (Self.swell - 1) * e), opacity: 1))
            }
        }
        for i in 1...22 {
            let ms = start + Double(i) / 22 * (rush + Self.tail)
            out.append(Disc(offset: ms / total, x: 0, y: 0, size: held * exp(camera(depth, ms)),
                            opacity: merged ? 1 - smooth(start, start + rush * 0.1, ms) : 1 - smooth(start + rush * 0.22, start + rush * 0.6, ms)))
        }
        return out
    }

    public var discLasts: Double { fillAt + Self.tail }

    // MARK: Colour

    public typealias RGB = SIMD3<Double>
    public static let colours = 6
    private static let blue = RGB(0x60, 0xa5, 0xfa) / 255

    public static func rgb(_ hex: String?) -> RGB? {
        var h = (hex ?? "").trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6, h.allSatisfy(\.isHexDigit), let n = Int(h, radix: 16) else { return nil }
        return RGB(Double(n >> 16 & 255), Double(n >> 8 & 255), Double(n & 255)) / 255
    }

    /// The profile's own colour, or the app's blue.
    public static func colour(_ hex: String?) -> RGB { rgb(hex) ?? blue }

    /// The colours of the light, strongest first: the picture's own distinct ones with the profile's among
    /// them, or the profile's and its near neighbours. A small family that belongs to this profile.
    public static func palette(_ colour: String?, picture: [RGB] = []) -> [RGB] {
        let base = hsl(Self.colour(colour)), found = picture.map(hsl).filter { $0.s > 0.12 }
        var out: [RGB]
        if found.count >= 2 {
            out = [lit(found[0]), lit(found[1]), lit(base)] + found.dropFirst(2).map { lit($0) }
        } else {
            out = [lit(found.first ?? base), lit(base, 0.06)] + [28, -28, 52].map { lit((base.h + $0, base.s, base.l)) }
        }
        var i = 0
        while out.count < colours { out.append(out[i] + (1 - out[i]) * 0.45); i += 1 }
        return Array(out.prefix(colours))
    }

    /// A picture's distinct colours, strongest first: its pixels (RGBA, a byte each) sorted into twelve parts
    /// of the wheel, greys left out.
    public static func colours(in pixels: [UInt8]) -> [RGB] {
        var parts = [(sum: RGB, weight: Double)](repeating: (.zero, 0), count: 12)
        for i in stride(from: 0, to: pixels.count - 3, by: 4) where pixels[i + 3] >= 128 {
            let c = RGB(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let top = c.max(), chroma = top - c.min()
            guard chroma >= 0.12, top >= 0.16 else { continue }
            let part = min(11, Int(hsl(c).h / 30)), weight = 0.2 + chroma
            parts[part].sum += c * weight
            parts[part].weight += weight
        }
        let all = parts.reduce(0) { $0 + $1.weight }
        guard all > 0 else { return [] }
        return parts.filter { $0.weight / all >= 0.03 }.sorted { $0.weight > $1.weight }.prefix(4).map { $0.sum / $0.weight }
    }

    private typealias HSL = (h: Double, s: Double, l: Double)

    private static func hsl(_ c: RGB) -> HSL {
        let top = c.max(), low = c.min(), l = (top + low) / 2, d = top - low
        guard d > 0 else { return (0, 0, l) }
        let h = top == c.x ? ((c.y - c.z) / d).truncatingRemainder(dividingBy: 6) : top == c.y ? (c.z - c.x) / d + 2 : (c.x - c.y) / d + 4
        return ((h * 60 + 360).truncatingRemainder(dividingBy: 360), d / (1 - abs(2 * l - 1)), l)
    }

    /// A colour as light: its hue kept, bright enough to glow and full enough not to grey out.
    private static func lit(_ c: HSL, _ lift: Double = 0) -> RGB {
        let s = min(max(c.s * 1.2 + 0.2, 0.7), 1), l = min(max(c.l + lift, 0.46), 0.6)
        let h = (c.h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let k = (1 - abs(2 * l - 1)) * s, x = k * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = l - k / 2
        let c: RGB = switch Int(h) {
        case 0: [k, x, 0]
        case 1: [x, k, 0]
        case 2: [0, k, x]
        case 3: [0, x, k]
        case 4: [x, 0, k]
        default: [k, 0, x]
        }
        return c + m
    }
}

private func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double {
    let p = min(max((v - a) / (b - a), 0), 1)
    return p * p * (3 - 2 * p)
}
