import AppKit
import HarborKit

/// The arrow keys where moving with them is switched off: they scroll the page, as anywhere on the Mac.
@MainActor
enum FreeKeys {
    static func taken(_ e: NSEvent, _ model: AppModel) -> Bool {
        guard !model.flag("tvNavigation"), e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
              // A list of the system's own keeps its keys, and so does a question.
              !(e.window?.firstResponder is NSTableView), model.desk.dialog == nil, model.center.dialog == nil, !model.covered else { return false }
        switch e.webKey {
        case "ArrowUp": scroll(e, -1)
        case "ArrowDown": scroll(e, 1)
        case "ArrowLeft", "ArrowRight", "Enter": break
        default: return false
        }
        return true
    }

    private static func scroll(_ e: NSEvent, _ way: CGFloat) {
        guard let page = e.window.flatMap(PageScroll.front) else { return }
        PageScroll.shared.by(way * 60, page)
    }
}

/// Moves a page's scroll view to where it is going a little on each frame: a wheel's steps (smooth-scroll.ts)
/// and the arrow keys.
@MainActor
final class PageScroll: NSObject {
    static let shared = PageScroll()
    private weak var page: NSScrollView?
    private var glide = Glide()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var monitor: Any?
    private weak var app: AppModel?

    /// The tallest page in front, under the middle of the window.
    static func front(_ w: NSWindow) -> NSScrollView? {
        guard let root = w.contentView else { return nil }
        let b = root.bounds, at = root.convert(CGPoint(x: b.maxX - 60, y: b.midY), to: root.superview)
        return outer(root.hitTest(at))
    }

    /// The outermost scroll view around `v` that goes up and down.
    static func outer(_ v: NSView?) -> NSScrollView? {
        var v = v, found: NSScrollView?
        while let x = v { if let s = x as? NSScrollView, tall(s) { found = s }; v = x.superview }
        return found
    }

    private static func inner(_ v: NSView?) -> NSScrollView? {
        var v = v
        while let x = v { if let s = x as? NSScrollView, tall(s) { return s }; v = x.superview }
        return nil
    }

    private static func tall(_ s: NSScrollView) -> Bool { (s.documentView?.frame.height ?? 0) > s.contentView.bounds.height + 1 }

    /// A wheel that counts lines, while Settings has its scrolling smooth.
    func watch(_ model: AppModel) {
        app = model
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .keyDown]) { [weak self] e in
            nonisolated(unsafe) let e = e
            return MainActor.assumeIsolated { self?.took(e) == true } ? nil : e
        }
    }

    private func took(_ e: NSEvent) -> Bool {
        guard e.type == .scrollWheel else { if link != nil, e.type == .leftMouseDown { stop() }; return false }
        guard app?.flag("smoothScroll") == true, !e.hasPreciseScrollingDeltas, e.phase == [], e.momentumPhase == [], abs(e.scrollingDeltaY) >= abs(e.scrollingDeltaX), e.scrollingDeltaY != 0,
              e.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let root = e.window?.contentView, let page = Self.inner(root.hitTest(root.superview?.convert(e.locationInWindow, from: nil) ?? .zero)) else { return false }
        by(-e.scrollingDeltaY * max(page.verticalLineScroll, 10), page)
        return true
    }

    func by(_ points: CGFloat, _ s: NSScrollView) {
        let clip = s.contentView, inset = clip.contentInsets, low = -inset.top, high = max(low, (s.documentView?.frame.height ?? 0) + inset.bottom - clip.bounds.height)
        if page !== s { stop(); page = s }
        let flip: CGFloat = s.documentView?.isFlipped == false ? -1 : 1
        glide.turn(points * flip, from: clip.bounds.minY, moving: link != nil, within: low...high)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { place(glide.target, s); return }
        guard link == nil, let l = s.window?.displayLink(target: self, selector: #selector(step)) else { return }
        last = 0
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func step(_ l: CADisplayLink) {
        guard let s = page else { return stop() }
        let dt = last == 0 ? l.duration : l.targetTimestamp - last
        last = l.targetTimestamp
        let next = glide.next(from: s.contentView.bounds.minY, after: dt)
        place(next, s)
        if next == glide.target { stop() }
    }

    private func place(_ y: CGFloat, _ s: NSScrollView) {
        s.contentView.scroll(to: CGPoint(x: s.contentView.bounds.minX, y: y))
        s.reflectScrolledClipView(s.contentView)
    }

    private func stop() { link?.invalidate(); link = nil }
}
