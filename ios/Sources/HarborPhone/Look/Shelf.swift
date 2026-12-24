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
    static func poster(_ page: CGFloat) -> CGFloat { min(150, max(104, ((page - Theme.inset - Theme.gap * 3) / 2.95).rounded())) }
    static func wide(_ page: CGFloat) -> CGFloat { min(340, max(230, ((page - Theme.inset - Theme.gap) / 1.38).rounded())) }
    /// A grid across the page: how many stand beside each other.
    static func across(_ page: CGFloat) -> Int { max(3, Int((page - Theme.inset * 2 + Theme.gap) / (118 + Theme.gap))) }
}

/// The name over a row; pressed it opens all of it, where there is more.
struct ShelfHead: View {
    let title: String
    var note: String?
    var more: (() -> Void)?

    var body: some View {
        Group {
            if let more { Button(action: more) { line(true) }.buttonStyle(.sinks) } else { line(false) }
        }
        .padding(.horizontal, Theme.inset).accessibilityAddTraits(.isHeader)
    }

    private func line(_ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(title).font(.title3.bold()).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                if on { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle) }
            }
            if let note { Text(note).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
    }
}

/// A row that goes sideways, its cards stopping at the page's edge.
struct Shelf<Items: RandomAccessCollection, Card: View>: View where Items.Element: Identifiable {
    let title: String
    var note: String?
    var more: (() -> Void)?
    var gap = Theme.gap
    let items: Items
    @ViewBuilder let card: (Items.Element) -> Card

    init(_ title: String, note: String? = nil, items: Items, gap: CGFloat = Theme.gap, more: (() -> Void)? = nil, @ViewBuilder card: @escaping (Items.Element) -> Card) {
        self.title = title; self.note = note; self.items = items; self.gap = gap; self.more = more; self.card = card
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfHead(title: title, note: note, more: more)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: gap) { ForEach(items) { card($0) } }.scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.inset, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}
