import HarborKit
import SwiftUI

/// The titles of a row as cards side by side, and which is in the middle.
struct CardDeck: Hashable {
    var titles: [TitleRef]
    var index: Int
    let row: String
    /// Opened out to the full view: so it is again after a page opened from there is left.
    var full = false

    init?(titles: [TitleRef], at id: String, row: String) {
        guard let at = titles.firstIndex(where: { $0.id == id }) else { return nil }
        self.titles = titles; index = at; self.row = row
    }

    var shown: String { titles[index].id }

    /// The row has changed: the title in the middle stays there, if it is still in it.
    mutating func takes(_ latest: [TitleRef]) {
        guard !latest.isEmpty else { return }
        let was = shown
        titles = latest
        index = latest.firstIndex { $0.id == was } ?? min(index, latest.count - 1)
    }
}

/// How far a card's panel is drawn up over its picture: 0 is the card, `rise` the full view, and past that it scrolls as a page does.
/// The picture a card grows out of and goes back into.
struct CardOrigin {
    var frame: CGRect
    /// The lying picture of a big card, rounded at the top only; otherwise a poster.
    var wide: Bool
    var corners: (top: CGFloat, bottom: CGFloat) { wide ? (20, 0) : (Theme.poster, Theme.poster) }
}

enum CardLift {
    /// How much of that picture lies over the card: all of it while the card is small, so none of its words show through.
    static func cover(grown: CGFloat) -> CGFloat { min(1, max(0, (0.7 - grown) / 0.4)) }

    /// So far of the way, thrown or dragged, is meant.
    static let part: CGFloat = 0.2
    /// So far below its place, the card is let go of.
    static let away: CGFloat = 40
    /// A flick down, by the speed it is let go at (points a millisecond), is meant however little way it had come.
    static let flick: CGFloat = 0.5, flickedFrom: CGFloat = 10

    /// Where a drag that `began` there, and would end at `aim`, comes to rest.
    static func rest(aim: CGFloat, began: CGFloat, rise: CGFloat) -> CGFloat {
        if began > rise + 1 { return max(aim, rise) }
        if began < rise / 2 { return aim > rise * part ? rise : 0 }
        return aim >= rise ? aim : aim > rise * (1 - part) ? rise : 0
    }

    static func closes(pull: CGFloat, speed: CGFloat, began: CGFloat) -> Bool { began < 1 && (pull > away || pull > flickedFrom && speed < -flick) }

    /// Not wholly on the screen: the row or page scrolls to it while the cards lie over it.
    static func unseen(_ frame: CGRect?, in window: CGRect) -> Bool { frame.map { !window.contains($0) } ?? true }
}

/// Where a tap on a card opens the swipeable cards: the row's titles as they are now, and how it goes on.
struct DeckSource {
    let row: String
    let titles: @MainActor () -> [TitleRef]
    var goesOn: (@MainActor () -> Void)?
}

/// A step is told apart by what it holds; two sources of one row are one.
extension DeckSource: Hashable {
    nonisolated static func == (a: Self, b: Self) -> Bool { a.row == b.row }
    nonisolated func hash(into h: inout Hasher) { h.combine(row) }
}

extension EnvironmentValues {
    @Entry var opensDeck: DeckSource?
}

/// Lays the scroll view under the cards where their poster can be seen: closed, a card then goes back into it.
struct FollowsCards: ViewModifier {
    /// Whose cards; nil for a page that is all one grid.
    var row: String?
    var way = Way.shared

    func body(content: Content) -> some View {
        ScrollViewReader { scroll in
            content.onChange(of: way.deck?.shown) { was, now in
                // Not as they open: that poster was just pressed, and stays where it is.
                guard was != nil, let now, let deck = way.deck, row == nil || row == deck.row,
                      CardLift.unseen(Way.shared.posters["\(deck.row)|\(now)"]?.frame, in: System.window?.bounds ?? .zero) else { return }
                scroll.scrollTo(now, anchor: .center)
            }
        }
    }
}
