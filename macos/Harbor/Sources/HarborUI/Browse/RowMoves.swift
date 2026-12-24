import AppKit
import HarborKit
import SwiftUI

/// Takes a row of cards along with a plain mouse (row.tsx): arrows at its edges, by the hand with a
/// throw at the end, and a card flush at its start after a sideways swipe.
struct RowMoves: ViewModifier {
    let hand: RowHand
    let stride: CGFloat
    /// What stands under the cards' pictures: the arrows are halfway up the pictures.
    var words: CGFloat = 0
    @State private var ends = Ends()
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Ends: Equatable { var back = false, on = false, view: CGFloat = 0 }

    func body(content: Content) -> some View {
        let _ = hand.set(stride: stride, fromRight: direction == .rightToLeft, reduce: reduceMotion)
        content
            .onScrollGeometryChange(for: Ends.self) { [direction] g in
                let at = g.scrolled(direction, inset: Theme.pageInset), room = g.contentSize.width - g.containerSize.width
                return Ends(back: at > 8, on: room - at > 8, view: g.containerSize.width)
            } action: { [hand] _, now in hand.view = now.view; ends = now }
            .highPriorityGesture(drag)
            .overlay(alignment: .leading) { EdgeArrow(symbol: "chevron.backward", side: -1, words: tr("Scroll left"), on: ends.back, under: words) { hand.turn(-1) } }
            .overlay(alignment: .trailing) { EdgeArrow(symbol: "chevron.forward", side: 1, words: tr("Scroll right"), on: ends.on, under: words) { hand.turn(1) } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { hand.drag($0.translation.width) }
            .onEnded { hand.drop(speed: $0.velocity.width) }
    }
}

/// `RowMoves` for a row that keeps no hand of its own: a `RowHook` in what it scrolls finds it.
struct HandledRow: ViewModifier {
    let stride: CGFloat
    var words: CGFloat = 0
    var begins: () -> Void = {}
    @State private var hand = RowHand()

    func body(content: Content) -> some View {
        content.environment(\.rowGlide, hand.glide).modifier(RowMoves(hand: hand, stride: stride, words: words)).onAppear { hand.begins = begins }
    }
}

struct RowHook: View {
    @Environment(\.rowGlide) private var glide
    var body: some View { if let glide { GlideHook(glide: glide).frame(width: 0, height: 0) } }
}

extension EnvironmentValues { @Entry fileprivate var rowGlide: ScrollGlide? }

/// What a row does by hand. Nothing is drawn from it.
@MainActor
final class RowHand {
    let glide = ScrollGlide(vertical: false)
    /// Called as a drag begins.
    var begins: () -> Void = {}
    /// A card stands open in it: its cards are not a stride apart.
    var uneven = false
    /// The room between the page's margins.
    fileprivate var view: CGFloat = 0
    private var stride = 1.0, reduce = false
    private var taken: Double?
    private var swiping = false
    private var settling: Task<Void, Never>?
    private var watches: [NSObjectProtocol] = []

    init() { glide.found = { [weak self] in self?.watch() } }
    isolated deinit { watches.forEach(NotificationCenter.default.removeObserver); glide.stop() }

    fileprivate func set(stride: CGFloat, fromRight: Bool, reduce: Bool) { self.stride = stride; glide.fromRight = fromRight; self.reduce = reduce }

    private var steps: RowSteps {
        RowSteps(stride: stride, view: view, most: glide.most)
    }

    private func go(_ to: Double, short: Bool = false) { glide.glide(to: to, seconds: reduce ? 0 : RowSteps.seconds(to - glide.at, short: short)) }

    func turn(_ way: Int) { settling?.cancel(); go(steps.turned(glide.at, by: way)) }

    func drag(_ x: CGFloat) {
        if taken == nil { settling?.cancel(); glide.stop(); taken = glide.at; begins() }
        let along = glide.fromRight ? x : -x
        glide.at = (taken ?? 0) + along
    }

    func drop(speed: CGFloat) {
        guard taken != nil else { return }
        taken = nil
        go(steps.thrown(glide.at, speed: glide.fromRight ? speed : -speed))
    }

    // MARK: Swipes

    /// A wheel's scrolling has no end to be told of: it is over when no more of it came for a moment.
    private func watch() {
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
        guard let scroll = glide.scroll else { return }
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (RowHand) -> Void) {
            watches.append(NotificationCenter.default.addObserver(forName: name, object: scroll, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { act(self) } } })
        }
        on(NSScrollView.willStartLiveScrollNotification) { $0.swiping = true; $0.settling?.cancel(); $0.glide.stop() }
        on(NSScrollView.didLiveScrollNotification) { $0.glide.stop(); $0.settleSoon(200) }
        on(NSScrollView.didEndLiveScrollNotification) { $0.swiping = false; $0.settleSoon(40) }
    }

    private func settleSoon(_ ms: Int) {
        settling?.cancel()
        guard !swiping else { return }
        settling = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(ms))) != nil, let self, taken == nil, !uneven else { return }
            let s = steps
            guard s.most > 0, abs(s.settled(glide.at) - glide.at) > 1 else { return }
            go(s.settled(glide.at), short: true)
        }
    }
}

/// The arrow at a row's edge, there while the pointer is.
private struct EdgeArrow: View {
    let symbol: String
    let side: CGFloat
    let words: String
    let on: Bool
    let under: CGFloat
    let action: () -> Void
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = on && over
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.95), radius: 7, y: 2)
                .scaleEffect(shown || reduceMotion ? 1 : 0.6)
                .offset(x: shown || reduceMotion ? 0 : side * 10)
                .opacity(shown ? 1 : 0)
                .animation(reduceMotion ? .easeOut(duration: 0.16) : .timingCurve(0.34, 1.45, 0.5, 1, duration: 0.32), value: shown)
                .offset(y: -under / 2)
                .frame(width: 64).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .allowsHitTesting(on)
        .accessibilityLabel(words).accessibilityHidden(!on)
    }
}
