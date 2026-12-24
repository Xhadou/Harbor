import HarborKit
import Observation
import SwiftUI

// Search lies over the page it was opened on (search-overlay.tsx): a panel as tall as what is in it, and in
// the panel whatever is looked at closer, one step after another (explore-pane.tsx).

/// Something looked at within the search. Those under it stay as they were left, for going back.
@MainActor
@Observable
final class SearchPane: Identifiable {
    enum Kind { case title(TitleModel), person(PersonModel), series(SeriesShelf), genre(GenreShelf), guide(LiveModel, LiveBrowse) }

    @ObservationIgnored let kind: Kind
    @ObservationIgnored let nav = CardNav()
    @ObservationIgnored let shape = GridShape()
    /// As tall as what is in it.
    var height: CGFloat = 420

    init(_ kind: Kind) { self.kind = kind }

    /// What is opened from it is looked at here as well.
    var explores: Bool {
        switch kind {
        case .title, .person, .series: true
        case .genre, .guide: false
        }
    }

    var art: String? {
        switch kind {
        case .title(let t): t.ref.backdrop
        case .series(let s): s.list?.art ?? s.hit.art
        default: nil
        }
    }
}

private struct SearchDrop: ViewModifier, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View { content.opacity(progress).environment(\.searchDrop, (1 - progress) * -18) }
}

extension EnvironmentValues {
    /// How far above its place the panel still is.
    @Entry fileprivate var searchDrop: CGFloat = 0
}

extension AnyTransition {
    /// The page beneath dims where it is, and the panel comes down onto it.
    @MainActor static var searchPanel: AnyTransition { .modifier(active: SearchDrop(progress: 0), identity: SearchDrop(progress: 1)) }
}

/// The dimmed page, and the panel over it. A click beside the panel closes the search.
struct SearchPanel<Content: View>: View {
    let height: CGFloat
    var art: String?
    let close: () -> Void
    @ViewBuilder let content: (CGFloat) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let roomy = g.size.width > 860, side: CGFloat = roomy ? 32 : 12
            // Clear of the way back and the corner's buttons.
            let top = 60 + Chrome.shared.bar, most = max(200, g.size.height - top - (roomy ? 28 : 12))
            let width = min(1200, g.size.width - side * 2).rounded(), tall = min(most, max(height.rounded(.up), 150))
            ZStack(alignment: .top) {
                Rectangle().fill(Theme.canvas.opacity(0.66)).background(.ultraThinMaterial)
                    .contentShape(Rectangle()).onTapGesture(perform: close)
                    .underSidebar()
                    .accessibilityLabel(tr("Close search")).accessibilityAddTraits(.isButton)
                Placed {
                    content(width)
                        .frame(width: width, height: tall, alignment: .top)
                        .background(alignment: .top) { backdrop(width) }
                        .background(Theme.surface.opacity(0.96))
                        .clipShape(.rect(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.55), radius: 44, y: 22)
                        .contentShape(.rect(cornerRadius: 18)).onTapGesture {}
                        .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: tall)
                }
                .padding(.top, top)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .top)
        }
    }

    private struct Placed<Panel: View>: View {
        @ViewBuilder let panel: Panel
        @Environment(\.searchDrop) private var drop
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View { panel.offset(y: reduceMotion ? 0 : drop) }
    }

    private func backdrop(_ width: CGFloat) -> some View {
        ZStack {
            if let art {
                RemoteImage(art, width: width, height: 320).frame(width: width, height: 320).clipped().opacity(0.4).id(art).transition(.opacity)
                LinearGradient(colors: [Theme.surface.opacity(0.2), Theme.surface.opacity(0.7), Theme.surface], startPoint: .top, endPoint: .bottom).transition(.opacity)
            }
        }
        .frame(width: width, height: 320)
        .animation(Motion.quick, value: art)
        .allowsHitTesting(false)
    }
}

/// What scrolls in the panel, with the keys of its own cards.
struct PanelScroll<Content: View>: View {
    let model: AppModel
    let nav: CardNav
    let active: Bool
    let width: CGFloat
    /// Another value: something else is shown, from its top.
    var shows = AnyHashable(0)
    var toTop = false
    /// Nil: what is in it says so itself.
    var lines: (() -> [CardNav.Line])?
    let height: (CGFloat) -> Void
    let escape: () -> Void
    @ViewBuilder let content: (CardSizes) -> Content
    @FocusState private var focused: Bool
    @State private var place = Place()

    /// Read, never watched.
    private final class Place { var down = false }

    var body: some View {
        let _ = lines.map { nav.lines = $0 }
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if toTop { PlaceTop() }
                    Color.clear.frame(height: 0).id("top")
                    content(CardSizes(width: width, windowWidth: width))
                }
                .frame(width: width, alignment: .topLeading)
                .padding(.bottom, 32)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height($0) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .topButton(toTop)
            .quiets(nav)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { [place] _, now in place.down = now }
            .onChange(of: shows) { if place.down { proxy.scrollTo("top", anchor: .top) } }
        }
        .cardKeys(nav, focused: $focused, when: active, model: model, escape: escape)
    }
}

// MARK: What a pane holds

/// A film series as TheTVDB lists it, its titles coming in their order.
@MainActor
@Observable
final class SeriesShelf {
    let hit: SeriesHit
    private(set) var list: SeriesList?
    private(set) var items: [TitleRef] = []
    private(set) var loading = true
    private(set) var failed = false

    init(_ hit: SeriesHit) { self.hit = hit }

    func load(_ tvdb: Tvdb) async {
        guard items.isEmpty else { return }
        withAnimation(Motion.quick) { loading = true; failed = false }
        guard let found = await tvdb.list(hit.id), !found.entries.isEmpty else {
            if !Task.isCancelled { withAnimation(Motion.quick) { loading = false; failed = true } }
            return
        }
        withAnimation(Motion.quick) { list = found }
        for start in stride(from: 0, to: found.entries.count, by: 8) {
            let part = Array(found.entries[start..<min(start + 8, found.entries.count)])
            let metas = await withTaskGroup(of: (Int, Meta?).self) { group in
                for (i, e) in part.enumerated() { group.addTask { (i, await tvdb.title(e)) } }
                var out: [Int: Meta] = [:]
                for await (i, m) in group { out[i] = m }
                return out
            }
            if Task.isCancelled { return }
            let had = Set(items.map(\.id)), new = part.indices.compactMap { metas[$0] }.filter { !had.contains($0.id) }.map(TitleRef.init)
            withAnimation(Motion.quick) { items += new }
        }
        withAnimation(Motion.quick) { loading = false; failed = items.isEmpty }
    }
}

/// A genre from the start of the search: films and shows together, and what narrows them.
@MainActor
@Observable
final class GenreShelf {
    let genre: String
    var part = GenreMix.Part.all { didSet { if part != oldValue { begin() } } }
    private(set) var items: [TitleRef] = []
    private(set) var loading = false
    private(set) var done = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let browsing: Browsing
    @ObservationIgnored private var mix: GenreMix
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ genre: String, _ browsing: Browsing) {
        self.genre = genre; self.browsing = browsing
        mix = browsing.mix(genre, .all)
        more()
    }

    private func begin() {
        task?.cancel(); task = nil
        mix = browsing.mix(genre, part)
        items = []; done = false; failure = nil
        more()
    }

    func more() {
        guard task == nil, !done else { return }
        loading = true
        task = Task { [weak self, mix] in
            var shown = await mix.more()
            // A page can hold nothing new.
            while let self, !Task.isCancelled, !shown.done, shown.failure == nil, shown.items.count == items.count { shown = await mix.more() }
            guard let self, !Task.isCancelled else { return }
            withAnimation(Motion.quick) {
                items += shown.items.dropFirst(items.count).map(TitleRef.init)
                done = shown.done; failure = shown.failure; loading = false
            }
            task = nil
        }
    }
}

// MARK: Panes

struct SearchPaneView: View {
    let model: AppModel
    let session: BrowseSession
    let search: SearchModel
    let pane: SearchPane
    let active: Bool
    let width: CGFloat

    var body: some View {
        if case .guide(let live, let browse) = pane.kind {
            SearchGuide(model: model, search: search, live: live, browse: browse, nav: pane.nav, active: active, width: width).onAppear { pane.height = 4000 }
        } else {
            PanelScroll(model: model, nav: pane.nav, active: active, width: width, toTop: isGenre, height: { pane.height = $0 }, escape: { search.escape(model) }) { sizes in
                let _ = (pane.shape.columns = sizes.columns)
                PaneHead(model: model, search: search, pane: pane)
                switch pane.kind {
                case .title(let t):
                    AboutTitle(player: nil, app: model, session: session, nav: pane.nav, title: t, sizes: sizes) { search.outside { model.open(t.ref) } }
                case .person(let p): AboutPerson(app: model, session: session, nav: pane.nav, person: p, sizes: sizes)
                case .series(let s): SeriesPaneView(model: model, session: session, pane: pane, shelf: s, sizes: sizes)
                case .genre(let g): GenrePaneView(model: model, session: session, pane: pane, shelf: g, sizes: sizes)
                case .guide: EmptyView()
                }
            }
        }
    }

    private var isGenre: Bool { if case .genre = pane.kind { true } else { false } }
}

private struct PaneHead: View {
    let model: AppModel
    let search: SearchModel
    let pane: SearchPane

    var body: some View {
        HStack(spacing: 12) {
            Button { search.stepBack() } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.backward").font(.system(size: 11, weight: .bold)); Text(search.panes.first?.id == pane.id && search.asking ? tr("Back to results") : tr("common.back")) }
            }
            .buttonStyle(PillButton(large: true))
            Spacer(minLength: 12)
            if case .person(let p) = pane.kind {
                Button { details(p.ref) } label: { HStack(spacing: 6) { Text(tr("View details")); Image(systemName: "chevron.forward").font(.system(size: 11, weight: .bold)) } }
                    .buttonStyle(PillButton(large: true))
            }
        }
        .padding(.horizontal, Theme.pageInset).padding(.top, 22).padding(.bottom, 24)
    }

    private func details(_ p: PersonRef) { search.outside { model.open(.person(p), from: nil) } }
}

private struct SeriesPaneView: View {
    let model: AppModel
    let session: BrowseSession
    let pane: SearchPane
    let shelf: SeriesShelf
    let sizes: CardSizes
    @State private var whole = false

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                FactLabel(text: tr("Collection"), tone: Theme.inkMuted)
                Text(verbatim: shelf.list?.name ?? shelf.hit.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                if let story = shelf.list?.story {
                    Text(verbatim: story).font(Typeface.lead).lineSpacing(3).foregroundStyle(Theme.ink.opacity(0.82)).lineLimit(whole ? nil : 3).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 760, alignment: .leading).transition(.opacity)
                    if story.count > 330 { SheetMore(on: $whole) }
                }
                if let n = shelf.list?.entries.count { Text(titleCount(n)).font(Typeface.body).foregroundStyle(Theme.inkMuted).transition(.opacity) }
            }
            .padding(.horizontal, Theme.pageInset)
            if shelf.failed {
                PageNote(symbol: "square.stack", title: tr("Couldn't load this collection right now."), text: "", action: (tr("Try again"), { Task { await shelf.load(session.tvdb) } })).transition(.opacity)
            } else {
                TitleGridView(model: model, session: session, nav: pane.nav, row: "series", items: shelf.items, sizes: sizes, loading: shelf.loading)
            }
        }
        .onAppear { pane.nav.lines = { [shelf, shape = pane.shape] in [.init(row: "series", items: shelf.items.map(\.id), columns: shape.columns)] } }
        .task { await shelf.load(session.tvdb) }
    }
}

private struct GenrePaneView: View {
    let model: AppModel
    let session: BrowseSession
    let pane: SearchPane
    @Bindable var shelf: GenreShelf
    let sizes: CardSizes

    /// What a service has is TMDB's to say.
    private var parts: [(value: GenreMix.Part, label: String)] {
        [(.all, tr("All")), (.films, tr("Movies")), (.shows, tr("Shows"))]
            + (session.hasKey ? StreamingService.ticked(session.settings?["streaming"]?.object).map { (.service($0.key), $0.name) } : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(GenreNames.shown(shelf.genre)).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink).padding(.horizontal, Theme.pageInset)
            ScrollView(.horizontal) { PillPicker(parts, value: $shelf.part).padding(.horizontal, Theme.pageInset) }.scrollIndicators(.never).followsPick()
            if let why = shelf.failure, shelf.items.isEmpty {
                FailureNote(why: why, model: model, retry: shelf.more).transition(.opacity)
            } else if shelf.items.isEmpty, !shelf.loading {
                PageNote(symbol: "film", title: tr("No titles found for {genre}", ["genre": GenreNames.shown(shelf.genre)]), text: "").transition(.opacity)
            } else {
                TitleGridView(model: model, session: session, nav: pane.nav, row: "grid", items: shelf.items, sizes: sizes, loading: !shelf.done, more: shelf.more)
                    .id(shelf.part).transition(.opacity)
            }
        }
        .onAppear { pane.nav.lines = { [shelf, shape = pane.shape] in [.init(row: "grid", items: shelf.items.map(\.id), columns: shape.columns)] } }
    }
}
