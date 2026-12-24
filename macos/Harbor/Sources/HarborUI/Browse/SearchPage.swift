import AppKit
import HarborKit
import Observation
import SwiftUI

/// What the box finds, or before anything is typed, where to start (search-overlay.tsx).
struct SearchScreen: View {
    let model: AppModel
    let session: BrowseSession
    @Bindable var search: SearchModel
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    /// Larger than any window until it is known: the panel opens at its full size, and is laid out once.
    @State private var height: CGFloat = 4000

    init(model: AppModel, session: BrowseSession, active: Bool) {
        self.model = model; self.session = session; self.active = active
        search = session.search
    }

    private static func events(of model: AppModel) -> (String) async -> [SportsHit] {
        { [weak model] q in
            guard let model, model.places.contains(.sports), let sports = model.extras.sports.model else { return [] }
            return await sports.feed.search(q)
        }
    }

    private var linked: Bool { search.links.link != nil }

    var body: some View {
        let top = search.panes.last, keys = active && !model.searching, linked = linked
        SearchPanel(height: top?.height ?? height, art: top?.art, close: { search.close(model) }) { width in
            ZStack(alignment: .top) {
                PanelScroll(model: model, nav: linked ? search.links.nav : nav, active: keys && top == nil, width: width, shows: [AnyHashable(linked), search.asking, search.query, search.kind], lines: linked ? { [links = search.links] in links.lines } : lines,
                            height: { height = $0 }, escape: { search.escape(model) }) { sizes in
                    let _ = (shape.columns = sizes.columns)
                    ZStack(alignment: .topLeading) { inside(sizes) }
                }
                .behind(top != nil)
                ForEach(search.panes) { p in
                    SearchPaneView(model: model, session: session, search: search, pane: p, active: keys && p.id == top?.id, width: width)
                        .behind(p.id != top?.id)
                        .transition(.opacity)
                }
            }
        }
        .background(FieldKeys(active: active && model.searching) { (top?.nav ?? (linked ? search.links.nav : nav)).move(dx: 0, dy: 1); model.searching = false })
        .task { await session.ai.load() }
        .onAppear {
            search.appeared()
            search.findEvents = Self.events(of: model)
            search.live = model.places.contains(.live) ? model.extras.liveDesk.model : nil
            nav.onDwell = { id in
                if let t = search.groups.first(where: { $0.id == id.row })?.items.first(where: { $0.id == id.item }) { session.rested(on: t) } else if id == Self.topId, let t = search.top { session.rested(on: t) }
            }
        }
    }

    @ViewBuilder private func inside(_ sizes: CardSizes) -> some View {
        if linked { LinkCard(desk: search.links).transition(.opacity) } else if search.asking, session.ai.on {
            VStack(alignment: .leading, spacing: 30) {
                AiButton(ai: session.ai).padding(.horizontal, Theme.pageInset).padding(.top, 22)
                AiResults(model: model, session: session, search: search, nav: nav)
            }
            .transition(.opacity)
        } else if search.asking { VStack(alignment: .leading, spacing: 0) { found(sizes) }.transition(.opacity) } else { VStack(alignment: .leading, spacing: 0) { start(sizes) }.transition(.opacity) }
    }

    private static let topId = CardID(row: "top", item: "top"), partId = CardID(row: "top", item: "part")

    /// The series the best match belongs to.
    private var part: SeriesHit? { search.series.holding(search.top?.name) }

    /// What was found, in the order it is shown.
    private enum Found: Hashable { case top, channels, addons, people, group(String), series, events, franchise }

    private var order: [Found] {
        func groups(_ kinds: [SearchModel.Kind]) -> [Found] { search.groups.filter { kinds.contains($0.kind) }.map { .group($0.id) } }
        var out: [Found] = []
        if search.person != nil || search.top != nil { out.append(.top) }
        if !search.channels.isEmpty, model.extras.liveDesk.model != nil { out.append(.channels) }
        if !search.addons.isEmpty { out.append(.addons) }
        if !others.isEmpty { out.append(.people) }
        out += groups([.movies, .shows])
        if !search.series.isEmpty { out.append(.series) }
        out += groups([.anime])
        if !search.events.isEmpty { out.append(.events) }
        if search.character != nil { out.append(.franchise) }
        return out + search.groups.filter { if case .addon = $0.kind { true } else { false } }.map { .group($0.id) }
    }

    /// The people beside the one who is the best match.
    private var others: [PersonRef] { search.people.filter { $0.id != search.person?.id } }

    private func lines() -> [CardNav.Line] {
        if !search.asking {
            return [.init(row: "recent", items: search.recent, columns: 1), JumpRow.line(model), .init(row: "genres", items: genres.map(\.id), columns: tileColumns), SurpriseMeButton.line]
        }
        if session.ai.on { return [AiResults.line(session.ai)] }
        switch search.kind {
        case .all: return order.map(line)
        case .people: return [.init(row: "people", items: search.people.map(\.id), columns: personColumns)]
        case .sports: return [line(.events)]
        default: return search.groups.filter { $0.kind == search.kind }.map { .init(row: $0.id, items: $0.items.map(\.id), columns: shape.columns) }
        }
    }

    private func line(_ f: Found) -> CardNav.Line {
        switch f {
        case .top: search.person != nil ? .init(row: PersonTop.id.row, items: [PersonTop.id.item]) : .init(row: "top", items: part == nil ? ["top"] : ["top", "part"])
        case .channels: .init(row: FoundChannels.row, items: search.channels.map(\.id), columns: channelColumns)
        case .addons: .init(row: AddonFinds.row, items: search.addons.map(\.id), columns: 1)
        case .people: .init(row: "people", items: others.map(\.id))
        case .group(let id): .init(row: id, items: search.groups.first { $0.id == id }?.items.map(\.id) ?? [])
        case .series: .init(row: SeriesHits.row, items: search.series.map { String($0.id) }, columns: seriesColumns)
        case .events: .init(row: "sports", items: search.events.map(\.id), columns: 1)
        case .franchise: .init(row: FranchiseFind.row, items: search.character?.anime.map(\.id) ?? [])
        }
    }

    // MARK: Before anything is typed

    private var tileColumns: Int { max(3, shape.columns / 2 + 1) }
    private var personColumns: Int { shape.columns }
    private var channelColumns: Int { max(1, shape.columns / 3) }
    private var seriesColumns: Int { max(1, min(3, shape.columns / 2)) }
    /// Without Anime's place, animation isn't offered either.
    private var genres: [TileList.Tile] { TileList.genres.filter { $0.id != "Animation" || model.places.contains(.anime) } }

    @ViewBuilder private func start(_ sizes: CardSizes) -> some View {
        HStack(spacing: 14) {
            Text(tr("Search")).font(Typeface.title).foregroundStyle(Theme.ink)
            Spacer(minLength: 12)
            AiButton(ai: session.ai)
        }
        .frame(minHeight: 34).padding(.horizontal, Theme.pageInset).padding(.top, 22)
        if session.ai.on { AiExamples().padding(.top, 22).transition(.opacity) }
        VStack(alignment: .leading, spacing: 40) {
            if !search.recent.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(tr("Recent searches")).font(Typeface.heading).foregroundStyle(Theme.ink)
                        Spacer()
                        Button(tr("Clear history")) { search.forget(nil) }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                    }
                    ForEach(search.recent, id: \.self) { q in
                        CardButton(id: CardID(row: "recent", item: q), nav: nav, press: { _ in search.text = q }) { lit in
                            HStack(spacing: 12) {
                                Image(systemName: "clock").font(.system(size: 13)).foregroundStyle(Theme.inkSubtle)
                                Text(q).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 40)
                            }
                            .padding(.horizontal, 12).frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised.opacity(lit ? 0.7 : 0)))
                            .animation(Motion.quick, value: lit)
                        }
                        .overlay(alignment: .trailing) {
                            Button { search.forget(q) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.inkSubtle).frame(width: 38, height: 38).contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(tr("Remove {name}", ["name": q]))
                        }
                        .padding(.horizontal, -12)
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(.horizontal, Theme.pageInset)
                .id("recent")
                .transition(.opacity)
            }
            JumpRow(model: model, nav: nav) { [live = model.extras.liveDesk.model] in
                if let live { search.show(.guide(live, LiveBrowse(live, saves: "search", mode: .guide))) }
            }
            let n = tileColumns, w = ((sizes.available - Theme.pageInset - CGFloat(n - 1) * CardSizes.gridGap) / CGFloat(n)).rounded(.down)
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                Text(tr("Try a genre")).font(Typeface.heading).foregroundStyle(Theme.ink)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap), count: n), alignment: .leading, spacing: CardSizes.gridGap) {
                    ForEach(genres) { t in
                        CardButton(id: CardID(row: "genres", item: t.id), nav: nav, press: { _ in search.show(.genre(GenreShelf(t.id, session.browsing))) }) { lit in
                            ArtTile(tile: t, art: session.tiles, width: w, lit: lit)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .id("genres")
            SurpriseMeButton(model: model, session: session, nav: nav)
        }
        .padding(.top, 24)
    }

    // MARK: Results

    @ViewBuilder private func found(_ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 36) {
            head.padding(.top, 22)
            if search.waiting, search.groups.isEmpty, search.channels.isEmpty {
                VStack(alignment: .leading, spacing: 44) { ForEach(0..<2, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) } }.transition(.opacity)
            } else if search.nothing, order.isEmpty {
                PageNote(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": search.query]), text: tr("Check the spelling, or try fewer words.")).transition(.opacity)
            } else {
                switch search.kind {
                case .all: all(sizes)
                case .people: everyone(sizes)
                case .sports: EventHits(model: model, nav: nav, hits: search.events).transition(.opacity)
                default:
                    if let g = search.groups.first(where: { $0.kind == search.kind }) {
                        TitleGridView(model: model, session: session, nav: nav, row: g.id, items: g.items, sizes: sizes).transition(.opacity)
                    }
                }
            }
            if search.tmdbDown {
                HStack(spacing: 12) {
                    Text(tr("TMDB didn't answer, so this may not be everything.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    Button(tr("Try again"), action: search.retry).buttonStyle(PillButton())
                }
                .padding(.leading, Theme.pageInset)
            } else if !session.hasKey, !search.groups.isEmpty {
                Text(tr("With a TMDB key, search also finds people, genres and titles your addons don't list."))
                    .font(Typeface.body).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset)
            }
        }
    }

    private var head: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                AiButton(ai: session.ai)
                if search.groups.isEmpty && search.people.isEmpty && search.events.isEmpty {
                    Bar(width: 210, height: 34).opacity(search.waiting ? 1 : 0)
                } else {
                    PillPicker(counted: kinds, value: $search.kind)
                }
                if let i = search.intent {
                    Button { model.open(.list(.filter(i.filter, kind: i.kind)), from: nil) } label: { Label(intentName(i), systemImage: "line.3.horizontal.decrease") }
                        .buttonStyle(PillButton(large: true))
                        .transition(.opacity)
                }
                if search.pendingAddons > 0 {
                    ProgressView().controlSize(.small).padding(.leading, 6).transition(.opacity)
                    Text(tr("Asking your addons…")).font(Typeface.body).foregroundStyle(Theme.inkSubtle).transition(.opacity)
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .frame(height: 38)
        }
        .scrollIndicators(.never)
    }

    private func intentName(_ i: SearchIntent) -> String {
        switch i.filter {
        case .year(let y): i.kind == "movie" ? tr("Movies from {year}", ["year": String(y)]) : tr("Shows from {year}", ["year": String(y)])
        case .genre(_, let n): i.kind == "movie" ? tr("All {name} movies", ["name": GenreNames.shown(n)]) : tr("All {name} shows", ["name": GenreNames.shown(n)])
        default: i.label
        }
    }

    private var kinds: [(value: SearchModel.Kind, label: String, count: Int?)] {
        var out: [(SearchModel.Kind, String, Int?)] = [(.all, tr("All"), nil)]
        for g in search.groups { out.append((g.kind, g.title, g.items.count)) }
        if !search.people.isEmpty { out.insert((.people, tr("People"), search.people.count), at: min(out.count, 3)) }
        if !search.events.isEmpty { out.append((.sports, tr("Sports"), search.events.count)) }
        return out
    }

    private func all(_ sizes: CardSizes) -> some View {
        ForEach(order, id: \.self) { f in one(f, sizes).transition(.opacity) }
    }

    @ViewBuilder private func one(_ f: Found, _ sizes: CardSizes) -> some View {
        switch f {
        case .top:
            if let p = search.person { PersonTop(person: p, nav: nav) { look(p) } } else if let t = search.top { topMatch(t, sizes) }
        case .channels:
            if let live = model.extras.liveDesk.model { FoundChannels(live: live, nav: nav, hits: search.channels, columns: channelColumns) { search.remember() } }
        case .addons: AddonFinds(addons: search.addons, nav: nav) { model.open(.addon($0)) }
        case .people:
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("People"))
                Strip(row: "people", items: others, nav: nav, cell: sizes.person, height: sizes.people, spacing: 20) { p, _ in look(p) } card: { p, _, lit in
                    PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit)
                }
            }
            .id("people")
        case .group(let id):
            if let g = search.groups.first(where: { $0.id == id }) {
                TitleRow(model: model, session: session, nav: nav, row: g.id, title: g.title, items: g.items, sizes: sizes, first: g.id == search.groups.first?.id,
                         all: g.items.count > 8 ? { withAnimation(Motion.quick) { search.kind = g.kind } } : nil)
            }
        case .series: SeriesHits(hits: search.series, nav: nav, columns: seriesColumns, open: look)
        case .events: EventHits(model: model, nav: nav, hits: search.events)
        case .franchise: if let c = search.character { FranchiseFind(model: model, session: session, character: c, nav: nav, sizes: sizes) }
        }
    }

    private func look(_ p: PersonRef) { search.show(.person(PersonModel(p))) }
    private func look(_ h: SeriesHit) { search.show(.series(SeriesShelf(h))) }

    private func everyone(_ sizes: CardSizes) -> some View {
        let w = sizes.gridPoster
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
            ForEach(search.people) { p in
                CardButton(id: CardID(row: "people", item: p.id), nav: nav, press: { _ in look(p) }) { lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: w, lit: lit) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("people")
    }

    private func topMatch(_ t: TitleRef, _ sizes: CardSizes) -> some View {
        let poster: CGFloat = 132, tall = poster * 1.5
        return VStack(alignment: .leading, spacing: CardSizes.headGap) {
            Text(tr("Top match")).font(Typeface.heading).foregroundStyle(Theme.ink).frame(height: 22)
            CardButton(id: Self.topId, nav: nav, press: { rect in
                search.remember()
                model.open(t, from: rect.map { PageOrigin(rect: CGRect(x: Words.current.language == "ar" ? $0.maxX - poster - 20 : $0.minX + 20, y: $0.minY + 20, width: poster, height: tall), art: t.poster) })
            }) { lit in
                HStack(spacing: 28) {
                    PosterPicture(title: t, width: poster, height: tall).frame(width: poster, height: tall).background(Theme.elevated)
                        .clipShape(.rect(cornerRadius: Theme.cardRadius))
                        .lift(lit, width: poster)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t.name).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text([t.isMovie ? tr("Movie") : tr("TV show"), t.releaseInfo, session.isWatched(t) ? tr("Watched") : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        if let d = t.description { Text(d).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(3).lineSpacing(2).padding(.top, 4) }
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(.bottom, part == nil ? 0 : 38)
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                .padding(20)
                .background {
                    ZStack(alignment: .trailing) {
                        Theme.surface
                        if let art = t.background {
                            RemoteImage(art, width: 900, height: tall + 40).frame(minWidth: 0, maxWidth: .infinity).frame(height: tall + 40).opacity(0.42)
                            LinearGradient(colors: [Theme.surface, Theme.surface.opacity(0.86), Theme.surface.opacity(0.1)], startPoint: .leading, endPoint: .trailing)
                        }
                    }
                }
                .clipShape(.rect(cornerRadius: Theme.panelRadius))
                .contentShape(Rectangle())
            }
            .panelMenu { TitleMenu(model: model, session: session, title: t) }
            .overlay(alignment: .bottomLeading) {
                if let h = part {
                    Button { look(h) } label: {
                        HStack(spacing: 6) { Text(tr("Part of {name}", ["name": h.name])).lineLimit(1); Image(systemName: "chevron.forward").font(.system(size: 10, weight: .bold)) }
                    }
                    .buttonStyle(PillButton())
                    .reached(nav, Self.partId) { look(h) }
                    .padding(.leading, poster + 48).padding(.trailing, 20).padding(.bottom, 24)
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("top")
    }
}

private extension View {
    /// Under something else in the panel, as it was left.
    func behind(_ on: Bool) -> some View { opacity(on ? 0 : 1).allowsHitTesting(!on).accessibilityHidden(on) }
}

/// While the box has the keyboard, the down arrow goes from it into what it found.
private struct FieldKeys: NSViewRepresentable {
    let active: Bool
    let down: () -> Void

    @MainActor final class Holder {
        var monitor: Any?
        var down: () -> Void = {}
        weak var view: NSView?
        func set(_ on: Bool) {
            if on, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                    guard e.keyCode == 125, !PanelDesk.hasKeys, let self, e.window === view?.window, e.window?.firstResponder is NSTextView else { return e }
                    down()
                    return nil
                }
            } else if !on, let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        }
    }

    func makeCoordinator() -> Holder { Holder() }
    func makeNSView(context: Context) -> NSView { let v = NSView(); context.coordinator.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { context.coordinator.down = down; context.coordinator.set(active) }
    static func dismantleNSView(_ v: NSView, coordinator: Holder) { coordinator.set(false) }
}
