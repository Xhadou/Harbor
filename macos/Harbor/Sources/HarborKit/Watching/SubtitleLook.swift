import Foundation

/// How the profile wants its subtitles drawn (sub-style.ts), as mpv properties, and where they sit
/// while the player's controls are up.
public struct SubtitleLook: Hashable, Sendable {
    /// The part of mpv's drawing area the video leaves above and below itself, in pixels.
    public struct Area: Hashable, Sendable {
        public var height: Double
        public var top: Double
        public var bottom: Double
        public init(height: Double, top: Double, bottom: Double) { self.height = height; self.top = top; self.bottom = bottom }
    }

    public var size = 32.0
    public var color = "#FFFFFF"
    public var borderColor = "#000000"
    public var borderSize = 0.0
    public var marginY = 12.0
    public var alignX = "center"
    public var style = "shadow"
    public var bold = false
    public var opacity = 1.0
    public var boxColor = "#000000"
    public var boxOpacity = 0.6
    public var spacing = 0.0
    public var hideSdh = false
    public var liftsAboveControls = true
    /// By its stored name: "inter", "serif", "custom:…".
    public var font = "inter"
    /// What happens to a subtitle's own look: "no" keeps it, "font" changes only its typeface,
    /// "scale" its size too, "force" and "strip" put this look in its place.
    public var own = "no"

    public init() {}

    public init(settings: JSON.Object?) {
        guard let s = settings else { return }
        func between(_ key: String, _ low: Double, _ high: Double, _ fallback: Double) -> Double {
            min(max(s.double(key) ?? fallback, low), high)
        }
        size = between("subFontSize", 1, 200, size)
        color = s.string("subFontColor") ?? color
        borderColor = s.string("subBorderColor") ?? borderColor
        borderSize = between("subBorderSize", 0, 20, borderSize)
        marginY = between("subMarginY", 0, 100, marginY)
        if let a = s.string("subAlignX"), ["left", "center", "right"].contains(a) { alignX = a }
        style = s.string("subStyle") ?? style
        bold = s.bool("subBold") ?? bold
        opacity = between("subOpacity", 0.1, 1, opacity)
        boxColor = s.string("subBoxColor") ?? boxColor
        boxOpacity = between("subBoxOpacity", 0, 1, boxOpacity)
        spacing = between("subLineSpacing", -10, 50, spacing)
        hideSdh = s.bool("subHideSdh") ?? hideSdh
        liftsAboveControls = s.bool("subLiftAboveControls") ?? liftsAboveControls
        font = s.string("subFontFamily") ?? font
        if font.hasPrefix("custom:") {
            let id = font.dropFirst(7)
            let mine = (s.array("customFonts") ?? []).first { $0["id"]?.string == String(id) }
            customFont = mine?["family"]?.string ?? mine?["name"]?.string
        }
        if let o = s.string("subAssOverride"), ["no", "scale", "font", "force", "strip"].contains(o) { own = o }
        // The released app's "Match my size" beside the file's look.
        if own == "no", s.bool("subAssNormalizeSize") == true { own = "scale" }
    }

    var customFont: String?

    /// The faces to choose from; the viewer's own fonts come after them.
    public static let fonts: [(id: String, label: String)] = [
        ("inter", trKey("Inter")), ("system", trKey("System")), ("rounded", trKey("Rounded")), ("serif", trKey("Serif")), ("arabic", trKey("Arabic")),
    ]

    /// The family a stored font name stands for.
    public static func family(of font: String, _ settings: JSON.Object?) -> String {
        SubtitleLook(settings: ["subFontFamily": .string(font), "customFonts": settings?["customFonts"] ?? .array([])]).family
    }

    /// The font mpv is asked for (sub-style.ts `mpvFontFor`); the app brings the ones a Mac hasn't.
    public var family: String {
        switch font {
        case "arabic": "Vazirmatn"
        case "serif": "Times New Roman"
        case "rounded": "Fredoka"
        case "system": "Helvetica Neue"
        default: customFont ?? "Inter"
        }
    }

    private static let otherLetters = Set("ar he iw fa ur ru uk bg sr mk be el hy ka th km lo ja zh yue ko hi bn ta te ml kn mr gu pa si am yi".split(separator: " ").map(String.init))

    /// Whether the notes for the hard of hearing can be told from what is said. In other letters than Latin ones,
    /// and in the few lines of a forced one, real words would go too (sdh-filter.ts).
    public func hidesNotes(lang: String?, forced: Bool) -> Bool {
        hideSdh && !forced && !Self.otherLetters.contains(SubLang.base(SubLang.normalize(lang)))
    }

    /// Everything but the place, which moves with the controls.
    public var properties: [(String, String)] {
        let box = style == "box"
        return [
            ("sub-font-size", "32"),
            ("sub-font", family),
            // mpv's "yes" lets the one style line below swap the typeface and nothing else.
            ("sub-ass-override", own == "font" ? "yes" : own),
            ("sub-ass-style-overrides", own == "font" ? "FontName=\(family)" : ""),
            ("sub-scale", scale(by: 1)),
            ("sub-color", Self.color(color, opacity)),
            ("sub-border-color", Self.color(borderColor, opacity)),
            ("sub-border-size", number(borderSize)),
            ("sub-border-style", box ? "background-box" : "outline-and-shadow"),
            // One property for both in mpv: the box behind the words, or their shadow.
            ("sub-shadow-color", box ? Self.color(boxColor, boxOpacity * opacity) : Self.color("#000000", opacity)),
            ("sub-shadow-offset", style == "shadow" ? "1.4" : "0"),
            ("sub-margin-y", String(Int(marginY.rounded()))),
            ("sub-align-x", alignX),
            ("sub-spacing", number(spacing)),
            ("sub-bold", bold ? "yes" : "no"),
            ("sub-filter-sdh", hideSdh ? "yes" : "no"),
        ]
    }

    public func scale(by share: Double) -> String { number(min(4, max(0.4, size / 32)) * share) }

    /// mpv's `sub-pos` with the lowest `coverShare` of the window under the controls. Subtitles that
    /// carry their own layout (`styled`) stay where they were put unless the controls reach them.
    public func position(coverShare: Double, area: Area?, styled: Bool) -> Double {
        let base = styled ? 100 : 100 - marginY
        let clear = liftsAboveControls ? Self.clearance(coverShare, area) : 0
        guard clear > 0 else { return base }
        // mpv leaves the margin (in 720-line pixels) below that place, so the lift covers the rest.
        let margin = min(marginY / 720, 0.9)
        let raise = (clear / 100 - margin) / (1 - margin)
        return min(base, min(max(100 - raise * 100, 0), 100))
    }

    /// Subtitles stay inside the picture, so they don't leave it for the black bars of a window of another shape.
    /// Only those with a layout of their own that is put aside may use them (sub-style.ts `subUsesMargins`).
    public func usesBars(track codec: String?) -> Bool { ["ass", "ssa"].contains(codec ?? "") && !["no", "font"].contains(own) }

    /// Percent of the video, from its bottom, that the controls cover. Letterbox bars already under
    /// them need no lift.
    static func clearance(_ coverShare: Double, _ area: Area?) -> Double {
        guard coverShare > 0 else { return 0 }
        guard let area, area.height > 0 else { return min(coverShare * 100 + 1, 100) }
        let video = area.height - max(0, area.top) - max(0, area.bottom)
        let covered = coverShare * area.height - max(0, area.bottom)
        guard video > 0, covered > 0 else { return 0 }
        return min(covered / video * 100 + 1, 100)
    }

    /// mpv's #AARRGGBB.
    static func color(_ hex: String, _ opacity: Double) -> String {
        let rgb = hex.hasPrefix("#") && hex.count == 7 ? hex.dropFirst().uppercased() : "FFFFFF"
        return String(format: "#%02X", Int((min(max(opacity, 0), 1) * 255).rounded())) + rgb
    }

    private func number(_ v: Double) -> String { String(format: "%.2f", v) }
}
