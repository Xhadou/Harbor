import Foundation

/// How the picture fills the window (use-video-fill.ts): V goes through these, the zoom keys step
/// inside Zoom, and the choice stays for the next film (`cropMode`).
public struct PictureFill: Hashable, Sendable {
    public struct Mode: Hashable, Sendable, Identifiable {
        public var id: String
        public var label: String
        var panscan = "0"
        var aspect = "no"
        var stretch = false
    }

    public static let modes: [Mode] = [
        Mode(id: "fit", label: trKey("Fit")),
        Mode(id: "fill", label: trKey("Fill"), panscan: "1"),
        Mode(id: "stretch", label: trKey("Stretch"), stretch: true),
        Mode(id: "zoom", label: trKey("Zoom")),
        Mode(id: "16:9", label: "16:9", aspect: "16:9"),
        Mode(id: "4:3", label: "4:3", aspect: "4:3"),
        Mode(id: "21:9", label: "21:9", aspect: "21:9"),
        Mode(id: "1.85:1", label: "1.85:1", aspect: "1.85:1"),
        Mode(id: "original", label: "2.39:1", aspect: "2.39:1"),
    ]

    public private(set) var mode: Mode
    /// mpv's own scale: powers of two.
    public private(set) var zoom = 0.0

    public init(settings: JSON.Object? = nil) { mode = Self.named(settings?.string("cropMode") ?? "fit") }

    static func named(_ id: String) -> Mode { modes.first { $0.id == id } ?? modes[0] }

    public mutating func pick(_ id: String) {
        mode = Self.named(id)
        if mode.id != "zoom" { zoom = 0 }
    }

    public mutating func cycle() {
        let i = Self.modes.firstIndex(of: mode) ?? 0
        pick(Self.modes[(i + 1) % Self.modes.count].id)
    }

    /// Small steps: a tenth moved 7% at a time and overshot what an ultrawide needs.
    public mutating func step(_ by: Int) {
        if mode.id != "zoom" { pick("zoom") }
        zoom = min(max(((zoom + Double(by) * 0.025) * 1000).rounded() / 1000, -0.5), 1)
    }

    /// 100, 102, 104… as the player says it.
    public var percent: Int { Int((pow(2, zoom) * 100).rounded()) }

    public var options: [(String, String)] {
        [("panscan", mode.panscan), ("video-aspect-override", mode.aspect), ("keepaspect", mode.stretch ? "no" : "yes"),
         ("video-zoom", String(format: "%.3f", mode.id == "zoom" ? zoom : 0.0))]
    }
}

/// The five dials of the picture (Settings › Player and the player's own panel), kept in `mpvTweaks`.
public struct PictureDials: Hashable, Sendable {
    public struct Dial: Hashable, Sendable, Identifiable {
        public var id: String
        public var label: String
        public var range: ClosedRange<Double>
        public var step: Double
    }

    public static let dials: [Dial] = [
        Dial(id: "brightness", label: trKey("Brightness"), range: -50...50, step: 1),
        Dial(id: "contrast", label: trKey("Contrast"), range: -50...50, step: 1),
        Dial(id: "saturation", label: trKey("Saturation"), range: -50...50, step: 1),
        Dial(id: "gamma", label: trKey("Gamma"), range: -50...50, step: 1),
        Dial(id: "sharpen", label: trKey("Sharpen"), range: 0...2, step: 0.05),
    ]

    public static let looks: [(label: String, values: [String: Double])] = [
        (trKey("Brighten dark movies"), ["gamma": 12, "brightness": 4]),
        (trKey("Punchier color"), ["saturation": 15, "contrast": 8]),
        (trKey("Easy on the eyes"), ["brightness": -4, "gamma": -6, "saturation": -5]),
        (trKey("Crisp (anime & cartoons)"), ["sharpen": 0.6, "saturation": 8]),
    ]

    public var values: [String: Double] = [:]

    public init(values: [String: Double] = [:]) { self.values = values }

    public init(settings: JSON.Object?) {
        let tweaks = settings?.object("mpvTweaks")
        for d in Self.dials {
            if let v = tweaks?[d.id]?.looseDouble, v.isFinite, v != 0 { values[d.id] = min(max(v, d.range.lowerBound), d.range.upperBound) }
        }
    }

    public subscript(_ id: String) -> Double {
        get { values[id] ?? 0 }
        set { values[id] = newValue == 0 ? nil : newValue }
    }

    public var isPlain: Bool { values.isEmpty }
    public var look: String? { Self.looks.first { $0.values == values }?.label }

    /// mpv's value for one dial.
    public func text(_ id: String) -> String { Self.text(self[id]) }

    static func text(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v) }

    /// The `mpvTweaks` setting with these dials in it and everything else as it was.
    public func tweaks(over old: JSON.Object?) -> JSON.Object {
        var out = old ?? JSON.Object()
        for d in Self.dials { out[d.id] = values[d.id].map { .string(Self.text($0)) } }
        return out
    }
}
