import AppKit
import HarborKit
import QuartzCore
import SwiftUI

/// What floats over the pages: the glass sidebar, the way back beside it, and how far down the title
/// bar of full screen reaches (the released app's SidebarHost, ChromeButtons and native-layout.ts).
///
/// When the sidebar slides, the pages are laid out once, at their new place, and carried there from
/// where they were. Laying them out on every frame is far too slow to look like movement.
@MainActor
@Observable
public final class Chrome {
    public static let shared = Chrome()

    /// Between the pane and the window's edges.
    nonisolated static let margin: CGFloat = 8
    /// Between the pane and the page beside it.
    nonisolated static let gutter: CGFloat = 16
    /// The pane's own top, kept for the window's buttons and the toggle.
    nonisolated static let header: CGFloat = 44
    nonisolated static let button: CGFloat = 36
    /// Where a button stands that has the window's own to its left.
    /// The window's own keep their size when the pages are scaled; their place goes along (TrafficLights).
    static var afterLights: CGFloat { TrafficLights.x + 70 / shared.scale }
    nonisolated static let seconds = 0.38

    /// The person keeps it open.
    private(set) var wanted = true
    private(set) var width: CGFloat = 240
    /// How far in the pages begin, as they are laid out now.
    private(set) var inset: CGFloat = 0
    /// How much of the pane is in the window: 1 at its place, 0 away.
    private(set) var slide: CGFloat = 0
    /// Points of the full-screen title bar over the window's top.
    var bar: CGFloat { barHeight / scale }
    private var barHeight: CGFloat = 0
    /// How much larger than usual the pages are drawn.
    private(set) var scale: CGFloat = 1
    /// The window has no room for both; the pane is over the page then while the person wants it.
    var narrow = false { didSet { if !narrow { peeks = false } } }
    var peeks = false
    /// How far the buttons in the far corner reach in from the window's edge.
    var corner: CGFloat = 20
    /// A page is at something that must not be left half done.
    var holdsBack = false
    /// Where the pane stands in the window, for what opens beside it.
    @ObservationIgnored var pane = CGRect.zero

    /// The pane is there, or on its way in.
    private(set) var isShown = false
    /// What the pages are still to be carried by.
    var shift: CGFloat { slide * (width + Self.gutter) - inset }

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var began: CFTimeInterval = 0
    @ObservationIgnored private var from: CGFloat = 0
    @ObservationIgnored private let store = UserDefaults.standard
    private static let key = "sidebarCollapsed"

    private init() { wanted = !store.bool(forKey: Self.key) }

    /// As the person has it now.
    var open: Bool { narrow ? peeks : wanted }

    public func toggle() {
        if narrow { peeks.toggle(); return }
        wanted.toggle()
        store.set(!wanted, forKey: Self.key)
    }

    func show(_ on: Bool, width: CGFloat, moving: Bool) {
        let resized = width != self.width
        guard on != isShown || resized else { return }
        self.width = width
        isShown = on
        inset = on ? width + Self.gutter : 0
        link?.invalidate(); link = nil
        guard moving, let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { slide = on ? 1 : 0; return }
        from = slide; began = 0
        let l = screen.displayLink(target: self, selector: #selector(step))
        l.add(to: .main, forMode: .common)
        link = l
    }

    /// The time runs from the first frame after the new layout, however long that took.
    @objc private func step(_ l: CADisplayLink) {
        if began == 0 { began = l.targetTimestamp - l.duration }
        let t = min(1, (l.targetTimestamp - began) / Self.seconds), to: CGFloat = isShown ? 1 : 0
        slide = t >= 1 ? to : from + (to - from) * SlideCurve.at(t)
        if t >= 1 { l.invalidate(); link = nil }
    }

    func set(bar height: CGFloat) {
        guard height != barHeight else { return }
        withAnimation(.easeOut(duration: 0.25)) { barHeight = height }
    }

    func set(scale k: CGFloat) { if k != scale { scale = k } }
}

/// cubic-bezier(0.3, 0, 0.1, 1): off without a pause, and most of the time to settle.
enum SlideCurve {
    nonisolated static func at(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        func point(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
        var low = 0.0, high = 1.0
        for _ in 0..<24 { let mid = (low + high) / 2; if point(mid, 0.3, 0.1) < x { low = mid } else { high = mid } }
        return point((low + high) / 2, 0, 1)
    }
}

extension View {
    /// Artwork runs on beneath the sidebar, and stands still while the words beside it move.
    func underSidebar() -> some View { modifier(UnderSidebar()) }
    /// The pages, clear of the sidebar and carried along as it slides.
    func besideSidebar() -> some View { modifier(BesideSidebar()) }
}

private struct UnderSidebar: ViewModifier {
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        let c = Chrome.shared
        content.padding(.leading, -c.inset).offset(x: direction == .rightToLeft ? c.shift : -c.shift)
    }
}

private struct BesideSidebar: ViewModifier {
    func body(content: Content) -> some View {
        let inset = Chrome.shared.inset
        // On past the window's far edge by as much: carried there, the page would leave that strip bare.
        content.safeAreaPadding(.horizontal, inset).padding(.trailing, -inset).modifier(Carried())
    }
}

/// Alone in reading the slide, so a frame of it draws nothing else anew.
private struct Carried: ViewModifier {
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        let shift = Chrome.shared.shift
        content.offset(x: direction == .rightToLeft ? -shift : shift)
    }
}

/// A round glass button with one symbol, as the window's own controls are.
struct ChromeButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .frame(width: Chrome.button, height: Chrome.button).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(Theme.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .help(label).accessibilityLabel(label)
        .sounds(symbol == "chevron.backward" ? .close : .click)
    }
}

/// The way back, and the sidebar's toggle while the sidebar is away: in one place on every page.
struct ChromeButtons: View {
    let model: AppModel
    /// The view offers a sidebar, whether or not it is open.
    let offers: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = Chrome.shared, free = !model.wide || !model.pages.isEmpty || model.center.isOpen
        let toggle = offers && !c.isShown, back = model.canGoBack && free
        HStack(spacing: 8) {
            if toggle { ChromeButton(symbol: "sidebar.leading", label: tr("Toggle sidebar")) { c.toggle() }.transition(.opacity) }
            if back { ChromeButton(symbol: "chevron.backward", label: tr("common.back"), action: model.goBack).disabled(c.holdsBack).transition(.opacity) }
            if !c.isShown, model.pages.last?.page == .search, !model.center.isOpen, let search = model.browse?.search {
                GlobalSearch(model: model, search: search).frame(width: 300).glassEffect(.regular, in: .capsule).transition(.opacity)
            }
        }
        .animation(Motion.quick, value: toggle)
        .animation(Motion.quick, value: back)
        .modifier(BesidePane(lights: model.language != "ar"))
        .padding(.top, 12 + c.bar)
    }
}

private struct BesidePane: ViewModifier {
    /// The window's own buttons are on this side.
    let lights: Bool

    func body(content: Content) -> some View {
        let c = Chrome.shared, away = lights ? Chrome.afterLights : 16, open = Chrome.margin + c.width + 12
        content.padding(.leading, away + (open - away) * c.slide)
    }
}
