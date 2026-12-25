import SwiftUI

/// When the bar at the bottom, shrunk by scrolling down, comes back: a clear pull back up does it, wherever the page
/// stands. The system alone waits for the page's top. And whether it should be shrunk by now, for want of a better answer.
struct BarRule {
    static let pull: CGFloat = 24
    /// So far down again, and a new pull counts from there.
    static let slack: CGFloat = 4
    /// iOS shrinks the bar once one movement of the finger, with what it runs on, takes the page this far down.
    static let shrinks: CGFloat = 64
    /// Pulled back, and not gone down since.
    private(set) var back = false
    private(set) var shrunk = false
    /// Where the page turned last: its lowest point while it goes down, its highest once it is pulled back.
    private var turn: CGFloat?
    /// Where it stands, and where it stood when the finger came down.
    private var at: CGFloat = 0, start: CGFloat = 0
    private var most: CGFloat = 0
    private var page: AnyHashable?

    /// The page stands `y` below its top, of `most` it can go. Past either end it only bounces, and that is no pull.
    mutating func moved(to y: CGFloat, of most: CGFloat, on page: AnyHashable) {
        let y = min(max(y, 0), max(most, 0)), shorter = most < self.most
        at = y
        self.most = most
        // One that opens at its top has the bar whole, as every top has. One that got shorter moved without a finger.
        guard page == self.page, !shorter, let turn else {
            if page != self.page, y == 0, shrunk { back = true; shrunk = false }
            self.page = page; self.turn = y; start = y
            return
        }
        if back {
            if y - turn > Self.slack { back = false; self.turn = y } else { self.turn = min(turn, y) }
        } else if turn - y >= Self.pull { back = true; self.turn = y; start = y } else { self.turn = max(turn, y) }
        if back || y == 0 { shrunk = false } else if y - start > Self.shrinks { shrunk = true }
    }

    /// The finger came down on the page.
    mutating func touched() { start = at }

    /// Another tab: the bar is there whole, until its page goes down.
    mutating func opens() { back = true; shrunk = false; page = nil; turn = nil }
}

/// The one bar there is, and how the pages under it move.
@MainActor
@Observable
final class BarDesk {
    static let shared = BarDesk()
    /// For the moment it takes to draw the bar out. iOS looks at this only when a finger comes down, so held any longer
    /// the next scroll down would leave the bar standing.
    private(set) var holds = false
    /// What is to be seen of the bar decides; the rule's guess stands in where that can't be told.
    var shrunk: Bool { BarLook.names(in: System.window).map { $0 < 2 } ?? rule.shrunk }
    @ObservationIgnored private var rule = BarRule()
    @ObservationIgnored private var release: Task<Void, Never>?

    func moved(_ s: PageSpot, on page: AnyHashable) {
        let held = rule.back
        rule.moved(to: s.y, of: s.most, on: page)
        if rule.back, !held { hold() }
    }

    /// A page is in front again. It tells how it stands only once it moves, and at its top the bar is whole.
    func comesBack(_ s: PageSpot, on page: AnyHashable) {
        if s.y <= 0, shrunk { opens() }
        moved(s, on: page)
    }

    func touched() { rule.touched() }
    func opens() { rule.opens(); hold() }

    private func hold() {
        holds = true
        release?.cancel()
        release = Task {
            // Whole again, it needs no more holding; where that can't be told, the moment the drawing takes is waited out.
            for _ in 0..<25 {
                guard (try? await Task.sleep(for: .milliseconds(16))) != nil else { return }
                if let n = BarLook.names(in: System.window), n > 1 { break }
            }
            holds = false
        }
    }
}

/// The bar as it stands on the screen. iOS doesn't say whether it is shrunk, and it can also be drawn out by a press on it.
@MainActor
enum BarLook {
    /// How many tabs show their names; nil where the bar has none to look at.
    static func names(in window: UIView?) -> Int? {
        guard let window, let bar = first(UITabBar.self, in: window) else { return nil }
        var all = 0, seen: Set<String> = []
        func look(_ v: UIView, _ alpha: CGFloat) {
            let alpha = v.isHidden ? 0 : alpha * v.alpha
            if let l = v as? UILabel, let t = l.text, !t.isEmpty { all += 1; if alpha > 0.5 { seen.insert(t) } }
            for s in v.subviews { look(s, alpha) }
        }
        look(bar, 1)
        return all == 0 ? nil : seen.count
    }

    private static func first<V: UIView>(_ kind: V.Type, in v: UIView) -> V? { (v as? V) ?? v.subviews.lazy.compactMap { first(kind, in: $0) }.first }
}

/// How far down a page stands, in steps no finer than the rule needs.
struct PageSpot: Equatable {
    let y: CGFloat, most: CGFloat
    init(y: CGFloat, most: CGFloat) { self.y = y; self.most = most }
    init(_ g: ScrollGeometry) {
        y = ((g.contentOffset.y + g.contentInsets.top) / 4).rounded() * 4
        most = ((g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height) / 4).rounded() * 4
    }
}

/// Laid around a tab's first page and every page opened from there: whatever scrolls down it tells the bar.
struct MovesBar: ViewModifier {
    let tab: PhoneTab
    /// The way to it; nil for the tab's first page.
    var step: Step?
    /// Not states of their own: nothing is drawn from them.
    private final class Last { var spot: PageSpot?, shown = false }
    @State private var id = UUID()
    @State private var last = Last()
    @State private var way = Way.shared

    func body(content: Content) -> some View {
        let front = way.steps[tab]?.last == step
        content.onScrollGeometryChange(for: PageSpot.self) { PageSpot($0) } action: { _, now in last.spot = now; if front { BarDesk.shared.moved(now, on: id) } }
            // A swipe back shows it while the finger still decides, and it tells how it stands: it is in front once the other page has gone, too.
            .onAppear { last.shown = true; if front { comes() } }.onDisappear { last.shown = false }
            .onChange(of: front) { _, on in if on, last.shown { comes() } }
            .onScrollPhaseChange { _, now in if now == .interacting { BarDesk.shared.touched() } }
    }

    private func comes() { if let s = last.spot { BarDesk.shared.comesBack(s, on: id) } }
}
