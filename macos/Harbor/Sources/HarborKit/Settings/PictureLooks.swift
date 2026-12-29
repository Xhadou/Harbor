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
