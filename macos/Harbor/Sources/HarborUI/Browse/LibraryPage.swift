import HarborKit
import SwiftUI

/// My Library: what the profile saved, what it watched, and its lists elsewhere (library.tsx).
struct LibraryPage: View {
    let model: AppModel
    @Bindable var session: BrowseSession
    @State private var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @State private var shape = GridShape()
    @State private var clearing: TitleRef?
    @State private var home = HomeShelves()
    /// The titles of the banner, as their pages have them.
    @State private var banner: [TitleRef] = []
    @State private var refreshing = false
    /// The years found for the sort by year.
    @State private var years: [String: Int] = [:]
    @State private var order = LibraryOrder()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.windowWidth) private var windowWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lists: ListsModel { session.lists }
    private var tab: LibraryTab { session.libraryTab }

    /// The tabs there are for this profile, and those it shows. The open one always does.
    private var offered: [LibraryTab] {
        LibraryTab.order.filter { t in t.tracker.map(lists.connected.contains) ?? t.offered(session) }
    }
    private var hidden: Set<String> { Set((model.settings?["libraryHiddenTabs"]?.array ?? []).compactMap(\.text)) }

    /// Everything of the tab, before its controls.
    private var all: [LibraryEntry] {
        switch tab {
        case .saved: order.beside(session.library.saved, lists.onTrakt.compactMap(\.saved), list: tab.key)
        case .history: order.beside(session.library.history, lists.history, list: tab.key)
        case .trakt: lists.watchlist + lists.history
        case .simkl: lists.simklEntries.filter { $0.statuses.contains(lists.simklStatus) }.map(\.saved)
        case .publicMeta: lists.sites.items.map(\.saved)
        case .letterboxd: lists.sites.films
        case .mal, .aniList, .torbox, .local, .servers, .groups: []
        }
    }

    private var phase: ListsModel.Phase {
        if tab != .saved, tab != .history, tab != .local, tab != .servers, tab != .groups { return lists.phase(tab) }
        switch session.libraryState { case .loading: return .loading; case .ready: return .ready; case .failed: return .failed }
    }

    /// An anime list with the page's search and kind applied, without its empty sections.
    private var anime: [TrackedList] {
        guard let t = tab.tracker, t.anime else { return [] }
        let q = session.libraryView.text.trimmingCharacters(in: .whitespaces), kind = session.libraryView.kind
        return (lists.anime[t] ?? []).compactMap { l in
            var l = l
            l.items = l.items.filter { (kind == .all || $0.isMovie == (kind == .movie)) && (q.isEmpty || $0.meta.name.localizedCaseInsensitiveContains(q)) }
            return l.items.isEmpty ? nil : l
        }
    }

    private var entries: [LibraryEntry] { dated(all) }

    /// With their years where they are sorted by them.
    private func dated(_ all: [LibraryEntry]) -> [LibraryEntry] {
        var list = all
        if session.libraryView.sort == .year { for i in list.indices { list[i].year = list[i].ids.lazy.compactMap { years[$0] ?? session.ids.year($0) }.first } }
        return list
    }

    private var groups: [LibraryGroup] { tab == .trakt ? sections.flatMap(\.groups) : grouped(session.libraryView, entries, list: tab.key) }

    private func grouped(_ view: LibraryView, _ entries: [LibraryEntry], list: String) -> [LibraryGroup] {
        view.groups(ordered: order.ordered(entries, by: view.sort, list: list), clock: session.browsing.clock)
    }

    /// Trakt's watchlist and history, one under the other.
    private struct Part { let name: String, none: String, total: Int, groups: [LibraryGroup] }
    private var sections: [Part] {
        var view = session.libraryView
        view.byDate = true
        return [("w", tr("Trakt watchlist"), tr("Nothing saved on Trakt yet."), lists.watchlist), ("h", tr("Trakt history"), tr("No history yet."), lists.history)].map { key, name, none, list in
            Part(name: name, none: none, total: list.count, groups: grouped(view, dated(list), list: key).map { LibraryGroup(title: $0.title, items: $0.items, part: key) })
        }
    }

    private var byEpisode: Bool { tab == .history && session.libraryView.episodes }

    @Environment(\.cardLook) private var look

    var body: some View {
        let groups = groups
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if viewport.width > 0 {
                        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth)
                        let _ = (shape.columns = byEpisode ? sizes.wideColumns : sizes.columns)
                        if hasBanner {
                            HeroView(model: model, items: banner, height: Self.bannerHeight(viewport.height), nav: nav, sinks: true).id("banner")
                                .padding(.bottom, -28)
                                .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : -24)))
                        }
                        PageHeading(title: tr("My Library")) {
                            if !session.isKid {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 8) { tools }
                                    HStack(spacing: 8) { tools }.labelStyle(.iconOnly)
                                }
                            }
                        }
                        ScrollView(.horizontal) {
                            PillPicker(offered.filter { $0 == tab || !hidden.contains($0.key) }.map { ($0, $0.title) }, value: $session.libraryTab).padding(.horizontal, Theme.pageInset)
                        }
                        .scrollIndicators(.never).followsPick()
                        .padding(.top, 20)
                        switch tab {
                        case .servers: ServersTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        case .local: LocalTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        case .groups: GroupsTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        default:
                            if phase == .ready { controls.padding(.top, 18).transition(.opacity) }
                            if tab == .saved || tab == .history { standing.padding(.top, 14) }
                            content(groups, sizes).padding(.top, tab == .saved || tab == .history ? 18 : 26).id(tab)
                        }
                    }
                }
                .padding(.bottom, 72)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .quiets(nav)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty && !searching && !home.typing, model: model, escape: tab == .torbox && lists.folder != nil ? { withAnimation(Motion.pick(Motion.close, reduce: reduceMotion)) { lists.folder = nil } } : nil)
        .onAppear {
            nav.lines = { [.init(row: HeroView.row, items: hasBanner ? HeroView.buttons : [])] + lines() }
            nav.onDwell = { id in if let e = entries.first(where: { $0.id == id.item }) { session.rested(on: TitleRef(e.item)) } }
        }
        .task { await session.loadLibrary() }
        .task(id: Shown(on: wantsBanner, tab: tab, phase: phase, view: session.libraryView, count: all.count)) { await choose() }
        .task {
            await lists.connect()
            // A service disconnected since: back to the library.
            if !offered.contains(tab) { session.libraryTab = .saved }
        }
        .task(id: tab) {
            nav.set(nil)
            await lists.load(tab)
            if tab == .saved { await session.readElsewhere() }
        }
        .task(id: "\(session.libraryView.sort)\(tab)\(phase)") { if session.libraryView.sort == .year { await learnYears() } }
        .asks($clearing, on: model.desk, title: { _ in tr("Clear Stremio watch history for this title?") }, text: { _ in tr("Its places and watched marks are taken out of your Stremio account. The title stays in your library if you saved it.") }, action: { _ in tr("Clear title history") }, go: { clear($0) })
    }

    private func lines() -> [CardNav.Line] {
        if let own = home.lines[tab]?() { return own }
        if tab == .torbox { return [.init(row: CloudFiles.row, items: CloudFiles.shown(lists, session.libraryView.text), columns: 1)] }
        if let t = tab.tracker, t.anime { return anime.map { .init(row: AnimeLists.row(t, $0), items: $0.items.map(\.id), columns: shape.columns) } }
        return groups.map { .init(row: "\(tab)-\($0.id)", items: $0.items.map(\.id), columns: shape.columns) }
    }

    // MARK: Controls

    /// Which of a service's lists is shown.
    @ViewBuilder private var parts: some View {
        if tab == .simkl {
            PillPicker([(ListsModel.SimklKind.movies, tr("Movies")), (.shows, tr("TV Shows")), (.anime, tr("Anime"))], value: Bindable(lists).simklKind)
                .onChange(of: lists.simklKind) { if !lists.simklStatuses.contains(lists.simklStatus) { lists.simklStatus = lists.simklStatuses[0] } }
            PillPicker(counted: lists.simklStatuses.map { s in (s, AnimeLists.word(s.label), lists.simklEntries.count { $0.statuses.contains(s) }) }, value: Bindable(lists).simklStatus)
        } else if tab == .publicMeta {
            PublicMetaControls(model: model, sites: lists.sites) { Task { await lists.load(tab) } }
        }
    }

    @ViewBuilder private var controls: some View {
        FlowLine(spacing: 12) {
            parts
            if let t = tab.tracker, t.anime {
                let all = Set((lists.anime[t] ?? []).flatMap(\.items).map { [$0.id, $0.isMovie ? "m" : "s"] }), films = all.count { $0[1] == "m" }
                if !all.isEmpty {
                    PillPicker(counted: [(LibraryKind.all, tr("All"), all.count), (.movie, tr("Movies"), films), (.series, tr("Shows"), all.count - films)], value: animated(\.kind))
                    search(tr("Search title…"))
                }
            } else if tab == .torbox {
                if !lists.cloud.isEmpty { search(tr("Search files")) }
            } else if !all.isEmpty {
                let counts = LibraryView.counts(all)
                if tab != .simkl {
                    PillPicker(counted: [(LibraryKind.all, tr("All"), counts[.all]), (.movie, tr("Movies"), counts[.movie]), (.series, tr("Shows"), counts[.series])], value: animated(\.kind))
                }
                search(tr("Search title…"))
                if tab == .history {
                    PillPicker([(false, tr("Posters")), (true, tr("Episodes"))], value: Binding(get: { session.libraryView.episodes }, set: { v in withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { session.libraryView.episodes = v } }))
                }
                SortMenu(options: LibrarySort.allCases.map { ($0, SortNames.shown($0.label)) }, value: animated(\.sort))
                // Letterboxd gives no dates to group by.
                if session.libraryView.sort == .recent, tab != .letterboxd, tab != .trakt {
                    Button(tr("Group by date")) { withAnimation(Motion.quick) { session.libraryView.byDate.toggle() } }.buttonStyle(PillButton(on: session.libraryView.byDate, large: true)).transition(.opacity)
                }
                if tab == .saved {
                    Button(tr("Hide watched")) { withAnimation(Motion.quick) { session.libraryView.hideWatched.toggle() } }.buttonStyle(PillButton(on: session.libraryView.hideWatched, large: true)).transition(.opacity)
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .onChange(of: session.libraryView.sort) { _, s in model.change("librarySort", .string(s.rawValue)) }
        // What was typed and picked was for the tab that was open.
        .onChange(of: tab) { old, _ in session.leaves(old) }
    }

    // MARK: How much there is

    /// How many titles, how much of it is Trakt's, and that it is being read.
    private var standing: some View {
        HStack(spacing: 12) {
            Text(says).font(Typeface.body).foregroundStyle(Theme.inkSubtle).monospacedDigit().contentTransition(.opacity).lineLimit(2)
                .animation(Motion.quick, value: says)
            Spacer(minLength: 0)
            ReadAgainButton(turning: refreshing || lists.syncing || session.libraryState == .loading) { Task { await refresh() } }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private var says: String {
        let trakt = lists.connected.contains(.trakt)
        if tab == .history {
            let n = all.count
            if n == 0, phase == .loading || lists.syncing { return tr("Loading your history…") }
            return tr(n == 1 ? "{n} item" : "{n} items", ["n": n]) + (trakt && lists.syncing && n > 0 ? tr(" · Syncing Trakt…") : "")
        }
        let n = session.library.saved.count
        var parts: [String] = []
        if session.isKid {} else if trakt { parts.append(lists.syncing ? tr("Syncing Trakt…") : tr("{n} on Trakt", ["n": lists.onTrakt.count])) } else { parts.append(tr("Connect Trakt in Settings to sync")) }
        if phase == .ready { parts.append(model.hasStremioLogin ? tr("{n} in your Stremio library", ["n": n]) : tr(n == 1 ? "{n} item" : "{n} items", ["n": n])) }
        return parts.joined(separator: " · ")
    }

    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        async let own: Void = session.loadLibrary()
        if tab == .history { await lists.load(.history) } else { await session.readElsewhere(again: true) }
        await own
        refreshing = false
    }

    // MARK: The banner

    @ViewBuilder private var tools: some View {
        Button(tr("Featured"), systemImage: wantsBanner ? "eye" : "eye.slash") { model.change("libraryHero", .bool(!wantsBanner)) }
            .buttonStyle(PillButton()).foregroundStyle(wantsBanner ? Theme.ink : Theme.inkMuted)
            .contentTransition(.symbolEffect(.replace)).help(tr("Show a featured banner at the top of your library")).accessibilityAddTraits(wantsBanner ? .isSelected : [])
        if model.setting("wrappedButton")?.bool != false { Button(tr("Stats"), systemImage: "chart.bar") { model.open(.stats, from: nil) }.buttonStyle(PillButton()).help(tr("Stats")) }
        TabsMenu(model: model, tabs: offered, hidden: hidden)
    }

    private var wantsBanner: Bool { !session.isKid && model.setting("libraryHero")?.bool == true }
    private var hasBanner: Bool { wantsBanner && banner.count > 1 }
    static func bannerHeight(_ page: CGFloat) -> CGFloat { max(440, page * 0.6).rounded() }

    private struct Shown: Hashable { var on: Bool, tab: LibraryTab, phase: ListsModel.Phase, view: LibraryView, count: Int }

    /// Four of the titles the open tab shows, with the pictures and words of their pages.
    private func choose() async {
        guard wantsBanner else { return withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { banner = [] } }
        // Not at every letter typed.
        guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
        let shown = home.titles[tab]?() ?? groups.flatMap(\.items).map { TitleRef($0.item) }
        let ids = session.libraryFeatured.pick(shown.map { ($0.id, $0.poster != nil) }, tab: tab.key)
        let picks = ids.compactMap { id in shown.first { $0.id == id } }
        guard picks.count > 1 else { return withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { banner = [] } }
        let full = await withTaskGroup(of: (Int, TitleRef).self) { group in
            for (i, t) in picks.enumerated() { group.addTask { (i, (try? await model.meta(t)).map { TitleRef($0).merging(t) } ?? t) } }
            var out = picks
            for await (i, t) in group { out[i] = t }
            return out
        }
        guard !Task.isCancelled, full != banner else { return }
        withAnimation(Motion.pick(Motion.open, reduce: reduceMotion)) { banner = full }
    }

    private func search(_ prompt: String) -> some View { PageSearchField(prompt: prompt, text: $session.libraryView.text, focus: $searching).frame(width: 220) }

    private func animated<V>(_ path: WritableKeyPath<LibraryView, V>) -> Binding<V> {
        Binding(get: { session.libraryView[keyPath: path] }, set: { v in withAnimation(Motion.quick) { session.libraryView[keyPath: path] = v } })
    }

    // MARK: Titles

    @ViewBuilder private func content(_ groups: [LibraryGroup], _ sizes: CardSizes) -> some View {
        let w = sizes.gridPoster
        switch phase {
        case _ where tab == .torbox && lists.torbox == nil:
            PageNote(symbol: "externaldrive.badge.icloud", title: "TorBox", text: tr("Add your TorBox API key to browse and play your cloud files here."), action: (tr("Connect TorBox"), { model.openSettings(page: "sources") }))
        case .loading where tab == .torbox:
            VStack(spacing: 2) { ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 10).fill(Theme.surface).frame(height: 46) } }.padding(.horizontal, Theme.pageInset).padding(.top, 44).transition(.opacity)
        case .loading:
            LazyVGrid(columns: columns(sizes), alignment: .leading, spacing: 24) { ForEach(0..<(sizes.columns * 3), id: \.self) { _ in CardPlaceholder(width: w, picture: w * 1.5) } }
                .padding(.horizontal, Theme.pageInset).padding(.top, 58).transition(.opacity)
        case .failed where lists.cloudRefused && tab == .torbox:
            PageNote(symbol: "key.slash", title: tr("TorBox didn't accept the key"), text: tr("Check it in Settings."), action: (tr("Try again"), { Task { await lists.load(tab) } }))
        case .failed:
            PageNote(symbol: "wifi.exclamationmark", title: failure, text: tr("Check your connection and try again."), action: (tr("Try again"), { Task { if tab == .saved || tab == .history { await session.loadLibrary() } else { await lists.load(tab) } } }))
        case .ready where tab == .torbox:
            if lists.cloud.isEmpty {
                PageNote(symbol: "externaldrive.badge.icloud", title: tr("No finished downloads"), text: tr("Videos you download with TorBox show up here, ready to play."))
            } else { CloudFiles(model: model, lists: lists, nav: nav, text: session.libraryView.text).transition(.opacity) }
        case .ready where tab == .mal || tab == .aniList:
            let t = tab.tracker!, shown = anime
            if (lists.anime[t] ?? []).allSatisfy(\.items.isEmpty) {
                PageNote(symbol: "bookmark", title: t == .mal ? tr("Your MyAnimeList is empty") : tr("Your AniList is empty"),
                         text: t == .mal ? tr("Add anime to your MyAnimeList and they show up here, grouped by status and ready to edit.") : tr("Add anime to your AniList and they show up here, grouped by status and ready to edit."))
            } else if shown.isEmpty { none } else {
                AnimeLists(model: model, session: session, tracker: t, shown: shown, nav: nav, sizes: sizes).transition(.opacity)
            }
        case .ready:
            if entries.isEmpty {
                if tab == .trakt { halves(sizes) } else if tab == .simkl {
                    PageNote(symbol: "bookmark", title: tr("No items found in this section."), text: "")
                } else if tab == .publicMeta {
                    PageNote(symbol: "bookmark", title: lists.sites.list != nil ? tr("This PublicMetaDB list is empty.") : lists.sites.usualGone ? tr("Your default PublicMetaDB list is unavailable. Select a list and set it as default.") : tr("Your first \"Add to PMDB\" will create a private watchlist."), text: "")
                } else if tab == .letterboxd {
                    PageNote(symbol: "bookmark", title: lists.sites.desk.watchlist == nil ? tr("Your stremboxd.com address has no watchlist.") : tr("Your Letterboxd watchlist is empty."), text: "")
                } else if tab == .saved {
                    PageNote(symbol: "bookmark", title: tr("Your library is empty"), text: tr("Titles you save show up here. What you have watched is under History."))
                } else {
                    PageNote(symbol: "clock", title: tr("Nothing watched yet"), text: tr("Press play on something. It'll show up here once you start watching."))
                }
            } else if tab == .trakt { halves(sizes).transition(.opacity) } else if groups.isEmpty {
                none
            } else {
                ZStack(alignment: .topLeading) {
                    shelves(groups, sizes, heads: groups.count > 1 || session.libraryView.sort == .recent && session.libraryView.byDate && tab != .letterboxd)
                        .id(byEpisode).transition(.opacity)
                }
                .padding(.horizontal, Theme.pageInset)
                .opacity(tab == .publicMeta && lists.sites.turning ? 0.4 : 1)
                .transition(.opacity)
            }
        }
    }

    private func shelves(_ groups: [LibraryGroup], _ sizes: CardSizes, heads: Bool) -> some View {
        VStack(alignment: .leading, spacing: 36) {
            ForEach(groups) { g in
                let row = "\(session.libraryTab)-\(g.id)"
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    if heads { Text(Self.shown(g.title)).font(Typeface.heading).foregroundStyle(Theme.ink) }
                    if byEpisode {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(sizes.gridWide), spacing: CardSizes.gridGap, alignment: .top), count: sizes.wideColumns), alignment: .leading, spacing: 26) {
                            ForEach(g.items) { e in episode(e, row, sizes.gridWide) }
                        }
                    } else {
                        LazyVGrid(columns: columns(sizes), alignment: .leading, spacing: 24) {
                            ForEach(g.items) { e in card(e, row, sizes.gridPoster) }
                        }
                    }
                }
                .id(row)
            }
        }
    }

    private func halves(_ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 44) {
            ForEach(sections, id: \.name) { p in
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(p.name).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                        Text(tr("{shown} of {total}", ["shown": p.groups.reduce(0) { $0 + $1.items.count }, "total": p.total])).font(Typeface.body).monospacedDigit().foregroundStyle(Theme.inkSubtle).contentTransition(.numericText())
                    }
                    if p.groups.isEmpty {
                        Text(p.total == 0 ? p.none : tr("No matches for these filters.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).transition(.opacity)
                    } else { shelves(p.groups, sizes, heads: true).transition(.opacity) }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private var none: some View {
        PageNote(symbol: "line.3.horizontal.decrease", title: tr("No matches for these filters."), text: tr("Try another word, or show everything."),
                 action: (tr("Show everything"), { withAnimation(Motion.quick) { session.libraryView.text = ""; session.libraryView.kind = .all; session.libraryView.hideWatched = false } }))
    }

    private var failure: String {
        switch tab {
        case .trakt: tr("Couldn't reach Trakt.")
        case .simkl: tr("Couldn't reach Simkl.")
        case .aniList: tr("Couldn't reach AniList.")
        case .mal: tr("Couldn't reach MyAnimeList.")
        case .torbox: tr("Couldn't reach TorBox.")
        case .publicMeta: tr(PmdbFailure.read.words)
        case .letterboxd: tr("Couldn't reach Letterboxd. Try refreshing.")
        case .saved, .history, .local, .servers, .groups: tr("Couldn't load your library")
        }
    }

    private func columns(_ s: CardSizes) -> [GridItem] { Array(repeating: GridItem(.fixed(s.gridPoster), spacing: CardSizes.gridGap, alignment: .top), count: s.columns) }

    private func card(_ e: LibraryEntry, _ row: String, _ w: CGFloat) -> some View {
        let t = TitleRef(e.item)
        return CardButton(id: CardID(row: row, item: e.id), nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
            PosterCard(title: t, width: w, lit: lit, watched: e.isMovie && (e.watched || session.isWatched(t)), caption: caption(e), bin: bin(e, t))
                .frame(height: look.height(poster: w * 1.5), alignment: .top)
        }
        .panelMenu { menu(e, t) }
    }

    /// The history as its episodes: each opens its show there.
    private func episode(_ e: LibraryEntry, _ row: String, _ w: CGFloat) -> some View {
        let t = TitleRef(e.item)
        func open(_ rect: CGRect?) { model.open(t, at: e.episode, from: rect.map { PageOrigin(rect: $0, art: t.backdrop ?? t.poster, aspect: 9 / 16) }) }
        return CardButton(id: CardID(row: row, item: e.id), nav: nav, press: open) { lit in
            HistoryEpisode(model: model, session: session, entry: e, title: t, width: w, lit: lit, bin: bin(e, t)) { open(nav.frames[CardID(row: row, item: e.id).key]) }
        }
        .panelMenu {
            if e.episode != nil {
                Button(tr("Open episode"), systemImage: "play.rectangle") { open(nil) }
                PanelRule()
            }
            menu(e, t)
        }
    }

    private func clears(_ e: LibraryEntry) -> Bool { session.libraryTab == .history && model.hasStremioLogin && session.library.history.contains { $0.id == e.id } }

    /// The bin at a card's corner. The history has a question of its own; the library asks on the bin.
    private func bin(_ e: LibraryEntry, _ t: TitleRef) -> CardBin.Does? {
        if clears(e) { return CardBin.Does(label: tr("Clear Stremio watch history for this title…")) { clearing = t } }
        guard session.libraryTab == .saved, !session.isKid, session.library.saved.contains(where: { $0.id == e.id }) else { return nil }
        return CardBin.Does(label: tr("Remove from library"), sure: tr("Confirm remove from library")) { model.save(t, false) }
    }

    @ViewBuilder private func menu(_ e: LibraryEntry, _ t: TitleRef) -> some View {
            TitleMenu(model: model, session: session, title: t)
            if session.libraryTab == .publicMeta, let l = lists.sites.list {
                PanelRule()
                Button(tr("Remove from {list} on PMDB", ["list": l.name]), systemImage: "minus.circle", role: .destructive) { lists.sites.remove(e.id) { model.say(tr($0), "exclamationmark.triangle") } }
            }
            if clears(e) {
                PanelRule()
                Button(tr("Clear Stremio watch history for this title…"), systemImage: "clock.badge.xmark", role: .destructive) { clearing = t }
            }
    }

    private func caption(_ e: LibraryEntry) -> String {
        if session.libraryTab == .history {
            let day = e.date.map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: Words.current.language)).day().month(.abbreviated)) }
            let at = e.episode.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) } ?? (e.watched || !e.isMovie || e.progress <= 0 ? nil : "\(Int((e.progress * 100).rounded()))%")
            return [at, day].compactMap { $0 }.joined(separator: " · ")
        }
        let year = e.year ?? e.ids.lazy.compactMap { session.ids.year($0) }.first
        return year.map(String.init) ?? (e.isMovie ? tr("Movie") : tr("TV show"))
    }

    static func shown(_ group: String) -> String { Words.current.text(group) }
    static let groupKeys = [trKey("Today"), trKey("This week"), trKey("This month"), trKey("No date"), trKey("A to Z"), trKey("By year"), trKey("Everything")]

    private func learnYears() async {
        let list = all
        let missing = list.filter { e in !e.ids.contains { years[$0] != nil || session.ids.year($0) != nil } }.map { TitleRef($0.item) }
        for start in stride(from: 0, to: missing.count, by: 6) {
            let part = missing[start..<min(start + 6, missing.count)]
            let got = await withTaskGroup(of: (String, Int?).self) { group in
                for t in part { group.addTask { (t.id, (try? await model.meta(t))?.releaseInfo.flatMap { Int($0.prefix(4)) }) } }
                var out: [String: Int] = [:]
                for await (id, y) in group { if let y { out[id] = y } }
                return out
            }
            if Task.isCancelled { return }
            withAnimation(Motion.quick) { years.merge(got) { _, b in b } }
            session.ids.keepYears(got)
        }
    }

    private func clear(_ t: TitleRef) {
        let who = model.active?.syncId
        Task {
            if await model.forgetHistory(t) {
                await session.loadLibrary()
                model.say(tr("History cleared"), "clock.badge.xmark", to: who)
            } else { model.say(tr("Couldn't clear it. Its history isn't kept in Stremio, or Stremio didn't answer."), "exclamationmark.triangle", to: who) }
        }
    }
}

/// Controls side by side, on as many lines as the width needs.
struct FlowLine: Layout {
    var spacing: CGFloat = 12

    private func place(_ width: CGFloat, _ subviews: Subviews) -> (spots: [CGPoint], size: CGSize) {
        var spots: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            spots.append(CGPoint(x: x, y: y))
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return (spots, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = place(bounds.width, subviews)
        for (v, at) in zip(subviews, p.spots) { v.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), anchor: .topLeading, proposal: .unspecified) }
    }
}
