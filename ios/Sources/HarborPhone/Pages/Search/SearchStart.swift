import HarborKit
import SwiftUI

/// Before anything is typed: what was looked for last, and the kinds of title there are.
struct SearchStart: View {
    let session: BrowseSession
    let search: SearchModel
    let pictures: KindPictures?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.pageWidth) private var page

    private var kinds: [SearchKind] {
        SearchKinds.offered(Set(app.places), held: app.heldTitles, kid: session.isKid, key: session.hasKey, shelves: session.isKid ? session.feed(.kids).rows : [])
    }

    /// The first line, whichever it is.
    static func top(_ s: SearchModel) -> String { s.recent.isEmpty ? "kinds" : "recent" }

    var body: some View {
        let kinds = kinds
        if !search.recent.isEmpty { RecentRow(search: search).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden).transition(.opacity).id("recent") }
        if kinds.isEmpty { hint.frame(maxWidth: .infinity).frame(minHeight: 380).plainLine() } else {
            let across = size.isAccessibilitySize ? 2 : CardSize.across(page), wide = (page - Theme.inset * 2 - Theme.gap * CGFloat(across - 1)) / CGFloat(across)
            let letters = KindTile.letters(kinds.map(\.name), wide: wide, size)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: across), spacing: Theme.gap) {
                ForEach(kinds) { KindTile(kind: $0, file: pictures?.file($0), letters: letters, open: open) }
            }
            .plainLine(10, 32).id("kinds")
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

/// What this profile looked for last, on one line that goes sideways, and at its end the way to forget it.
private struct RecentRow: View {
    let search: SearchModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Image(systemName: "clock").font(.subheadline).foregroundStyle(Theme.inkSubtle).padding(.trailing, 2).accessibilityLabel(tr("Recent searches"))
                ForEach(search.recent, id: \.self) { q in
                    Button { search.text = q } label: {
                        Text(verbatim: q).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: 220).fixedSize()
                            .padding(.horizontal, 14).frame(minHeight: 34).background(Theme.surface, in: .capsule).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.sinks)
                    .contextMenu { Button(tr("Remove"), systemImage: "trash", role: .destructive) { search.forget(q) } }
                }
                Button(tr("Clear")) { search.forget(nil) }.font(.subheadline).foregroundStyle(Theme.inkMuted).padding(.horizontal, 8).frame(minHeight: 44).contentShape(.rect).buttonStyle(.plain)
            }
        }
        .contentMargins(.horizontal, Theme.inset, for: .scrollContent).scrollIndicators(.hidden)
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
