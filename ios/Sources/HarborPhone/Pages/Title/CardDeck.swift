import HarborKit
import SwiftUI

/// The titles of a row as cards side by side, and which is in the middle.
struct CardDeck: Hashable {
    var titles: [TitleRef]
    var index: Int
    let row: String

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

/// What a card does when it is let go after a drag.
enum CardDrag {
    enum End: Equatable { case open, close, stay }
    /// So much of the height, dragged or flicked, is meant.
    static let part: CGFloat = 0.18

    /// So much of the height, on the way back as it is let go, takes the drag back.
    static let back: CGFloat = 0.05

    static func end(moved: CGSize, predicted: CGSize, height: CGFloat) -> End {
        guard abs(moved.height) > abs(moved.width) else { return .stay }
        let enough = height * part
        guard abs(moved.height) - predicted.height * (moved.height < 0 ? -1 : 1) < height * back else { return .stay }
        if moved.height < 0 { return min(moved.height, predicted.height) < -enough ? .open : .stay }
        return max(moved.height, predicted.height) > enough ? .close : .stay
    }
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

/// Whether a pull down on a page pulled up from a card goes back to it: only one that began at the top, with the finger down.
struct PullBack {
    static let far: CGFloat = 110
    private var began = false
    /// The finger took hold, this far down the page.
    mutating func touched(at offset: CGFloat) { began = offset <= 1 }
    mutating func ended() { began = false }
    func goes(at offset: CGFloat) -> Bool { began && offset < -Self.far }
}

extension EnvironmentValues {
    @Entry var opensDeck: DeckSource?
}
