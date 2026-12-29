import AppKit
import HarborKit
import SwiftUI

/// The buttons a plain mouse has beside its two: at its side one goes back and one forward again
/// (App.tsx), and a click of the wheel starts the page scrolling by itself.
struct MouseButtons: ViewModifier {
    let model: AppModel
    @State private var desk = MouseDesk()

    func body(content: Content) -> some View {
        content.onAppear { desk.start(model) }.onDisappear { desk.stop() }
    }
}

@MainActor
private final class MouseDesk {
    private weak var model: AppModel?
    private var monitor: Any?
    private let roller = Roller()

    func start(_ model: AppModel) {
        self.model = model
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] e in
            nonisolated(unsafe) let e = e
            return MainActor.assumeIsolated { self?.takes(e) == true } ? nil : e
        }
    }

    func stop() { monitor.map(NSEvent.removeMonitor); monitor = nil; roller.stop() }

    private func takes(_ e: NSEvent) -> Bool {
        if roller.isOn {
            roller.stop()
            // The press that ends it does nothing else.
            return e.type == .keyDown ? e.keyCode == 53 : e.type != .scrollWheel
        }
        guard e.type == .otherMouseDown, let model, let window = e.window, window.identifier?.rawValue == "main", window.attachedSheet == nil, !PanelDesk.hasKeys else { return false }
        switch e.buttonNumber {
        case 2: return roller.start(at: e.locationInWindow, in: window)
        case 3: model.pressBack(window)
        case 4: model.goForward()
        default: return false
        }
        return true
    }
}

extension AppModel {
    private var asks: Bool { desk.dialog != nil || center.dialog != nil || center.asksPin }

    public var canGoForward: Bool { phase == .main && !covered && !asks && !center.isOpen && !onward.isEmpty }

    /// The mouse's back button: what Escape does where something is open over the page, but a film in full
    /// screen is left, not only its full screen.
    fileprivate func pressBack(_ window: NSWindow) {
        if playerCovers, let playerBack { return playerBack() }
        if phase == .main, !covered, !asks, canGoBack { return goBack() }
        for down in [true, false] {
            guard let k = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                           characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53) else { continue }
            NSApp.postEvent(k, atStart: false)
        }
    }

    /// The sidebar's lit row was pressed again: the place's own page, at its top.
    func again(_ p: Place) {
        if !pages.isEmpty { backToPlace(p) }
        placeTurn += 1
    }
}

/// Scrolls what is under the pointer for as long as it stands away from where the wheel was clicked.
@MainActor
private final class Roller: NSObject {
    private let glide = ScrollGlide(vertical: true)
    private var link: CADisplayLink?
    private weak var window: NSWindow?
    private var mark: NSView?
    private var from = 0.0, last = 0.0

    var isOn: Bool { link != nil }

    func start(at p: CGPoint, in window: NSWindow) -> Bool {
        guard let top = window.contentView, let scroll = Self.scroll(under: top.superview?.hitTest(p)) ?? Self.scroll(within: top, at: p) else { return false }
        glide.take(scroll)
        self.window = window
        from = window.mouseLocationOutsideOfEventStream.y
        last = 0
        let m = Mark(frame: CGRect(x: p.x - 16, y: p.y - 16, width: 32, height: 32))
        top.addSubview(m, positioned: .above, relativeTo: nil)
        m.frame.origin = top.convert(CGPoint(x: p.x, y: p.y), from: nil).applying(.init(translationX: -16, y: -16))
        m.alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; m.animator().alphaValue = 1 }
        mark = m
        NSCursor.resizeUpDown.push()
        let l = scroll.displayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        return true
    }

    func stop() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        NSCursor.pop()
        if let mark { NSAnimationContext.runAnimationGroup { $0.duration = 0.14; mark.animator().alphaValue = 0 } completionHandler: { MainActor.assumeIsolated { mark.removeFromSuperview() } } }
        mark = nil
    }

    @objc private func step(_ l: CADisplayLink) {
        guard let window, glide.scroll?.window != nil else { return stop() }
        let gone = last == 0 ? 0 : min(l.timestamp - last, 0.1)
        last = l.timestamp
        let speed = AutoScroll.speed(from - window.mouseLocationOutsideOfEventStream.y)
        if speed != 0 { glide.at += speed * gone }
    }

    private static func scrolls(_ s: NSScrollView) -> Bool { (s.documentView?.frame.height ?? 0) > s.contentView.bounds.height + 4 && s.frame.height > 60 }

    private static func scroll(under v: NSView?) -> NSScrollView? {
        var v = v
        while let now = v { if let s = now as? NSScrollView, scrolls(s) { return s }; v = now.superview }
        return nil
    }

    /// SwiftUI answers for what is on a page itself: the innermost page there that can move.
    private static func scroll(within v: NSView, at p: CGPoint) -> NSScrollView? {
        guard !v.isHidden, v.alphaValue > 0, v.convert(v.bounds, to: nil).contains(p) else { return nil }
        for s in v.subviews.reversed() { if let found = scroll(within: s, at: p) { return found } }
        return (v as? NSScrollView).flatMap { scrolls($0) ? $0 : nil }
    }

    /// Where the wheel was clicked.
    private final class Mark: NSView {
        override func draw(_ r: NSRect) {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            NSColor.black.withAlphaComponent(0.4).setFill(); ring.fill()
            NSColor.white.withAlphaComponent(0.55).setStroke(); ring.lineWidth = 2; ring.stroke()
            NSColor.white.withAlphaComponent(0.85).setFill(); NSBezierPath(ovalIn: bounds.insetBy(dx: 13.5, dy: 13.5)).fill()
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Scroll bars that float over the page and go when nothing scrolls, with a mouse plugged in too.
/// "Always" in the Mac's own settings is someone's choice, and stays. For this run only.
public enum ScrollBars {
    static let key = "AppleShowScrollBars"

    public static func float(_ defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: key) != "Always" else { return }
        var over = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        over[key] = "WhenScrolling"
        defaults.setVolatileDomain(over, forName: UserDefaults.argumentDomain)
    }
}
