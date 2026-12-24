import AppKit
import HarborKit
import SwiftUI

/// Moves a scroll view by hand and lets it glide, a step to each picture of the display. Where it
/// stands counts from its start, which is on the right where the app is read from there.
@MainActor
final class ScrollGlide: NSObject {
    let vertical: Bool
    var fromRight = false
    fileprivate(set) weak var scroll: NSScrollView? { didSet { if scroll !== oldValue { stop(); found?() } } }
    var found: (() -> Void)?
    private var link: CADisplayLink?
    private var way = (from: 0.0, to: 0.0, seconds: 0.0, began: 0.0, last: 0.0)

    init(vertical: Bool) { self.vertical = vertical }

    func take(_ s: NSScrollView) { scroll = s }

    var isMoving: Bool { link != nil }

    private func raw(_ c: NSClipView) -> CGFloat { vertical ? c.bounds.minY : c.bounds.minX }
    private var ends: (low: CGFloat, high: CGFloat) {
        guard let c = scroll?.contentView else { return (0, 0) }
        func held(_ v: CGFloat) -> CGFloat {
            var b = c.bounds
            if vertical { b.origin.y = v } else { b.origin.x = v }
            let to = c.constrainBoundsRect(b)
            return vertical ? to.minY : to.minX
        }
        return (held(-1_000_000), held(100_000_000))
    }

    var most: Double { let e = ends; return max(0, e.high - e.low) }

    var at: Double {
        get {
            guard let c = scroll?.contentView else { return 0 }
            let e = ends
            return fromRight && !vertical ? e.high - raw(c) : raw(c) - e.low
        }
        set {
            guard let scroll else { return }
            let c = scroll.contentView, e = ends, x = min(max(newValue, 0), max(0, e.high - e.low))
            let to = fromRight && !vertical ? e.high - x : e.low + x
            guard abs(to - raw(c)) > 0.01 else { return }
            c.setBoundsOrigin(vertical ? CGPoint(x: c.bounds.minX, y: to) : CGPoint(x: to, y: c.bounds.minY))
            scroll.reflectScrolledClipView(c)
        }
    }

    func glide(to: Double, seconds: Double) {
        stop()
        guard let scroll, seconds > 0, abs(to - at) >= 1 else { at = to; return }
        way = (at, to, seconds, 0, at)
        let l = scroll.displayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ l: CADisplayLink) {
        // Something else moved it: that has it now.
        guard scroll != nil, abs(at - way.last) < 2 else { return stop() }
        if way.began == 0 { way.began = l.timestamp }
        let t = min(1, (l.targetTimestamp - way.began) / way.seconds)
        at = way.from + (way.to - way.from) * (1 - pow(1 - t, 3))
        way.last = at
        if t >= 1 { stop() }
    }
}

/// Stands in what is scrolled, and tells `glide` which scroll view that is.
struct GlideHook: NSViewRepresentable {
    let glide: ScrollGlide

    func makeNSView(context: Context) -> Hook { Hook(glide) }
    func updateNSView(_ v: Hook, context: Context) {}

    final class Hook: NSView {
        private let glide: ScrollGlide
        init(_ glide: ScrollGlide) { self.glide = glide; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { glide.scroll = enclosingScrollView } }
    }
}

extension EnvironmentValues {
    /// Turns when a place's own page is asked back to its top; the pages laid over it never hear of it.
    @Entry var placeTop = 0
    /// Of a page with a button to its top.
    @Entry fileprivate var pageGlide: ScrollGlide?
}

/// Within what a page scrolls: takes it to its top when the sidebar's lit row is pressed again, and
/// where the page has a button for it (`topButton`).
struct PlaceTop: View {
    @Environment(\.placeTop) private var turn
    @Environment(\.pageGlide) private var page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glide = ScrollGlide(vertical: true)

    var body: some View {
        let glide = page ?? glide
        GlideHook(glide: glide).frame(width: 0, height: 0)
            .onChange(of: turn) { glide.toTop(reduceMotion) }
    }
}

extension ScrollGlide {
    func toTop(_ reduceMotion: Bool) { glide(to: 0, seconds: reduceMotion ? 0 : 0.62) }
}

/// The round button that takes a long page back to its top (scroll-to-top.tsx).
private struct TopButton: ViewModifier {
    let on: Bool
    @State private var glide = ScrollGlide(vertical: true)
    @State private var far = false
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .environment(\.pageGlide, on ? glide : nil)
            .onScrollGeometryChange(for: Bool.self) { [on] in on && $0.contentOffset.y > 700 } action: { _, now in withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { far = now } }
            .overlay(alignment: .bottomTrailing) {
                if far {
                    Button { glide.toTop(reduceMotion) } label: {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(over ? Theme.ink : Theme.inkMuted)
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .onHover { over = $0 }.animation(Motion.quick, value: over)
                    .help(tr("Scroll to top")).accessibilityLabel(tr("Scroll to top"))
                    .padding(24)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
                }
            }
    }
}

extension View {
    /// On a page's scroll view, with a `PlaceTop` in what it scrolls.
    func topButton(_ on: Bool = true) -> some View { modifier(TopButton(on: on)) }
}
