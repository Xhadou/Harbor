import HarborKit
import SwiftUI

/// The sizes every row and grid takes from the window: one place, so a placeholder is as tall as
/// what replaces it.
struct CardSizes: Equatable {
    var available: CGFloat
    var poster: CGFloat
    var wide: CGFloat
    var tile: CGFloat
    var person: CGFloat
    /// A grid across the page: its cards fill the width with no part of another.
    var columns: Int
    var gridPoster: CGFloat
    var wideColumns: Int
    var gridWide: CGFloat

    static let words: CGFloat = 44
    /// A row of people, their names included.
    var people: CGFloat { PersonCard.tall(person) + 8 + Self.words }
    static let gridGap: CGFloat = 20
    /// From a row's name to its cards: enough that a lifted card stays clear of it.
    static let headGap: CGFloat = 18

    @MainActor init(width: CGFloat, windowWidth: CGFloat) {
        available = max(width - Theme.pageInset, 300)
        let posterMin = RowFit.posterMin * PageFit.shared.poster
        poster = RowFit.fit(available: available, min: posterMin, windowWidth: windowWidth).cell
        wide = RowFit.fit(available: available, min: 260, windowWidth: windowWidth).cell
        tile = RowFit.fit(available: available, min: 200, windowWidth: windowWidth).cell
        person = RowFit.fit(available: available, min: 128, windowWidth: windowWidth).cell
        let across = max(width - Theme.pageInset * 2, 260)
        func grid(_ min: CGFloat, least: Int) -> (Int, CGFloat) {
            let target = RowFit.target(min: min, windowWidth: windowWidth)
            let n = max(least, Int(((across + Self.gridGap) / (target + Self.gridGap)).rounded()))
            return (n, ((across - CGFloat(n - 1) * Self.gridGap) / CGFloat(n)).rounded(.down))
        }
        (columns, gridPoster) = grid(posterMin, least: 2)
        (wideColumns, gridWide) = grid(270, least: 2)
    }
}

// MARK: Rows

/// A row's name and what stands beside it, with a way to all of it.
struct RowHeading: View {
    let title: String
    var kicker: String?
    var addon: String?
    var all: (() -> Void)?
    /// The row it stands over, for the arrow keys to reach its button.
    var over: (nav: CardNav, row: String)?
    @Environment(\.cardLook) private var look
    @Environment(\.rowTools) private var tools
    @Environment(\.rowName) private var own

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(own ?? title).font(.system(size: 17 * look.rowScale, weight: .semibold)).foregroundStyle(Theme.ink)
            if let kicker, !kicker.isEmpty {
                Text(kicker).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            } else if let label = addonLabel(title: title, addon: addon) {
                Text(label).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
            }
            Spacer(minLength: 12)
            if let tools { tools.transition(.opacity) }
            if let all {
                let button = QuietButton(title: tr("View all"), symbol: "chevron.forward", action: all)
                if let over { button.ends(over.row, over.nav, all) } else { button }
            }
        }
        .lineLimit(1)
        .frame(height: 22)
        .padding(.horizontal, Theme.pageInset)
    }
}

extension ScrollGeometry {
    /// How far a row with the page's margins has moved from its first card. Read from the right, its
    /// offset counts from the other margin.
    func scrolled(_ d: LayoutDirection, inset: CGFloat) -> CGFloat { d == .leftToRight ? contentOffset.x + contentInsets.leading : contentOffset.x - inset }
}

/// Cards side by side with part of the next one in view. Tells the page which card is first in
/// view, and asks for more as its end comes near.
struct Strip<Item: Identifiable & Equatable, Card: View>: View where Item.ID == String {
    let row: String
    let items: [Item]
    let nav: CardNav
    let cell: CGFloat
    let height: CGFloat
    var spacing = Theme.rowGap
    var more: (() -> Void)?
    /// A poster's width while its preview is open; nil where none opens.
    var opens: CGFloat?
    /// The first card's own width, where it isn't one of the others.
    var lead: CGFloat?
    /// Counted up, the row moves on by a card, and from its end back to its start.
    var turn = 0
    /// How a card goes when its item does.
    var leaves = AnyTransition.opacity
    let press: (Item, CGRect?) -> Void
    @ViewBuilder let card: (Item, Int, Bool) -> Card
    /// How many cards are there yet. A row built during a scroll is still out of sight: its cards
    /// come one to a frame, as all of them take longer than that.
    @State private var begun = 0
    @State private var dock = DockPointer()
    @Environment(\.cardLook) private var look
    @Environment(\.rowAtOnce) private var atOnce
    @Environment(\.layoutDirection) private var direction
    @State private var position = ScrollPosition()
    @State private var span = ScrolledSpan()
    @State private var hand = RowHand()

    /// An opened card stands clear of the window's edges, as the row's first one does.
    private func makeRoom(for id: CardID) {
        guard direction == .leftToRight, span.width > 0, let opens, let i = items.firstIndex(where: { $0.id == id.item }) else { return nav.reveal(id) }
        let start = CGFloat(i) * (cell + spacing) + (i > 0 ? (lead ?? cell) - cell : 0), end = start + opens + Theme.pageInset * 2
        let x = min(start, max(span.x, end - span.width))
        if abs(x - span.x) > 1 { withAnimation(CardPreviews.opening) { position.scrollTo(x: x - Theme.pageInset) } }
    }

    private func moveOn() {
        guard direction == .leftToRight, span.width > 0 else { return }
        let end = CGFloat(items.count) * (cell + spacing) - spacing + Theme.pageInset * 2 - span.width
        let x = span.x >= end - 4 ? 0 : min(span.x + cell + spacing, end)
        withAnimation(.easeInOut(duration: 0.8)) { position.scrollTo(x: max(0, x) - Theme.pageInset) }
    }

    var body: some View {
        let shown = atOnce || begun > 8 ? items[...] : items.prefix(begun)
        let open = opens == nil ? nil : nav.previews.open, inset = Theme.pageInset
        let _ = hand.uneven = open?.row == row
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: spacing) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                    CardButton(id: CardID(row: row, item: item.id), nav: nav, press: { press(item, $0) }) { lit in card(item, i, lit) }
                        .frame(width: open?.row == row && open?.item == item.id ? opens : i == 0 ? lead ?? cell : cell, height: height, alignment: .top)
                        .effects(CardID(row: row, item: item.id), nav, look, dock: dock)
                        .transition(leaves)
                        .onAppear { if i >= items.count - 5 { more?() } }
                }
            }
            .docks(dock, on: look.effects.dock)
            .padding(.vertical, 18)
            .background(alignment: .topLeading) { GlideHook(glide: hand.glide).frame(width: 0, height: 0) }
        }
        // A margin, not padding: what the keys go to stops short of the window's edge.
        .contentMargins(.horizontal, Theme.pageInset, for: .scrollContent)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGPoint.self) { g in
            CGPoint(x: g.scrolled(direction, inset: inset), y: g.containerSize.width)
        } action: { _, now in span.x = now.x; span.width = now.y }
        .onChange(of: open) { _, o in if let o, o.row == row { makeRoom(for: o) } }
        .onChange(of: turn) { moveOn() }
        .task {
            while !atOnce, begun <= 8, (try? await Task.sleep(for: .milliseconds(16))) != nil { begun += 1 }
        }
        .scrollIndicators(.never)
        .scrollClipDisabled()
        .quiets(nav)
        .onScrollGeometryChange(for: Int.self) { g in
            max(0, Int(((g.scrolled(direction, inset: inset) + cell * 0.3) / (cell + spacing)).rounded(.down)))
        } action: { _, first in nav.first[row] = first }
        .frame(height: height + 36)
        .modifier(RowMoves(hand: hand, stride: cell + spacing, words: CardSizes.words))
        .padding(.vertical, -18)
        .onAppear { hand.begins = { [nav] in nav.set(nil) } }
    }
}

/// Where a row stands; read, never watched.
private final class ScrolledSpan { var x: CGFloat = 0; var width: CGFloat = 0 }

private enum Reach { case near, between, far }

/// Holds a row's place on the page. What is in it is built when it comes within a screen or so,
/// and lets go of its pictures when it is far off again, so a long page costs what is near.
struct RowSlot<Content: View>: View {
    let id: String
    let height: CGFloat
    @ViewBuilder let content: () -> Content
    @Environment(\.artLive) private var live
    @State private var reach = Reach.far
    @State private var built = false
    private let atOnce: Bool

    init(id: String, height: CGFloat, first: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.id = id
        self.height = height
        self.content = content
        atOnce = first
        _reach = State(initialValue: first ? .near : .far)
        _built = State(initialValue: first)
    }

    var body: some View {
        // Over a fixed size rather than inside one: the page never measures what is in a row.
        Color.clear
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                if built { content().environment(\.artLive, live && reach != .far).environment(\.rowAtOnce, atOnce) }
            }
        .id(id)
        .onGeometryChange(for: Reach.self) { g in
            let f = g.frame(in: .scrollView(axis: .vertical)), page = g.bounds(of: .scrollView(axis: .vertical))?.height ?? 900
            if f.maxY > -page * 0.7 && f.minY < page * 1.9 { return .near }
            return f.maxY > -page * 1.4 && f.minY < page * 2.6 ? .between : .far
        } action: { now in
            // Between the two it stays as it was, so it isn't built and dropped at one edge.
            if now == .between { return }
            reach = now
            if now == .near { built = true }
        }
    }
}

extension EnvironmentValues {
    /// The page's first rows, which are in sight from the start, come whole.
    @Entry var rowAtOnce = true
}

// MARK: Cards

/// A Top 10 card: the place in the list, large, with the poster over its edge (top-rank-card.tsx).
struct RankCard: View {
    let title: TitleRef
    let rank: Int
    let width: CGFloat
    let lit: Bool
    var watched = false

    static func cell(_ poster: CGFloat) -> CGFloat { (poster * 1.46).rounded() }

    @Environment(\.cardLook) private var look

    var body: some View {
        let cell = Self.cell(width)
        ZStack(alignment: .topTrailing) {
            Text(verbatim: "\(rank)")
                .font(.system(size: width * 1.32, weight: .black, design: .rounded))
                .tracking(rank > 9 ? -width * 0.16 : 0)
                .foregroundStyle(LinearGradient(colors: [Theme.ink.opacity(0.42), Theme.ink.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                .lineLimit(1)
                .fixedSize()
                .frame(width: cell, height: width * 1.5, alignment: .bottomLeading)
                .offset(x: rank > 9 ? -width * 0.08 : 0, y: width * 0.16)
                .accessibilityHidden(true)
            PosterCard(title: title, width: width, lit: lit, watched: watched)
        }
        .frame(width: cell, height: look.height(poster: width * 1.5), alignment: .topTrailing)
        .clipShape(Rectangle().inset(by: -24))
    }
}

/// A picture as wide as a screen with its name under it: a collection, a saga.
struct WideCard: View {
    let name: String
    var caption: String?
    let art: String?
    let width: CGFloat
    let lit: Bool

    var body: some View {
        let height = (width * 9 / 16).rounded()
        VStack(alignment: .leading, spacing: 8) {
            CardPicture(art, width: width, height: height)
                .frame(width: width, height: height)
                .background(Theme.elevated)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Typeface.cardTitle).foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92)
                if let caption { Text(caption).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1)
            .frame(width: width, height: CardSizes.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
    }
}

/// A person: their portrait, whole, as a circle cuts into the face of whoever stands close; their
/// name and what they are known for.
struct PersonCard: View {
    let name: String
    var caption: String?
    let photo: String?
    let width: CGFloat
    let lit: Bool

    nonisolated static func tall(_ width: CGFloat) -> CGFloat { (width * 1.5).rounded() }

    var body: some View {
        let height = Self.tall(width)
        VStack(alignment: .leading, spacing: 8) {
            PersonPicture(name: name, photo: photo, width: width, height: height)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.ink).opacity(lit ? 1 : 0.92)
                if let caption, !caption.isEmpty { Text(caption).font(Typeface.small).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1)
            .frame(width: width, height: CardSizes.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
    }
}

/// Their photo, or their initials where there is none.
struct PersonPicture: View {
    let name: String
    let photo: String?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            Theme.elevated
            if let photo {
                CardPicture(photo, width: width, height: height * (width >= height ? 1.5 : 1), anchor: .face)
                    .frame(width: width, height: height)
            } else {
                Text(initials).font(.system(size: width * 0.3, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            }
        }
        .frame(width: width, height: height)
    }

    private var initials: String { name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased() }
}

/// A coloured tile with a picture behind its name: a genre, a language, a country.
struct TileCard: View {
    let name: String
    var note: String?
    let art: String?
    let hue: Double
    let width: CGFloat
    let lit: Bool

    var body: some View {
        let height = (width * 0.68).rounded()
        let tone = Color(hue: hue, saturation: 0.55, brightness: 0.34)
        ZStack(alignment: .bottomLeading) {
            tone
            CardPicture(art, width: width, height: height)
                .frame(width: width, height: height)
                .opacity(0.8)
            LinearGradient(stops: [.init(color: tone.opacity(0.95), location: 0), .init(color: tone.opacity(0.45), location: 0.55), .init(color: tone.opacity(0.05), location: 1)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
            VStack(alignment: .leading, spacing: 2) {
                if let note { Text(note).font(Typeface.small).foregroundStyle(.white.opacity(0.7)) }
                Text(name).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(16)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: Theme.cardRadius))
        .lift(lit, width: width)
    }

    static func height(_ width: CGFloat) -> CGFloat { (width * 0.68).rounded() }
}

// MARK: While it loads

/// Rows as they will stand, before what is in them is here. Still: a page that shimmers draws the
/// eye to nothing.
struct RowPlaceholder: View {
    let cell: CGFloat
    let picture: CGFloat
    var count = 9

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            Bar(width: 170, height: 13).frame(height: 22).padding(.leading, Theme.pageInset)
            HStack(alignment: .top, spacing: Theme.rowGap) {
                ForEach(0..<count, id: \.self) { _ in CardPlaceholder(width: cell, picture: picture) }
            }
            .padding(.leading, Theme.pageInset)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .accessibilityHidden(true)
    }
}

struct CardPlaceholder: View {
    let width: CGFloat
    let picture: CGFloat

    @Environment(\.cardLook) private var look

    /// Only posters go without their names.
    private var words: Bool { look.words || picture < width }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.elevated.opacity(0.55)).frame(width: width, height: picture)
            if words { Bar(width: width * 0.7, height: 10).frame(height: CardSizes.words, alignment: .top).padding(.top, 4) }
        }
        .frame(height: words ? picture + 8 + max(look.wordsHeight, CardSizes.words) : picture, alignment: .top)
    }
}

struct Bar: View {
    let width: CGFloat
    let height: CGFloat
    var body: some View { Capsule().fill(Theme.elevated.opacity(0.7)).frame(width: width, height: height) }
}

// MARK: Words

/// A page's name, where every page has it.
struct PageHeading<Trailing: View>: View {
    let title: String
    var note: String?
    /// A page laid over another has the way back above its name.
    var under = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                if let note { Text(note).font(Typeface.lead).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, under ? 76 : 64)
    }
}

extension PageHeading where Trailing == EmptyView {
    init(title: String, note: String? = nil, under: Bool = false) { self.init(title: title, note: note, under: under) { EmptyView() } }
}

/// What a page says when it has nothing to show, and what can be done about it.
struct PageNote: View {
    let symbol: String
    let title: String
    let text: String
    var action: (title: String, run: () -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Theme.inkSubtle).padding(.bottom, 4)
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            if !text.isEmpty { Text(text).font(Typeface.lead).foregroundStyle(Theme.inkMuted).frame(maxWidth: 440) }
            if let action { Button(action.title, action: action.run).buttonStyle(PillButton()).padding(.top, 6) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
        .padding(.horizontal, Theme.pageInset)
        .transition(.opacity)
    }
}

/// The app's quiet button: a fill, no border.
struct PillButton: ButtonStyle {
    var on = false
    var large = false
    /// The keyboard is on it.
    var lit = false
    @Environment(\.keyLit) private var keyed
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let lit = lit || keyed
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: large ? 36 : 30)
            .foregroundStyle(on ? Color.black : Theme.ink)
            .background(on ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(over || lit ? Theme.fillHover : Theme.fill), in: .capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
            .animation(Motion.quick, value: on)
            .animation(Motion.quick, value: over || lit)
            .onHover { over = $0 }
    }
}

/// One of a few, in a row of pills: the picked one's fill slides from pill to pill.
struct PillPicker<Value: Hashable>: View {
    let options: [(value: Value, label: String, count: Int?)]
    @Binding var value: Value
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pickSpot) private var spot

    init(_ options: [(value: Value, label: String)], value: Binding<Value>) {
        self.options = options.map { ($0.value, $0.label, nil) }
        _value = value
    }

    init(counted options: [(value: Value, label: String, count: Int?)], value: Binding<Value>) {
        self.options = options
        _value = value
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { o in
                let on = o.value == value
                Button { withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { value = o.value } } label: {
                    HStack(spacing: 6) {
                        Text(o.label)
                        if let c = o.count { Text(verbatim: "\(c)").monospacedDigit().opacity(0.55) }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .foregroundStyle(on ? Color.black : Theme.inkMuted)
                    .background { if on { Capsule().fill(Theme.ink).matchedGeometryEffect(id: "on", in: space) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.fillWell, in: .capsule)
        .onAppear { spot?.picked = value; spot?.show() }
        .onChange(of: value) { _, v in
            spot?.picked = v
            withAnimation(Motion.pick(Motion.quick, reduce: reduceMotion)) { spot?.show() }
        }
    }
}

/// The pill a bar has picked, and how to bring it into sight.
@MainActor
private final class PickSpot {
    /// Kept as what it is: the scroll view doesn't find an id inside an `AnyHashable`.
    var picked: (any Hashable)?
    var proxy: ScrollViewProxy?
    func show() { if let picked { scroll(picked) } }
    private func scroll(_ id: some Hashable) { proxy?.scrollTo(id, anchor: .center) }
}

extension EnvironmentValues {
    @Entry fileprivate var pickSpot: PickSpot?
}

private struct FollowsPick: ViewModifier {
    @State private var spot = PickSpot()

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            let _ = (spot.proxy = proxy)
            content.environment(\.pickSpot, spot)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in Task { spot.show() } }
        }
    }
}

extension View {
    /// On a sideways scroll view that holds a `PillPicker`: the picked pill is always in sight.
    func followsPick() -> some View { modifier(FollowsPick()) }
}

/// A search box inside a page.
struct PageSearchField: View {
    let prompt: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.inkSubtle))
                .textFieldStyle(.plain).fieldSide()
                .tint(Theme.ink)
                .font(Typeface.body)
                .focused(focus)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSubtle) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Clear search"))
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Theme.fillWell, in: .capsule)
        .animation(Motion.quick, value: text.isEmpty)
    }
}
