import Foundation

/// Volume from a scroll wheel or a trackpad, over the film (wheel-volume.ts). A trackpad's sideways
/// swipe still carries a few points of vertical movement, so one gesture follows one axis, the one
/// its first events move most on. Up and right are louder, whichever way macOS scrolls content, and
/// the change follows the distance, not the number of events. Shares of 1, points of scrolling.
public struct WheelVolume: Sendable {
    /// For the whole range from nothing to 100 %.
    public static let fullRange = 420.0
    /// A gesture ends after this long without an event.
    public static let gap = 0.18
    /// The most one event may change, so a wheel with huge steps stays usable.
    static let most = 0.1

    private enum Axis { case x, y }
    private var axis: Axis?
    private var pending = (x: 0.0, y: 0.0)
    private var last = -Double.infinity
    private var value: Double?

    public init() {}

    /// Feeds one event, with the deltas a web page gets (positive scrolls on). The new volume, or nil
    /// when it changes nothing. While a gesture runs its own value counts: the player's comes late.
    public mutating func feed(dx: Double, dy: Double, inverted: Bool, fine: Bool = false, at time: Double, current: Double, max top: Double) -> Double? {
        if time - last > Self.gap { axis = nil; pending = (0, 0); value = current }
        last = time
        var way = (x: dx, y: dy)
        if axis == nil {
            pending = (pending.x + dx, pending.y + dy)
            guard max(abs(pending.x), abs(pending.y)) >= 3 else { return nil }
            axis = abs(pending.x) > abs(pending.y) ? .x : .y
            // What chose the axis counts too.
            way = pending
        }
        let louder = (axis == .x ? way.x : -way.y) * (inverted ? -1 : 1)
        guard louder != 0 else { return nil }
        let step = min(Self.most, max(-Self.most, louder * (fine ? 0.25 : 1) / Self.fullRange))
        let next = min(top, max(0, (value ?? current) + step))
        value = next
        let whole = (next * 100).rounded() / 100
        return whole == (current * 100).rounded() / 100 ? nil : whole
    }
}
