import Foundation

/// When a poster opens into its preview (card-preview/policy.ts). It waits for the pointer to rest
/// for a good while, so moving along a row opens nothing; while one is open, or has only just
/// closed, the next waits less.
public enum CardPreviewRules {
    public static let rest: Duration = .milliseconds(3000)
    public static let next: Duration = .milliseconds(1000)
    public static let warm: TimeInterval = 1.2
    /// The trailer is looked up well ahead of the card opening.
    public static let lookup: Duration = .milliseconds(300)
    public static let leave: Duration = .milliseconds(160)

    /// `since` is how long ago one was open; nil when none has been.
    public static func wait(since: TimeInterval?) -> Duration { since.map { $0 <= warm } == true ? next : rest }

    /// As wide as a film's picture at the poster's height.
    public static func width(posterHeight: Double) -> Double { (posterHeight * 16 / 9).rounded() }

    /// How long a trailer takes to give the picture, and its sound, back to the artwork.
    public static let out: Duration = .milliseconds(280)

    /// The words beside a card that opens sideways, whose own picture stays `base` wide (.mac-pv-side):
    /// where they begin, and how wide they are.
    public static func side(_ base: Double) -> (at: Double, width: Double) { (base - 20, min(max(base * 0.8, 216), 288).rounded()) }
}

/// How posters near the pointer grow (poster-dock.ts).
public enum PosterDock {
    static let reach = 190.0, most = 1.12, spread = 26.0, rise = 7.0

    public struct Place: Equatable, Sendable { public var scale = 1.0, x = 0.0, y = 0.0; public init(scale: Double = 1, x: Double = 0, y: Double = 0) { self.scale = scale; self.x = x; self.y = y } }

    /// `distance` from the card's middle to the pointer.
    public static func place(_ distance: Double) -> Place {
        let near = max(0, 1 - abs(distance) / reach)
        guard near > 0 else { return Place() }
        let smooth = sin(near * .pi / 2)
        return Place(scale: 1 + (most - 1) * smooth, x: -max(-1, min(1, distance / reach)) * spread * smooth, y: -rise * smooth)
    }

    public static func seconds(_ ms: Double?) -> Double { min(1.5, max(0.25, (ms ?? 760) / 1000)) }
}
