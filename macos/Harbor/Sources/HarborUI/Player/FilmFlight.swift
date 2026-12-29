import AppKit
import QuartzCore

/// The way of a picture from one place on the screen to another, both in its own shape. It is drawn at the larger
/// of the two sizes and only scaled on its way: drawn anew at every size between them, a film comes in jerks.
struct FlightPath: Equatable {
    var start: NSRect, end: NSRect
    /// What the window covers once it has landed; more than the picture where that leaves bars.
    var land: NSRect

    init(from start: NSRect, to end: NSRect, land: NSRect? = nil) { self.start = start; self.end = end; self.land = land ?? end }

    /// Where the picture is drawn while it flies.
    var drawn: NSRect { end.width > start.width ? end : start }
    /// The window's room for all of the way, with its shadow.
    var room: NSRect { start.union(end).union(land).insetBy(dx: -40, dy: -40).integral }

    /// From where it is drawn to `r`.
    func transform(to r: NSRect) -> CATransform3D {
        let s = scale(at: r)
        return CATransform3DConcat(CATransform3DMakeScale(s, s, 1), CATransform3DMakeTranslation(r.minX - drawn.minX, r.minY - drawn.minY, 0))
    }
    func scale(at r: NSRect) -> CGFloat { r.width / max(drawn.width, 1) }
}

/// How far a flight has come. It is known at any moment, so one that is turned round goes on from where the film
/// is and at the speed it has: what Core Animation says is a few frames behind the screen.
struct FlightPace: Equatable {
    static let seconds = 0.55
    /// So long it takes until the screen shows a flight that is ordered now: it is planned for then, or its first steps are missing.
    static let lead = 0.05
    /// Nine tenths of the way.
    static let nearly = 0.38
    /// While macOS moves a desktop out of full screen or into it, it draws only every other step of a flight:
    /// the film stands until most of that is over.
    static let outOfFull = 0.35, intoFull = 0.18
    private static let pull = 2 * Double.pi / seconds
    var began: Double
    /// The speed it sets off with, in ways a second; below zero while it still goes the other way.
    var push = 0.0

    func part(at time: Double) -> Double {
        let t = max(time - began, 0)
        return 1 - (1 + (Self.pull - push) * t) * exp(-Self.pull * t)
    }
    func speed(at time: Double) -> Double {
        let t = max(time - began, 0)
        return (push + Self.pull * (Self.pull - push) * t) * exp(-Self.pull * t)
    }
}

extension FlightPath {
    func at(_ part: Double) -> NSRect {
        func mid(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        return NSRect(x: mid(start.minX, end.minX), y: mid(start.minY, end.minY), width: mid(start.width, end.width), height: mid(start.height, end.height))
    }

    /// The speed for `next`, which starts where this one is, in its ways a second.
    func push(into next: FlightPath, speed: Double) -> Double {
        func way(_ p: FlightPath) -> [Double] { [p.end.minX - p.start.minX, p.end.minY - p.start.minY, p.end.width - p.start.width].map(Double.init) }
        let a = way(self), b = way(next), length = b.reduce(0) { $0 + $1 * $1 }
        guard length > 1 else { return 0 }
        return min(max(zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } * speed / length, -40), 40)
    }
}

/// A film's small window and how it moves: only Core Animation has work on the way, so neither the film nor
/// the pages behind it can hold it up.
@MainActor
final class FilmFlight {
    static let corner: CGFloat = 12
    let panel: NSPanel
    /// Black, with round corners; the picture goes into it.
    let film = NSView()
    private let shape: CGFloat
    private let chrome: NSView
    private let shade = CALayer(), bars = CALayer()
    private var path: FlightPath?
    private var glide: FlightPace?
    private var flights = 0
    private var full = false
    /// The shape its window keeps while it stands. In flight it has another, which macOS would cut to this one as a desktop changes.
    private var kept = NSSize.zero

    /// `content` is the window's own view, `chrome` the controls over the picture, `corner` what it has on its page.
    init(_ panel: NSPanel, content: NSView, chrome: NSView, shape: CGFloat, corner: CGFloat = 0) {
        self.panel = panel; self.chrome = chrome; self.shape = shape
        content.wantsLayer = true
        for v in [film, chrome] { v.frame = content.bounds; v.autoresizingMask = [.width, .height]; content.addSubview(v) }
        film.wantsLayer = true
        film.layer?.backgroundColor = NSColor.black.cgColor
        film.layer?.masksToBounds = true
        film.layer?.cornerCurve = .continuous
        film.layer?.cornerRadius = corner
        panel.contentView = content
        chrome.isHidden = true
        bars.backgroundColor = NSColor.black.cgColor
        shade.shadowColor = NSColor.black.cgColor
        shade.shadowOffset = CGSize(width: 0, height: -8)
    }

    /// Where it stands, or will once it has landed.
    var place: NSRect { path?.land ?? panel.frame }

    static func fitted(_ shape: CGFloat, in r: NSRect) -> NSRect {
        let width = min(r.width, r.height * shape), height = width / shape
        return NSRect(x: r.midX - width / 2, y: r.midY - height / 2, width: width, height: height)
    }

    /// To `land`; one that is under way turns from where it is. `whole`: black to its edges, with square corners.
    /// `page`: back to its page, with the corners it has there. `after`: seconds it stays before it sets off.
    func fly(to land: NSRect, whole: Bool = false, page: CGFloat? = nil, after: Double = 0, then: (@MainActor () -> Void)? = nil) {
        let now = CACurrentMediaTime() + FlightPace.lead + after, before = path, wasFull = full
        let seen = before.map { $0.at(glide?.part(at: now) ?? 1) } ?? Self.fitted(shape, in: panel.frame)
        let way = FlightPath(from: seen, to: Self.fitted(shape, in: land), land: land)
        let next = FlightPace(began: now, push: before.flatMap { b in glide.map { b.push(into: way, speed: $0.speed(at: now)) } } ?? 0)
        flights += 1
        let mine = flights
        full = whole
        // Two displays don't show one window; and where less motion is asked for, one picture goes and the other comes.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, Self.screen(way.start) == Self.screen(land) else {
            path = way; glide = nil
            return fade(0) { [self] in
                guard mine == flights else { return }
                settle(page: page)
                then?()
                fade(1) {}
            }
        }
        guard let host = panel.contentView?.layer, let layer = film.layer else { return }
        let radius = path == nil ? layer.cornerRadius : (layer.presentation()?.cornerRadius ?? Self.corner) * (path.map { $0.scale(at: way.start) } ?? 1)
        path = way; glide = next
        // No further than the screen: macOS pushes a window that reaches over it about while desktops move.
        let screen = Self.screen(land)?.frame ?? way.room, room = way.room.intersection(screen.union(land).union(way.start))
        still {
            chrome.isHidden = true
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.alphaValue = 1
            if panel.contentAspectRatio != .zero { kept = panel.contentAspectRatio }
            panel.resizeIncrements = NSSize(width: 1, height: 1)
            panel.setFrame(room, display: false)
            film.autoresizingMask = []
            layer.transform = CATransform3DIdentity
            film.frame = way.drawn.offsetBy(dx: -room.minX, dy: -room.minY)
            for l in [bars, shade] where l.superlayer == nil { host.insertSublayer(l, at: 0) }
            shade.anchorPoint = .zero
            shade.frame = film.frame
            shade.shadowPath = CGPath(rect: film.bounds, transform: nil)
            bars.frame = land.offsetBy(dx: -room.minX, dy: -room.minY)
            if wasFull, !whole { bars.frame = (panel.screen ?? NSScreen.main)?.frame.offsetBy(dx: -room.minX, dy: -room.minY) ?? bars.frame }
            bars.opacity = whole ? 1 : 0
            layer.cornerRadius = (whole ? 0 : page ?? Self.corner) / way.scale(at: way.end)
            layer.transform = way.transform(to: way.end)
            shade.transform = layer.transform
            shade.shadowOpacity = page != nil || whole ? 0 : 0.35
            shade.shadowRadius = 16 / way.scale(at: way.end)
        }
        let from = NSValue(caTransform3D: way.transform(to: way.start)), to = NSValue(caTransform3D: way.transform(to: way.end))
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, mine == self.flights else { return }
                self.settle(page: page)
                then?()
            }
        }
        for l in [layer, shade] { l.add(Self.spring("transform", from, to, next), forKey: "flight") }
        layer.add(Self.spring("cornerRadius", radius / way.scale(at: way.start), layer.cornerRadius, FlightPace(began: now)), forKey: "corners")
        if whole || wasFull { bars.add(Self.spring("opacity", wasFull ? 1 : 0, whole ? 1 : 0, FlightPace(began: now)), forKey: "bars") }
        shade.add(Self.spring("shadowOpacity", 0, shade.shadowOpacity, FlightPace(began: now)), forKey: "shade")
        CATransaction.commit()
        // Off at once, whatever else is drawn in this turn.
        CATransaction.flush()
    }

    /// Where it stands already.
    func appear() {
        path = FlightPath(from: panel.frame, to: panel.frame)
        settle(page: nil)
        fade(1, over: 0.3) {}
    }

    /// The window as small as what it shows; the film is drawn once more, at its own size.
    private func settle(page: CGFloat?) {
        guard let way = path else { return }
        path = nil; glide = nil
        still {
            for l in [film.layer, shade, bars] { l?.removeAllAnimations() }
            shade.removeFromSuperlayer(); bars.removeFromSuperlayer()
            film.layer?.transform = CATransform3DIdentity
            film.layer?.cornerRadius = full ? 0 : page ?? Self.corner
            panel.setFrame(way.land, display: false)
            if !full, kept != .zero { panel.contentAspectRatio = kept }
            film.frame = panel.contentView?.bounds ?? .zero
            film.autoresizingMask = [.width, .height]
            chrome.isHidden = page != nil
            panel.hasShadow = !full && page == nil
            panel.ignoresMouseEvents = false
        }
        panel.displayIfNeeded()
    }

    private func fade(_ alpha: CGFloat, over time: Double = 0.12, then: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { c in
            c.duration = time
            panel.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { then() } }
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private static func screen(_ r: NSRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            let x = a.frame.intersection(r), y = b.frame.intersection(r)
            return x.width * x.height < y.width * y.height
        }
    }

    private static func spring(_ key: String, _ from: Any, _ to: Any, _ glide: FlightPace) -> CASpringAnimation {
        let a = CASpringAnimation(perceptualDuration: FlightPace.seconds, bounce: 0)
        a.keyPath = key; a.fromValue = from; a.toValue = to
        a.initialVelocity = glide.push
        a.beginTime = glide.began
        a.fillMode = .backwards
        a.duration = a.settlingDuration
        return a
    }
}
