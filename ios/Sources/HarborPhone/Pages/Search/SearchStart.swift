import HarborKit
import SwiftUI

/// Before anything is typed: what was looked for last, what is watched this week, and the kinds of title there are.
struct SearchStart: View {
    let session: BrowseSession
    let search: SearchModel
    let trending: [TitleRef]
    let pictures: KindPictures?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.pageWidth) private var page

    private var kinds: [SearchKind] {
        SearchKinds.offered(Set(app.places), held: app.heldTitles, kid: session.isKid, key: session.hasKey, shelves: session.isKid ? session.feed(.kids).rows : [])
    }

    /// The first line, whichever it is.
    static let top = "first"

    var body: some View {
        let kinds = kinds
        Color.clear.frame(height: 1).plainLine(0, 0).id(Self.top).accessibilityHidden(true)
        if !search.recent.isEmpty {
            ListHead(title: tr("Recent searches")) { Button(tr("Clear")) { search.forget(nil) }.frame(minHeight: 44).buttonStyle(.plain) }.plainLine(0, 8)
            RecentChips(search: search).plainLine(0, 10)
        }
        if !trending.isEmpty {
            ListHead(tr("Trending This Week")).plainLine(8, 10)
            TrendingRow(titles: trending).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        if !kinds.isEmpty { ListHead(tr("Browse")).plainLine(10, 0) }
        if kinds.isEmpty { hint.frame(maxWidth: .infinity).frame(minHeight: 380).plainLine() } else {
            let across = size.isAccessibilitySize ? 2 : CardSize.across(page), wide = (page - Theme.inset * 2 - Theme.gap * CGFloat(across - 1)) / CGFloat(across)
            let letters = KindTile.letters(kinds.map(\.name), wide: wide, size)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: across), spacing: Theme.gap) {
                ForEach(kinds) { KindTile(kind: $0, file: pictures?.file($0), letters: letters, open: open) }
            }
            .plainLine(10, 32)
            .task(id: Asked(kinds: kinds.map(\.id), rules: pictures?.rules, on: Reach.shared.on)) { await pictures?.fill(kinds) }
        }
    }

    private struct Asked: Equatable { let kinds: [String], rules: String?, on: Bool }

    private func open(_ k: SearchKind) {
        let from = KindTile.source(k)
        switch k.goes {
        case .place(let p): Way.shared.open(p, from: from)
        case .kind(let l): Way.shared.open(l, from: from)
        case .list(let l):
            // A row is its place's, which may not have been asked for yet.
            if case .row(let place, _, _) = l { session.feed(place).start() }
            Way.shared.open(.list(l), from: from)
        }
    }

    @ViewBuilder private var hint: some View {
        if session.isKid { Nothing(symbol: "magnifyingglass", title: tr("What would you like to watch?")) }
        else if session.hasKey { Nothing(symbol: "magnifyingglass", title: tr("Search movies, shows, people...")) }
        else { Nothing(symbol: "magnifyingglass", title: tr("Search any show or movie"), text: tr("With a TMDB key, search also finds people, genres and titles your addons don't list."), action: app.canOpenSettings ? tr("Open Settings") : nil) { app.openSettings(page: "advanced", tab: "metadata") } }
    }
}

/// What this profile looked for last. Hold one to take it away.
private struct RecentChips: View {
    let search: SearchModel

    var body: some View {
        Wrap {
            ForEach(search.recent, id: \.self) { q in
                Button { search.text = q } label: { ChipLabel(words: q, symbol: "clock") }
                    .buttonStyle(.sinks)
                    .contextMenu { Button(tr("Remove"), systemImage: "trash", role: .destructive) { search.forget(q) } }
            }
        }
    }
}

/// Ten posters that go sideways, each with its rank standing beside it.
private struct TrendingRow: View {
    let titles: [TitleRef]
    @ScaledMetric(relativeTo: .largeTitle) private var digits: CGFloat = 76
    private static let wide: CGFloat = 108

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .bottom, spacing: 12) {
                ForEach(Array(titles.enumerated()), id: \.element.id) { at, t in
                    let from = "trend|\(t.id)"
                    Button { Way.shared.open(t, from: from) } label: {
                        HStack(alignment: .bottom, spacing: -12) {
                            Rank(number: at + 1, size: min(digits, 100)).zIndex(1)
                            Art(url: t.poster, or: t.background, side: Self.wide * 1.5)
                                .frame(width: Self.wide, height: Self.wide * 1.5).clipShape(.rect(cornerRadius: Theme.poster)).growsPageHere(from)
                        }
                    }
                    .buttonStyle(.sinks).contextMenu { TitleMenu(title: t) }
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(at + 1). \(t.name)").accessibilityAddTraits(.isButton)
                }
            }
        }
        .contentMargins(.horizontal, Theme.inset, for: .scrollContent).scrollIndicators(.hidden)
        .frame(height: Self.wide * 1.5)
    }
}

/// A large number drawn in outline: white copies a little to each side, and the page's dark over them.
private struct Rank: View {
    let number: Int
    let size: CGFloat

    var body: some View {
        let words = Text(verbatim: "\(number)").font(.system(size: size, weight: .black, design: .rounded))
        ZStack {
            ForEach(0..<8, id: \.self) { i in words.foregroundStyle(.white.opacity(0.7)).offset(x: 1.5 * cos(Double(i) * .pi / 4), y: 1.5 * sin(Double(i) * .pi / 4)) }
            words.foregroundStyle(Theme.canvas)
        }
        // The digits stand on the poster's foot, without the room a line leaves under them.
        .padding(.bottom, -size * 0.18).compositingGroup().accessibilityHidden(true)
    }
}

/// A kind of title: one of its own in the tile's two colours, and its name. Until the picture is there the colours stand alone.
struct KindTile: View {
    let kind: SearchKind
    let file: String?
    /// How large its name is written: as every other tile's.
    let letters: CGFloat
    let open: (SearchKind) -> Void
    @Environment(\.zoom) private var zoom
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var got: (file: String, image: CGImage)?

    static func source(_ k: SearchKind) -> String { "kind|\(k.id)" }

    private static let side: CGFloat = 8
    /// The size at which the longest word of all the names still fits a tile. No less than four fifths of the usual one:
    /// a word that wants less is written smaller by itself.
    static func letters(_ names: [String], wide: CGFloat, _ size: DynamicTypeSize) -> CGFloat {
        let of = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(size, .accessibility2)))
        let usual = UIFont.preferredFont(forTextStyle: .callout, compatibleWith: of).pointSize, words = names.flatMap { $0.split(separator: " ") }.map { String($0) as NSString }
        func longest(_ size: CGFloat) -> CGFloat { words.map { $0.size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width }.max() ?? 0 }
        // Twice: smaller letters stand a little further apart.
        let size = (0..<2).reduce(usual) { now, _ in now * min(1, (wide - side * 2 - 1) / max(1, longest(now))) }
        return max(usual * 0.8, size)
    }

    var body: some View {
        let deep = Color(hex: kind.tones.deep), shape = RoundedRectangle(cornerRadius: Theme.poster)
        Button { open(kind) } label: {
            LinearGradient(colors: [deep.mix(with: Color(hex: kind.tones.light), by: 0.45), deep, deep.mix(with: .black, by: 0.7)], startPoint: .top, endPoint: .bottom)
                .overlay { if let here = got.flatMap({ $0.file == file ? $0.image : nil }) ?? cached { Image(decorative: here, scale: 1).resizable().scaledToFill().transition(.opacity) } }
                .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: .black.opacity(0.34), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    Text(verbatim: kind.name).font(.system(size: letters, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(kind.name.contains(" ") ? 2 : 1).allowsTightening(true).minimumScaleFactor(0.6)
                        .padding(.horizontal, Self.side).padding(.bottom, 10)
                }
                .aspectRatio(2 / 3, contentMode: .fit).clipShape(shape).overlay { shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }.contentShape(shape)
                .growsPage(Self.source(kind), zoom)
        }
        .buttonStyle(.sinks).accessibilityLabel(kind.name)
        .task(id: file) {
            guard let file else { return }
            if let had = cached { got = (file, had); return }
            let image = await ImageCache.shared.image(file, pixels: pixels)
            guard !Task.isCancelled, let image else { return }
            withAnimation(Motion.pick(.easeOut(duration: 0.3), reduce: reduceMotion)) { got = (file, image) }
        }
    }

    private var pixels: Int { Art.pixels(190, scale) }
    private var cached: CGImage? { file.flatMap { ImageCache.shared.cached($0, pixels: pixels) } }
}
