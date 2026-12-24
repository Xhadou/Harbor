import AppKit
import HarborKit
import Observation
import SwiftUI

/// What the search box asks and what came of it, kept while the profile is in use.
@MainActor
@Observable
final class SearchModel {
    enum Kind: Hashable { case all, movies, shows, people, anime, sports, addon(String) }

    struct Group: Identifiable, Equatable {
        var kind: Kind
        var id: String
        var title: String
        var items: [TitleRef]
        /// Found by an addon, or by TMDB itself.
        var logo: String?
    }

    var text = "" { didSet { if text != oldValue { typed() } } }
    var kind = Kind.all
    /// Something is typed. Set on its own, so the page changes over with a fade: the field writes `text` without one.
    private(set) var asking = false
    private(set) var query = ""
    private(set) var top: TitleRef?
    private(set) var groups: [Group] = []
    private(set) var people: [PersonRef] = []
    /// Fixtures by that name, for who has Sports.
    private(set) var events: [SportsHit] = []
    private(set) var channels: [ChannelHit] = []
    /// Set by the page, where the profile has Live TV.
    @ObservationIgnored var live: LiveModel?
    @ObservationIgnored private var tuning: Task<Void, Never>?
    private(set) var intent: SearchIntent?
    private(set) var waiting = false
    private(set) var nothing = false
    private(set) var tmdbDown = false
    private(set) var pendingAddons = 0
    private(set) var recent: [String]
    @ObservationIgnored private unowned let session: BrowseSession
    @ObservationIgnored private let search: TitleSearch
    @ObservationIgnored private let kept: RecentSearches
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var began = Date.distantPast
    @ObservationIgnored private var last: TitleSearch.Shown?
    @ObservationIgnored private var letGo: Task<Void, Never>?
    @ObservationIgnored private var sent: Task<Void, Never>?
    @ObservationIgnored private var fixtures: Task<Void, Never>?
    @ObservationIgnored var findEvents: ((String) async -> [SportsHit])?

    init(_ session: BrowseSession) {
        self.session = session
        search = TitleSearch(browsing: session.browsing, addons: session.descriptors, tmdbFirst: session.settings?["searchTmdbTopMatch"]?.text != "false")
        kept = RecentSearches(session.store, profile: session.profile.syncId)
        recent = kept.list
        listening = Task { [weak self, search] in
            for await s in await search.updates() { guard let self else { return }; self.take(s) }
        }
    }

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    private func typed() {
        if isEmpty { withAnimation(Motion.quick) { clear() } } else if !waiting { withAnimation(Motion.quick) { asking = true; waiting = true } }
        began = Date()
        session.ai.typed(text)
        let before = sent, text = text
        // In the order they were typed.
        sent = Task { [search] in await before?.value; await search.type(text) }
        tuning?.cancel()
        tuning = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil, let self else { return }
            let found = isEmpty ? [] : await live?.search(text) ?? []
            if !Task.isCancelled, found != channels { withAnimation(Motion.quick) { channels = found } }
        }
        fixtures?.cancel()
        guard !isEmpty, let findEvents else { return }
        fixtures = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(450))) != nil else { return }
            let found = await findEvents(text)
            guard !Task.isCancelled, let self, self.text == text else { return }
            withAnimation(Motion.quick) { self.events = found; if self.kind == .sports, found.isEmpty { self.kind = .all } }
        }
    }

    private func clear() {
        asking = false; top = nil; groups = []; people = []; intent = nil; waiting = false; nothing = false; tmdbDown = false; channels = []; events = []; query = ""; kind = .all; pendingAddons = 0
    }

    /// Answers come from several places in any order. They are shown together once all are in, or
    /// after a moment, so the page doesn't shift under the pointer with each.
    private func take(_ s: TitleSearch.Shown) {
        guard s.query == text, !isEmpty else { return }
        last = s
        letGo?.cancel()
        if s.status == .done { show(s) } else if s.status == .loading, !s.results.isEmpty {
            let left = 0.9 - Date().timeIntervalSince(began)
            if left <= 0 { show(s) } else {
                letGo = Task { [weak self] in
                    guard (try? await Task.sleep(for: .seconds(left))) != nil, let self, let l = last, l.query == text else { return }
                    show(l)
                }
            }
        }
    }

    private func show(_ s: TitleSearch.Shown) {
        let r = s.results
        var next: [Group] = []
        if !r.movies.isEmpty { next.append(Group(kind: .movies, id: "movies", title: tr("Movies"), items: r.movies.map(TitleRef.init))) }
        if !r.shows.isEmpty { next.append(Group(kind: .shows, id: "shows", title: tr("Shows"), items: r.shows.map(TitleRef.init))) }
        if !r.anime.isEmpty { next.append(Group(kind: .anime, id: "anime", title: tr("Anime"), items: r.anime.map { TitleRef($0.meta) })) }
        for a in r.addons where !a.titles.isEmpty { next.append(Group(kind: .addon(a.id), id: "addon-\(a.id)", title: a.name, items: a.titles.map(TitleRef.init), logo: a.logo)) }
        for i in next.indices { var seen = Set<String>(); next[i].items.removeAll { !seen.insert($0.id).inserted } }
        withAnimation(Motion.quick) {
            query = s.query
            top = r.top.map(TitleRef.init)
            groups = next
            people = r.people.map { PersonRef(number: $0.id, name: $0.name, photo: $0.photo, note: Departments.shown($0.knownFor)) }
            intent = r.intent
            tmdbDown = r.tmdbUnavailable
            pendingAddons = r.addons.count { $0.state == .pending }
            nothing = s.noResults
            waiting = s.status != .done && r.isEmpty
            if kind != .all, count(kind) == 0 { kind = .all }
        }
    }

    func count(_ k: Kind) -> Int {
        switch k {
        case .all: groups.reduce(people.count + events.count) { $0 + $1.items.count }
        case .people: people.count
        case .sports: events.count
        default: groups.first { $0.kind == k }?.items.count ?? 0
        }
    }

    func remember() {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        kept.add(q)
        recent = kept.list
    }

    func forget(_ q: String?) {
        if let q { kept.remove(q) } else { kept.clear() }
        withAnimation(Motion.quick) { recent = kept.list }
    }

    func retry() { began = Date(); withAnimation(Motion.quick) { waiting = true }; Task { [search] in await search.retry() } }
}

/// What the box finds, or before anything is typed, where to start (search overlay).
struct SearchScreen: View {
    let model: AppModel
    let session: BrowseSession
    @Bindable var search: SearchModel
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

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

    var body: some View {
        let asking = search.asking
        UnderPage(model: model, nav: nav, active: active && !model.searching, focused: $focused, lines: lines) { sizes in
            let _ = (shape.columns = sizes.columns)
            ZStack(alignment: .topLeading) {
                if asking, session.ai.on {
                    VStack(alignment: .leading, spacing: 30) {
                        AiButton(ai: session.ai).padding(.horizontal, Theme.pageInset).padding(.top, 72)
                        AiResults(model: model, session: session, search: search, nav: nav)
                    }
                    .transition(.opacity)
                } else if asking { VStack(alignment: .leading, spacing: 0) { found(sizes) }.transition(.opacity) } else { VStack(alignment: .leading, spacing: 0) { start(sizes) }.transition(.opacity) }
            }
        }
        .background(FieldKeys(active: active && model.searching) { nav.move(dx: 0, dy: 1); model.searching = false })
        .task { await session.ai.load() }
        .onAppear {
            search.findEvents = Self.events(of: model)
            search.live = model.places.contains(.live) ? model.extras.liveDesk.model : nil
            nav.onDwell = { id in
                if let t = search.groups.first(where: { $0.id == id.row })?.items.first(where: { $0.id == id.item }) { session.rested(on: t) } else if id.row == "top", let t = search.top { session.rested(on: t) }
            }
        }
    }

    private func lines() -> [CardNav.Line] {
        if !search.asking { return [.init(row: "recent", items: search.recent, columns: 1), .init(row: "genres", items: TileList.genres.map(\.id), columns: tileColumns)] }
        if session.ai.on { return [AiResults.line(session.ai)] }
        var out: [CardNav.Line] = []
        if search.kind == .all {
            if search.top != nil { out.append(.init(row: "top", items: ["top"])) }
            out.append(.init(row: "people", items: search.people.map(\.id)))
            out += search.groups.map { .init(row: $0.id, items: $0.items.map(\.id)) }
            if model.extras.liveDesk.model != nil { out.append(.init(row: FoundChannels.row, items: search.channels.map(\.id), columns: channelColumns)) }
            out.append(.init(row: "sports", items: search.events.map(\.id), columns: 1))
        } else if search.kind == .people {
            out.append(.init(row: "people", items: search.people.map(\.id), columns: personColumns))
        } else if search.kind == .sports {
            out.append(.init(row: "sports", items: search.events.map(\.id), columns: 1))
        } else if let g = search.groups.first(where: { $0.kind == search.kind }) {
            out.append(.init(row: g.id, items: g.items.map(\.id), columns: shape.columns))
        }
        return out
    }

    // MARK: Before anything is typed

    private var tileColumns: Int { max(3, shape.columns / 2 + 1) }
    private var personColumns: Int { shape.columns }
    private var channelColumns: Int { max(1, shape.columns / 3) }

    @ViewBuilder private func start(_ sizes: CardSizes) -> some View {
        PageHeading(title: tr("Search"), under: true) { AiButton(ai: session.ai) }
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
            if session.hasKey {
                let n = tileColumns, w = ((sizes.available - Theme.pageInset - CGFloat(n - 1) * CardSizes.gridGap) / CGFloat(n)).rounded(.down)
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    Text(tr("Try a genre")).font(Typeface.heading).foregroundStyle(Theme.ink)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap), count: n), alignment: .leading, spacing: CardSizes.gridGap) {
                        ForEach(TileList.genres) { t in
                            CardButton(id: CardID(row: "genres", item: t.id), nav: nav, press: { rect in
                                model.open(.list(.filter(t.filter, kind: t.kind)), from: rect.map { PageOrigin(rect: $0, art: session.tiles.known(t.id), aspect: 0.68) })
                            }) { lit in ArtTile(tile: t, art: session.tiles, width: w, lit: lit) }
                        }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                .id("genres")
            }
        }
        .padding(.top, 30)
    }

    // MARK: Results

    @ViewBuilder private func found(_ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 36) {
            head.padding(.top, 72)
            if search.waiting, search.groups.isEmpty, search.channels.isEmpty {
                VStack(alignment: .leading, spacing: 44) { ForEach(0..<2, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) } }.transition(.opacity)
            } else if search.nothing, search.channels.isEmpty, search.events.isEmpty {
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

    @ViewBuilder private func all(_ sizes: CardSizes) -> some View {
        if let t = search.top { topMatch(t, sizes) }
        if !search.people.isEmpty {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("People"))
                Strip(row: "people", items: search.people, nav: nav, cell: sizes.person, height: sizes.person + 10 + CardSizes.words, spacing: 20) { p, rect in open(p, rect) } card: { p, _, lit in
                    PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit)
                }
            }
            .id("people")
            .transition(.opacity)
        }
        ForEach(search.groups) { g in
            TitleRow(model: model, session: session, nav: nav, row: g.id, title: g.title, items: g.items, sizes: sizes, first: true,
                     all: g.items.count > 8 ? { withAnimation(Motion.quick) { search.kind = g.kind } } : nil)
                .transition(.opacity)
        }
        if !search.channels.isEmpty, let live = model.extras.liveDesk.model {
            FoundChannels(live: live, nav: nav, hits: search.channels, columns: channelColumns) { search.remember() }.transition(.opacity)
        }
        if !search.events.isEmpty { EventHits(model: model, nav: nav, hits: search.events).transition(.opacity) }
    }

    private func everyone(_ sizes: CardSizes) -> some View {
        let w = sizes.gridPoster
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
            ForEach(search.people) { p in
                CardButton(id: CardID(row: "people", item: p.id), nav: nav, press: { open(p, $0) }) { lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: w, lit: lit) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("people")
    }

    private func open(_ p: PersonRef, _ rect: CGRect?) {
        search.remember()
        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo, aspect: 1, round: true) })
    }

    private func topMatch(_ t: TitleRef, _ sizes: CardSizes) -> some View {
        let poster: CGFloat = 132, tall = poster * 1.5
        return VStack(alignment: .leading, spacing: CardSizes.headGap) {
            Text(tr("Top match")).font(Typeface.heading).foregroundStyle(Theme.ink).frame(height: 22)
            CardButton(id: CardID(row: "top", item: "top"), nav: nav, press: { rect in
                search.remember()
                model.open(t, from: rect.map { PageOrigin(rect: CGRect(x: Words.current.language == "ar" ? $0.maxX - poster - 20 : $0.minX + 20, y: $0.minY + 20, width: poster, height: tall), art: t.poster) })
            }) { lit in
                HStack(spacing: 28) {
                    PosterPicture(title: t, width: poster, height: tall).frame(width: poster, height: tall).background(Theme.elevated)
                        .clipShape(.rect(cornerRadius: Theme.cardRadius))
                        .lift(lit, width: poster)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t.name).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text([t.isMovie ? tr("Movie") : tr("Show"), t.releaseInfo, session.isWatched(t) ? tr("Watched") : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        if let d = t.description { Text(d).font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(3).lineSpacing(2).padding(.top, 4) }
                    }
                    .frame(maxWidth: 620, alignment: .leading)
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
        }
        .padding(.horizontal, Theme.pageInset)
        .id("top")
        .transition(.opacity)
    }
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
