import Foundation

/// Where a row of cards comes to stand (row.tsx): always with a card flush at its start, or at its end.
public struct RowSteps: Hashable, Sendable {
    /// From one card's start to the next one's.
    public var stride: Double
    /// What of the row is in view, and how far it can go.
    public var view: Double, most: Double

    public init(stride: Double, view: Double, most: Double) { self.stride = max(stride, 1); self.view = view; self.most = max(most, 0) }

    private func held(_ x: Double) -> Double { min(max(x, 0), most) }

    /// A screenful on (1) or back (-1): the first card that wasn't whole comes to the front.
    public func turned(_ at: Double, by way: Int) -> Double {
        let whole = max(1, ((view + stride * 0.12) / stride).rounded(.down))
        return held(((at / stride).rounded() + Double(way) * whole) * stride)
    }

    /// After a sideways swipe.
    public func settled(_ at: Double) -> Double { most - at < stride * 0.5 ? most : held((at / stride).rounded() * stride) }

    /// Let go of with `speed` points a second, towards its end where positive.
    public func thrown(_ at: Double, speed: Double) -> Double {
        let v = speed / 1000
        return held(((at + v * abs(v) / 0.008) / stride).rounded() * stride)
    }

    /// How long a movement over so much takes, in seconds. `short` for what only straightens the row.
    public static func seconds(_ way: Double, short: Bool = false) -> Double {
        short ? min(max(abs(way) * 0.0009, 0.14), 0.3) : min(max(0.26 + abs(way) * 0.00045, 0.28), 0.62)
    }
}

/// The page scrolling by itself after a middle click (use-middle-click-scroll.ts).
public enum AutoScroll {
    /// Points a second for the pointer so far under (or over) where it was clicked.
    public static func speed(_ off: Double) -> Double {
        let past = abs(off) - 18
        return past > 0 ? (off < 0 ? -1 : 1) * pow(past / 10, 1.45) * 60 : 0
    }
}
