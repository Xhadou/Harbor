import CoreGraphics

/// How large a picture is shown and where it was pushed to (context-image-viewer.tsx).
public struct PictureZoomRules: Equatable, Sendable {
    public static let range = 1.0...8.0
    public private(set) var scale = 1.0
    public private(set) var pan = CGSize.zero

    public init() {}

    public var percent: Int { Int((scale * 100).rounded()) }

    /// `size`: the picture's own at 100 %.
    public mutating func zoom(by: Double, size: CGSize) {
        scale = min(max(scale * by, Self.range.lowerBound), Self.range.upperBound)
        push(to: pan, size: size)
    }

    /// Never so far that its edge comes in from where it stood.
    public mutating func push(to: CGSize, size: CGSize) {
        let x = size.width * (scale - 1) / 2, y = size.height * (scale - 1) / 2
        pan = CGSize(width: min(max(to.width, -x), x), height: min(max(to.height, -y), y))
    }

    public mutating func reset() { self = Self() }
}
