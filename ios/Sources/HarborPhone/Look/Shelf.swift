import HarborKit
import SwiftUI

extension EnvironmentValues {
    /// The width of the page: cards take their size from it, so a row always shows part of the next card.
    @Entry var pageWidth: CGFloat = 402
    /// What pages grow out of (`Way.open(_:from:)`).
    @Entry var zoom: Namespace.ID?
}

/// How large cards are on a page of this width.
enum CardSize {
    static func poster(_ page: CGFloat) -> CGFloat { min(150, max(104, ((page - Theme.inset - Theme.gap * 3) / 2.8).rounded())) }
    static func wide(_ page: CGFloat) -> CGFloat { min(340, max(230, ((page - Theme.inset - Theme.gap) / 1.38).rounded())) }
    /// What goes on, and what came out: smaller than a wide card and a little higher, as its line of words stands in the picture.
    static func again(_ page: CGFloat) -> CGFloat { min(310, max(220, (page * 0.6).rounded())) }
    /// Its height to its width.
    static let againHeight: CGFloat = 0.7
    /// A grid across the page: how many stand beside each other.
    static func across(_ page: CGFloat) -> Int { max(3, Int((page - Theme.inset * 2 + Theme.gap) / (118 + Theme.gap))) }
}

/// The name over a row; pressed it opens all of it, where there is more.
struct ShelfHead: View {
    let title: String
    var note: String?
    var more: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if let more { Button(action: more) { line(true) }.buttonStyle(.sinks) } else { line(false) }
        }
        .padding(.horizontal, Theme.inset).accessibilityAddTraits(.isHeader)
    }

    private func line(_ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(title).font(.title3.bold()).foregroundStyle(Theme.ink).lineLimit(size.isAccessibilitySize ? 4 : 2).multilineTextAlignment(.leading)
                if on { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle) }
            }
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
        // Pressed as high as a finger needs, without standing further from its row.
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle().inset(by: -10))
    }
}

/// A row that goes sideways, its cards stopping at the page's edge.
struct Shelf<Items: RandomAccessCollection, Card: View>: View where Items.Element: Identifiable {
    let title: String
    var note: String?
    var more: (() -> Void)?
    var gap = Theme.gap
    /// How high its cards are at least: come up in the middle of a scroll, a row now and then stood at no height, its cards never made.
    var least: CGFloat?
    let items: Items
    /// Under a heading that stands elsewhere.
    var headless = false
    /// The cards this row deals, where it deals any.
    var follows: String?
    @ViewBuilder let card: (Items.Element) -> Card

    init(_ title: String, note: String? = nil, items: Items, gap: CGFloat = Theme.gap, least: CGFloat? = nil, headless: Bool = false, follows: String? = nil, more: (() -> Void)? = nil, @ViewBuilder card: @escaping (Items.Element) -> Card) {
        self.title = title; self.note = note; self.items = items; self.gap = gap; self.least = least; self.headless = headless; self.follows = follows; self.more = more; self.card = card
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !headless { ShelfHead(title: title, note: note, more: more) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: gap) { ForEach(items) { card($0) } }.scrollTargetLayout().frame(minHeight: least, alignment: .top)
            }
            .contentMargins(.horizontal, Theme.inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.hidden).scrollClipDisabled()
            .modifier(FollowsCards(row: follows ?? ""))
        }
    }
}

/// A row of titles as every page has it: posters, or the ten most watched with their numbers.
struct TitleShelf: View {
    let id: String
    let title: String
    var note: String?
    let items: [TitleRef]
    var ranked = false
    /// Opens all of it.
    var more: (() -> Void)?
    /// Asks for what comes after, as the row's end comes near.
    var goesOn: (() -> Void)?
    var headless = false
    /// A tap opens the swipeable cards with these titles.
    var deck: DeckSource?
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page
    @Environment(\.cardLook) private var look

    private struct Placed: Identifiable { let n: Int; let title: TitleRef; var id: String { title.id } }

    var body: some View {
        let width = CardSize.poster(page), last = (items.dropLast(5).last ?? items.last)?.id, lined = !ranked && look.tick && items.contains { app.browse?.isWatched($0) == true }
        Shelf(title, note: note, items: items.enumerated().map { Placed(n: $0 + 1, title: $1) }, gap: ranked ? 4 : Theme.gap, headless: headless, follows: deck?.row, more: more) { t in
            Group {
                if ranked { RankedCard(title: t.title, place: t.n, row: id, width: width) } else { PosterCard(title: t.title, row: id, width: width, lined: lined) }
            }
            // Also where that card is on screen already: a short row, or one that few came to.
            .onChange(of: t.id == last, initial: true) { _, on in if on { goesOn?() } }
        }
        .environment(\.opensDeck, deck)
    }
}

/// Titles side by side down a page, and what comes after them as the end comes near.
struct TitleWall: View {
    let id: String
    let items: [TitleRef]
    /// More is on its way.
    var going = false
    /// It didn't come: said at the end, with the way on.
    var stuck = false
    var notes: [String: String] = [:]
    var goesOn: (() -> Void)?
    @Environment(\.pageWidth) private var page
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let across = size.isAccessibilitySize ? 2 : CardSize.across(page), last = items.dropLast(across * 3).last?.id ?? items.last?.id
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gap, alignment: .top), count: across), spacing: 18) {
            ForEach(items) { t in PosterCard(title: t, row: id, note: notes[t.id]).onChange(of: t.id == last, initial: true) { _, on in if on { goesOn?() } } }
            if going, !stuck {
                ForEach(0..<(items.isEmpty ? across * 4 : across), id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.poster).fill(Theme.surface).aspectRatio(2 / 3, contentMode: .fit) }.accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.inset)
        if stuck { Missing(words: tr("Couldn't load more.")) { goesOn?() }.padding(.top, 12).transition(.opacity) }
    }
}
