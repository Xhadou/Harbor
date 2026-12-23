import Foundation

/// How the viewer has the seek bar drawn (seek-bar-visual.tsx).
public struct SeekLook: Hashable, Sendable {
    public enum Bar: String, Sendable { case flat, glass, pinstripe, rainbow, image }
    public enum Dot: String, Sendable { case circle, square, image, hidden }

    public var bar = Bar.flat
    public var dot = Dot.circle
    public var height = 6.0
    /// "#rrggbb"; empty is white.
    public var color = ""
    /// Pictures of the viewer's own, as data addresses.
    public var barImage = ""
    public var dotImage = ""
    /// What is read ahead, and how bright.
    public var fill = true
    public var fillOpacity = 0.35
    public var dotOnHover = true
    public var dotSize = 16.0

    public static func mostDot(_ d: Dot) -> Double { d == .image ? 200 : 64 }

    public init(settings s: JSON.Object?) {
        bar = s?.string("seekBarStyle").flatMap(Bar.init) ?? .flat
        dot = s?.string("seekDotShape").flatMap(Dot.init) ?? .circle
        height = min(max(s?["seekBarHeight"]?.looseDouble ?? 6, 3), 14)
        color = (s?.string("seekBarColor") ?? "").trimmingCharacters(in: .whitespaces)
        barImage = s?.string("seekBarImage") ?? ""
        dotImage = s?.string("seekDotImage") ?? ""
        fill = s?.bool("seekBarFill") ?? true
        fillOpacity = min(max(s?["seekBarFillOpacity"]?.looseDouble ?? 0.35, 0.05), 1)
        dotOnHover = s?.bool("seekDotHover") ?? true
        dotSize = min(max(s?["seekDotSize"]?.looseDouble ?? 16, 8), Self.mostDot(dot))
        if bar == .image, barImage.isEmpty { bar = .flat }
    }

    /// It answers the pointer, and a drag once more.
    public func height(hovered: Bool, dragged: Bool) -> Double { height + (dragged ? 4 : hovered ? 2 : 0) }
    public func dotSize(hovered: Bool, dragged: Bool) -> Double { dotSize + (dragged ? 6 : hovered ? 3 : 0) }
    public func showsDot(hovered: Bool, dragged: Bool) -> Bool { dot != .hidden && (!dotOnHover || hovered || dragged) }
}

/// A picture kept in a setting as a data address, which both apps can read (seek-image-upload.tsx).
public enum DataImage {
    public static let mostGIF = 2 * 1024 * 1024, mostSVG = 512 * 1024, mostSource = 16 * 1024 * 1024, mostKept = 1_572_864
    public static let mostIcon = 256 * 1024

    public static func address(_ data: Data, type: String) -> String { "data:\(type);base64,\(data.base64EncodedString())" }

    /// Base64, or text with percent signs as the released app's own presets are.
    public static func data(_ address: String) -> Data? {
        guard address.hasPrefix("data:image/"), let comma = address.firstIndex(of: ",") else { return nil }
        let body = String(address[address.index(after: comma)...])
        return address[..<comma].lowercased().hasSuffix(";base64") ? Data(base64Encoded: body) : body.removingPercentEncoding.map { Data($0.utf8) }
    }

    public static func size(_ n: Int) -> String {
        n >= 1_048_576 ? String(format: "%.1f MB", Double(n) / 1_048_576) : n >= 1024 ? "\(Int((Double(n) / 1024).rounded())) KB" : "\(n) B"
    }

    /// A drawing without scripts or anything it would run.
    public static func cleanSVG(_ text: String) -> String {
        var out = text
        for pattern in [#"<script[\s\S]*?</script>"#, #"\son\w+="[^"]*""#, #"\son\w+='[^']*'"#, #"\s(?:xlink:href|href)="(?:javascript:|data:text/html)[^"]*""#] {
            out = out.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return out
    }
}
