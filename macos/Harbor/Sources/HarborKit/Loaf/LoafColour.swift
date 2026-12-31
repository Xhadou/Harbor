import Foundation

/// A colour in OKLab, where equal steps look equally large.
public struct LoafColour: Sendable, Equatable {
    public var l, a, b: Double

    public init(_ l: Double, _ a: Double, _ b: Double) { (self.l, self.a, self.b) = (l, a, b) }
    init(light: Double, chroma: Double, hue: Double) { self.init(light, chroma * cos(hue * .pi / 180), chroma * sin(hue * .pi / 180)) }

    /// From sRGB, 0 to 255.
    init(red: UInt8, green: UInt8, blue: UInt8) {
        func linear(_ v: UInt8) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        self.init(0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s)
    }

    var chroma: Double { hypot(a, b) }
    var hue: Double { (atan2(b, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360) }

    /// In sRGB, 0 to 1.
    public var rgb: (red: Double, green: Double, blue: Double) {
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3), y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3), z = pow(l - 0.0894841775 * a - 1.291485548 * b, 3)
        func shown(_ v: Double) -> Double { min(1, max(0, v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055)) }
        return (shown(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z), shown(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z), shown(-0.0041960863 * x - 0.7034186147 * y + 1.707614701 * z))
    }

    func mixed(_ other: LoafColour, _ t: Double) -> LoafColour { .init(l + (other.l - l) * t, a + (other.a - a) * t, b + (other.b - b) * t) }
}

/// The light a film throws: its hue, and how much colour it has at all (0 is a film in black and white).
public struct LoafLight: Sendable, Equatable {
    public let hue, strength: Double

    public init(hue: Double, strength: Double) { (self.hue, self.strength) = (hue, strength) }

    /// The size a picture is read at. More would only take longer.
    public static let sample = (width: 24, height: 20)

    /// The colour people would name in a picture: the vivid one rather than the one that covers most of it. Skin and
    /// old paper are in nearly every one, so they only win where little else is there. `rgba` is four bytes a pixel.
    public init(rgba: [UInt8]) {
        let bins = 36
        var weights = [Double](repeating: 0, count: bins), seen: [(hue: Double, weight: Double)] = [], sum = 0.0
        seen.reserveCapacity(rgba.count / 4)
        for i in stride(from: 0, to: rgba.count - 3, by: 4) {
            let c = LoafColour(red: rgba[i], green: rgba[i + 1], blue: rgba[i + 2]), h = c.hue
            sum += c.chroma
            let skin = Self.apart(h, 52) < 18 && c.chroma < 0.13 ? 0.45 : 1
            let w = pow(c.chroma, 1.5) * Self.step(0.12, 0.3, c.l) * (1 - Self.step(0.9, 1, c.l)) * skin
            weights[Int(h / 360 * Double(bins)) % bins] += w
            seen.append((h, w))
        }
        func around(_ i: Int) -> Double { (-2...2).reduce(0) { $0 + weights[(i + $1 + bins) % bins] * (1 - Double(abs($1)) / 3) } }
        var best = 0
        for i in 1..<bins where around(i) > around(best) { best = i }
        let peak = (Double(best) + 0.5) / Double(bins) * 360
        var x = 0.0, y = 0.0
        for s in seen where Self.apart(s.hue, peak) < 30 {
            x += s.weight * cos(s.hue * .pi / 180)
            y += s.weight * sin(s.hue * .pi / 180)
        }
        self.init(hue: (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360), strength: seen.isEmpty ? 0 : Self.step(0.008, 0.03, sum / Double(seen.count)))
    }

    private static func apart(_ a: Double, _ b: Double) -> Double { abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180) }
    private static func step(_ from: Double, _ to: Double, _ v: Double) -> Double { let t = min(1, max(0, (v - from) / (to - from))); return t * t * (3 - 2 * t) }
}

/// What the cat is coloured by.
public enum LoafPart: Int, CaseIterable, Sendable { case body, bake, crust, crumb, hole, ink, tongue }

/// The cat's colours in a film's light.
public struct LoafCoat: Sendable, Equatable {
    private let colours: [LoafColour]
    public subscript(part: LoafPart) -> LoafColour { colours[part.rawValue] }

    /// Without a film, or for one without colour.
    public static let silver = LoafCoat(LoafLight(hue: 285, strength: 0))

    /// Not every hue makes a good coat at the same brightness: red has to be deep or it turns to skin, yellow has to
    /// be bright or it turns to mud.
    private static let bodies: [(hue: Double, light: Double, chroma: Double)] = [
        (25, 0.505, 0.128), (55, 0.61, 0.082), (85, 0.695, 0.092), (115, 0.68, 0.1), (150, 0.6, 0.066), (200, 0.6, 0.06), (260, 0.585, 0.076), (305, 0.57, 0.078), (350, 0.535, 0.105),
    ]

    private static func body(_ hue: Double) -> (light: Double, chroma: Double) {
        for (i, from) in bodies.enumerated() {
            let to = bodies[(i + 1) % bodies.count]
            let span = (to.hue - from.hue + 360).truncatingRemainder(dividingBy: 360), into = (hue - from.hue + 360).truncatingRemainder(dividingBy: 360)
            if into < span { let t = into / span; return (from.light + (to.light - from.light) * t, from.chroma + (to.chroma - from.chroma) * t) }
        }
        return (bodies[0].light, bodies[0].chroma)
    }

    public init(_ light: LoafLight) {
        let (l, c) = Self.body(light.hue), k = light.strength
        func dyed(_ darker: Double, _ share: Double, _ silver: Double) -> LoafColour { LoafColour(silver, 0, -0.004).mixed(.init(light: l - darker, chroma: c * share, hue: light.hue), k) }
        func pale(_ at: Double, _ chroma: Double) -> LoafColour { LoafColour(at, 0, -0.002).mixed(.init(light: at, chroma: chroma, hue: light.hue), k) }
        let body = dyed(0, 1, 0.66)
        colours = LoafPart.allCases.map {
            switch $0 {
            case .body: body
            case .bake: dyed(0.15, 1.02, 0.49)
            case .crust: dyed(0.29, 0.72, 0.32)
            case .crumb: pale(0.94, 0.028)
            case .hole: pale(0.81, 0.04)
            case .ink: pale(0.16, 0.024)
            case .tongue: LoafColour(light: 0.64, chroma: 0.1, hue: 25).mixed(body, 0.3)
            }
        }
    }
}
