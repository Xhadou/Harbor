import AppKit
import SwiftUI

/// Whether one card is the lifted one. Each card reads only its own, so moving from one card to
/// the next redraws two cards and not the page.
@MainActor
@Observable
final class Lit { fileprivate(set) var on = false }

/// Which card of a page has the pointer or the keyboard, and what the arrow keys do from there.
@MainActor
@Observable
final class CardNav {
    /// One row of cards, or a grid's cards with how many stand side by side.
    struct Line {
        var row: String
        var items: [String]
        var columns: Int?
    }

    struct Target: Equatable {
        var id: CardID
        var row: Bool
        /// In a grid, where the row is as long as the page.
        var grid = false
        var turn: Int
    }

    /// Where the keys have moved to, for the page to scroll there. The pointer never sets it: a
    /// card under it is in view already.
    private(set) var target: Target?

    /// A place of the page asked for by name, brought up under its top.
    private(set) var jump: (scroll: (ScrollViewProxy) -> Void, turn: Int)?
    /// Told by the very type the page names its places in: a lazy list doesn't find one wrapped in another.
    func jump<ID: Hashable>(to id: ID, top: Bool = false) { jump = ({ $0.scrollTo(id, anchor: top ? .top : UnitPoint(x: 0, y: 0.12)) }, (jump?.turn ?? 0) + 1) }

    /// The button in a row's heading ("See all"): one more to the right after the row's last card.
    static let end = "#end"

    #if HARBOR_DRIVE
    @ObservationIgnored var lines: () -> [Line] = { [] } { didSet { DevDrive.cards = self } }
    func point(_ id: CardID?) { under = id; set(id) }
    #else
    @ObservationIgnored var lines: () -> [Line] = { [] }
    #endif
    @ObservationIgnored private(set) var focus: CardID?
    /// Where the keys start from while no card is lifted.
    @ObservationIgnored var home: CardID?
    @ObservationIgnored let frames = FrameBook()
    /// Whether any card is lifted.
    @ObservationIgnored let someLit = Lit()
    /// The poster that opens into its trailer when it is stayed on.
    @ObservationIgnored let previews = CardPreviews()
    /// The first card in view of each row, so going down keeps to the same place on screen.
    @ObservationIgnored var first: [String: Int] = [:]
    @ObservationIgnored private var lits: [CardID: Lit] = [:]
    @ObservationIgnored private var presses: [CardID: () -> Void] = [:]
    @ObservationIgnored private var clears: [CardID: () -> Void] = [:]
    @ObservationIgnored private var lastKey = Date.distantPast
    /// Where the pointer rested at the last key: until it moves, what slides under it isn't pointed at.
    @ObservationIgnored private var rested: CGPoint?
    /// The card the pointer is over, lifted or not.
    @ObservationIgnored private var under: CardID?
    @ObservationIgnored private var rolling = false
    /// The last step went up or left.
    @ObservationIgnored private var way = false
    /// When a page of cards was last scrolled.
    private(set) static var lastMove = Date.distantPast
    @ObservationIgnored private var dwelling: Task<Void, Never>?
    /// What the arrow keys do while a card is carried by them; false when none is.
    @ObservationIgnored var carrying: ((Int, Int) -> Bool)?
    /// Called when a card has been stayed on for a moment.
    @ObservationIgnored var onDwell: ((CardID) -> Void)?

    func lit(_ id: CardID) -> Lit {
        if let l = lits[id] { return l }
        let l = Lit()
        l.on = focus == id
        lits[id] = l
        return l
    }

    func pressing(_ id: CardID, _ action: @escaping () -> Void) { presses[id] = action }
    /// What Delete does on a card.
    func clearing(_ id: CardID, _ action: @escaping () -> Void) { clears[id] = action }

    func set(_ id: CardID?) {
        guard id != focus else { return }
        if let old = focus { lits[old]?.on = false }
        focus = id
        if let id { lit(id).on = true }
        if someLit.on != (id != nil) { someLit.on = id != nil }
        previews.focus(id, keys: Date().timeIntervalSince(lastKey) < 0.8)
        dwelling?.cancel()
        guard let id, onDwell != nil else { return }
        dwelling = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(180))) != nil else { return }
            self?.onDwell?(id)
        }
    }

    func hover(_ id: CardID, _ inside: Bool) {
        // Cards sliding under a still pointer while the keys scroll the page aren't a hover.
        if inside { under = id } else if under == id { under = nil }
        if Date().timeIntervalSince(lastKey) < 0.8 || rolling || rested == NSEvent.mouseLocation { return }
        if inside { set(id) } else if focus == id { set(nil) }
    }

    /// Cards passing under the pointer while the page is scrolled don't lift: each would start and
    /// drop its movement within a few frames. The one it comes to rest on does.
    /// Told of each movement, as a wheel's scrolling has no beginning or end to be told of.
    func moved() {
        Self.lastMove = Date()
        guard !rolling else { return }
        rolling = true
        Task { [weak self] in
            while self != nil, Date().timeIntervalSince(Self.lastMove) < 0.14 { try? await Task.sleep(for: .milliseconds(50)) }
            guard let self else { return }
            rolling = false
            if Date().timeIntervalSince(lastKey) >= 0.8 { set(under) }
        }
    }

    /// Returns once no page of cards has moved for a moment, or after `limit`.
    static func rest(within limit: Duration) async {
        let end = ContinuousClock.now + limit
        while Date().timeIntervalSince(lastMove) < 0.15, ContinuousClock.now < end, (try? await Task.sleep(for: .milliseconds(50))) != nil {}
    }

    /// Moves by keys. False when there is nowhere to go that way, so the page can do something else.
    @discardableResult
    func move(dx: Int, dy: Int) -> Bool {
        if carrying?(dx, dy) == true { keyed(); return true }
        let all = lines().filter { !$0.items.isEmpty }
        guard let top = all.first else { return false }
        keyed()
        way = dx < 0 || dy < 0
        guard let f = focus ?? home, let r = all.firstIndex(where: { $0.row == f.row }), let c = place(f, in: all[r]) else {
            // What it stood on has gone: on from the same row, where that is still there.
            let near = focus.flatMap { f in all.first { $0.row == f.row } } ?? top
            go(CardID(row: near.row, item: near.items[min(first[near.row] ?? 0, near.items.count - 1)]), row: true)
            return true
        }
        let line = all[r]
        if dx != 0 {
            let to = c + dx
            if to == line.items.count, let end = end(of: line) { go(end, row: false); return true }
            guard line.items.indices.contains(to) else { return false }
            go(CardID(row: line.row, item: line.items[to]), row: false)
            return true
        }
        if let n = line.columns {
            let to = c + dy * n
            let lastRow = (line.items.count - 1) / n
            if line.items.indices.contains(to) { go(CardID(row: line.row, item: line.items[to]), row: false); return true }
            if dy > 0, c / n < lastRow { go(CardID(row: line.row, item: line.items[line.items.count - 1]), row: false); return true }
        }
        let next = r + dy
        guard all.indices.contains(next) else { return false }
        let slot = line.columns.map { c % $0 } ?? c - (first[line.row] ?? 0)
        let there = all[next]
        let at: Int
        if let n = there.columns {
            at = dy > 0 ? min(slot, there.items.count - 1) : min((there.items.count - 1) / n * n + min(slot, n - 1), there.items.count - 1)
        } else {
            at = min(max((first[there.row] ?? 0) + max(slot, 0), 0), there.items.count - 1)
        }
        go(CardID(row: there.row, item: there.items[at]), row: true)
        return true
    }

    private func end(of line: Line) -> CardID? {
        let id = CardID(row: line.row, item: Self.end)
        return line.columns == nil && presses[id] != nil ? id : nil
    }

    private func place(_ f: CardID, in line: Line) -> Int? {
        line.items.firstIndex(of: f.item) ?? (f.item == Self.end && end(of: line) != nil ? line.items.count : nil)
    }

    /// Whether what is happening was asked for with the keys.
    var justKeyed: Bool { Date().timeIntervalSince(lastKey) < 0.8 }

    private func keyed() {
        lastKey = Date()
        rested = NSEvent.mouseLocation
    }

    private func go(_ id: CardID, row: Bool) {
        SoundDesk.shared.play(id.item == Self.end ? .step : .card(up: way))
        set(id)
        target = Target(id: id, row: row, grid: lines().first { $0.row == id.row }?.columns != nil, turn: (target?.turn ?? 0) + 1)
    }

    /// Brings a card that has grown wholly into view.
    func reveal(_ id: CardID) { target = Target(id: id, row: false, turn: (target?.turn ?? 0) + 1) }

    /// Delete on the focused card: it goes, and the one beside it is lifted.
    func clear() -> Bool {
        guard let f = focus, let action = clears[f] else { return false }
        let last = lines().first { $0.row == f.row }?.items.last == f.item
        if last || !move(dx: 1, dy: 0), !move(dx: -1, dy: 0) { set(nil) }
        clears[f] = nil
        action()
        return true
    }

    /// Return on the focused card.
    func press() -> Bool {
        guard let f = focus, let action = presses[f] else { return false }
        keyed()
        SoundDesk.shared.play(.open)
        action()
        return true
    }
}

/// A card that can be pointed at, reached with the keys and pressed. `press` gets where it stands
/// in the window, for the page to grow out of.
struct CardButton<Content: View>: View {
    let id: CardID
    let nav: CardNav
    var scrolls = true
    let press: (CGRect?) -> Void
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        let on = nav.lit(id).on
        let act = { press(nav.frames[id.key]) }
        let _ = nav.pressing(id, act)
        Button(action: act) { content(on) }
            .buttonStyle(CardPress(id: id, nav: nav, lit: on))
            .sounds(.open)
            .onHover { nav.hover(id, $0) }
            .id(id.key)
    }
}

/// Says where the card is only while it is the lifted or pressed one: a page of cards that each
/// reported their place would do so on every frame of a scroll.
private struct CardPress: ButtonStyle {
    let id: CardID
    let nav: CardNav
    let lit: Bool

    func makeBody(configuration: Configuration) -> some View {
        let live = lit || configuration.isPressed
        configuration.label
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect?.self) { live ? $0.frame(in: .global) : nil } action: { rect in
                if let rect { nav.frames.set(id.key, rect) }
            }
    }
}

/// Scrolls to what the keys moved to: the row in the page, then the card in its row. One
/// `scrollTo` moves only the scroll view nearest its target, so both are needed.
struct KeyScroller: View {
    let nav: CardNav
    let proxy: ScrollViewProxy

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: nav.jump?.turn) {
                guard let j = nav.jump else { return }
                withAnimation(Motion.open) { j.scroll(proxy) }
            }
            .onChange(of: nav.target) { _, t in
                guard let t else { return }
                withAnimation(Motion.quick) {
                    if t.grid { proxy.scrollTo(t.id.key, anchor: .center) } else {
                        if t.row { proxy.scrollTo(t.id.row, anchor: .center) }
                        proxy.scrollTo(t.id.key)
                    }
                }
            }
    }
}

extension View {
    /// On a scroll view of cards: tells them when it moves.
    func quiets(_ nav: CardNav) -> some View {
        onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { _, _ in nav.moved() }
    }

    /// Delete, whichever of its characters the keyboard sends (`KeyEquivalent.delete` is only one of them).
    func onDeleteKey(_ press: @escaping () -> KeyPress.Result) -> some View {
        onKeyPress(characters: CharacterSet(charactersIn: "\u{8}\u{7F}\u{F728}"), phases: .down) { _ in press() }
    }

    /// The arrow keys, Return and Escape for a page of cards.
    func cardKeys(_ nav: CardNav, focused: FocusState<Bool>.Binding, when active: Bool, model: AppModel, escape: (() -> Void)? = nil) -> some View {
        holdsKeys(focused, when: active && !model.center.isOpen, model: model)
            // Under a question the page still has the focus, where nothing in the question takes it.
            .onSideKeys { if model.desk.dialog != nil { return .ignored }; nav.move(dx: $0, dy: 0); return .handled }
            .onKeyPress(.upArrow) { if model.desk.dialog != nil { return .ignored }; nav.move(dx: 0, dy: -1); return .handled }
            .onKeyPress(.downArrow) { if model.desk.dialog != nil { return .ignored }; nav.move(dx: 0, dy: 1); return .handled }
            .onKeyPress(.return) { model.desk.dialog == nil && nav.press() ? .handled : .ignored }
            .onDeleteKey { model.desk.dialog == nil && nav.clear() ? .handled : .ignored }
            .onKeyPress(.escape) {
                guard let escape else { return .ignored }
                escape()
                return .handled
            }
    }
}
