import SwiftUI
import UIKit

/// Taps on the film: one shows or hides the controls, two on a side skip, and each further one adds to it.
struct TapSkips: Equatable {
    enum Side: Equatable { case back, middle, forward }
    enum Act: Equatable {
        /// The controls, if no second tap follows.
        case waits
        /// So many steps more, `total` in all.
        case skips(Side, total: Int)
    }
    /// Between two taps, and between those of a row that already skips.
    static let pair = 0.3, row = 0.8

    private(set) var total = 0
    private var last: (side: Side, at: Double)?

    static func side(_ x: Double, of width: Double) -> Side { x < width * 0.38 ? .back : x > width * 0.62 ? .forward : .middle }

    mutating func tap(_ side: Side, at now: Double) -> Act {
        defer { last = (side, now) }
        guard let last, last.side == side, side != .middle, now - last.at < (total > 0 ? Self.row : Self.pair) else { total = 0; return .waits }
        total += 1
        return .skips(side, total: total)
    }

    static func == (a: Self, b: Self) -> Bool { a.total == b.total && a.last?.side == b.last?.side && a.last?.at == b.last?.at }
}

/// The fingers on the film itself. The system's own recognizers, as they agree among themselves on who a touch is for.
struct FilmTouches: UIViewRepresentable {
    var tapped: (_ at: CGPoint, _ width: CGFloat) -> Void
    var held: (Bool) -> Void
    /// Spread apart, or brought together.
    var pinched: (_ out: Bool) -> Void
    /// Drawn down so far; nil once let go, with whether it was far or fast enough to close.
    var drawn: (_ by: CGFloat) -> Void
    var letGo: (_ closes: Bool) -> Void

    func makeCoordinator() -> Hand { Hand(self) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView(), hand = context.coordinator
        v.isAccessibilityElement = false
        let hold = UILongPressGestureRecognizer(target: hand, action: #selector(Hand.hold))
        hold.minimumPressDuration = 0.4
        let pan = UIPanGestureRecognizer(target: hand, action: #selector(Hand.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = hand
        for g in [UITapGestureRecognizer(target: hand, action: #selector(Hand.tap)), hold, pan, UIPinchGestureRecognizer(target: hand, action: #selector(Hand.pinch))] { v.addGestureRecognizer(g) }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.film = self }

    @MainActor final class Hand: NSObject, UIGestureRecognizerDelegate {
        var film: FilmTouches
        init(_ film: FilmTouches) { self.film = film }

        @objc func tap(_ g: UITapGestureRecognizer) { film.tapped(g.location(in: g.view), g.view?.bounds.width ?? 1) }
        @objc func hold(_ g: UILongPressGestureRecognizer) {
            if g.state == .began { film.held(true) } else if [.ended, .cancelled, .failed].contains(g.state) { film.held(false) }
        }
        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard g.state == .ended, abs(g.scale - 1) > 0.12 else { return }
            film.pinched(g.scale > 1)
        }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            let by = max(0, g.translation(in: g.view).y)
            switch g.state {
            case .changed: film.drawn(by)
            case .ended: film.letGo(by > 110 || (by > 30 && g.velocity(in: g.view).y > 900))
            case .cancelled, .failed: film.letGo(false)
            default: break
            }
        }

        /// Only downwards: along the film, and up from its foot, is the system's.
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            // A slow finger has no speed yet as it begins.
            var v = pan.velocity(in: g.view)
            if v == .zero { v = pan.translation(in: g.view) }
            return v.y > 0 && v.y > abs(v.x) * 1.4
        }
    }
}
