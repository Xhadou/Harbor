import HarborKit
import SwiftUI

enum LibraryTab: Hashable { case saved, history, local, servers, torbox, groups, trakt, aniList, mal, simkl, publicMeta, letterboxd }

/// My Library: what the profile saved, what it watched, and its lists elsewhere (library.tsx).
struct LibraryPage: View {
    let model: AppModel
    @Bindable var session: BrowseSession
    @State private var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @State private var shape = GridShape()
    @State private var clearing: TitleRef?
    @State private var home = HomeShelves()
    /// The years found for the sort by year.
    @State private var years: [String: Int] = [:]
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
        case .saved: session.library.saved
        case .history: session.library.history
        case .trakt: lists.traktHistory ? lists.history : lists.watchlist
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

    private var entries: [LibraryEntry] {
        var list = all
        if session.libraryView.sort == .year { for i in list.indices { list[i].year = list[i].ids.lazy.compactMap { years[$0] ?? session.ids.year($0) }.first } }
        return list
    }

    private var groups: [LibraryGroup] { session.libraryView.groups(entries, clock: session.browsing.clock) }

    @Environment(\.cardLook) private var look

    var body: some View {
        let groups = groups
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if viewport.width > 0 {
                        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth)
                        let _ = (shape.columns = sizes.columns)
                        PageHeading(title: tr("My Library")) {
                            if !session.isKid {
                                HStack(spacing: 8) {
                                    if model.setting("wrappedButton")?.bool != false { Button(tr("Stats"), systemImage: "chart.bar") { model.open(.stats, from: nil) }.buttonStyle(PillButton()) }
                                    TabsMenu(model: model, tabs: offered, hidden: hidden)
                                }
                            }
                        }
                        ScrollView(.horizontal) {
                            PillPicker(offered.filter { $0 == tab || !hidden.contains($0.key) }.map { ($0, $0.title) }, value: $session.libraryTab).padding(.horizontal, Theme.pageInset)
                        }
                        .scrollIndicators(.never)
                        .padding(.top, 20)
                        switch tab {
                        case .servers: ServersTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        case .local: LocalTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        case .groups: GroupsTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        default:
                            if phase == .ready { controls.padding(.top, 18).transition(.opacity) }
                            content(groups, sizes).padding(.top, 26).id(tab)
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
            nav.lines = {
                if let own = home.lines[tab]?() { return own }
                if tab == .torbox { return [.init(row: CloudFiles.row, items: CloudFiles.shown(lists, session.libraryView.text), columns: 1)] }
                if let t = tab.tracker, t.anime { return anime.map { .init(row: AnimeLists.row(t, $0), items: $0.items.map(\.id), columns: shape.columns) } }
                return self.groups.map { .init(row: "\(tab)-\($0.id)", items: $0.items.map(\.id), columns: shape.columns) }
            }
            nav.onDwell = { id in if let e = entries.first(where: { $0.id == id.item }) { session.rested(on: TitleRef(e.item)) } }
        }
        .task { await session.loadLibrary() }
        .task {
            await lists.connect()
            // A service disconnected since: back to the library.
            if !offered.contains(tab) { session.libraryTab = .saved }
        }
        .task(id: tab) { nav.set(nil); await lists.load(tab) }
        .task(id: "\(session.libraryView.sort)\(tab)\(phase)") { if session.libraryView.sort == .year { await learnYears() } }
        .confirmationDialog(tr("Clear Stremio watch history for this title?"), isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } })) {
            Button(tr("Clear title history"), role: .destructive) { if let t = clearing { clear(t) } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { Text(tr("Its places and watched marks are taken out of your Stremio account. The title stays in your library if you saved it.")) }
    }

    // MARK: Controls

    /// Which of a service's lists is shown.
    @ViewBuilder private var parts: some View {
        if tab == .trakt {
            PillPicker(counted: [(false, tr("Trakt watchlist"), lists.watchlist.count), (true, tr("Trakt history"), lists.history.count)], value: Bindable(lists).traktHistory)
        } else if tab == .simkl {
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
                SortMenu(options: LibrarySort.allCases.map { ($0, SortNames.shown($0.label)) }, value: animated(\.sort))
                // Letterboxd gives no dates to group by.
                if session.libraryView.sort == .recent, tab != .letterboxd {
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
        .onChange(of: tab) { session.libraryView.text = ""; session.libraryView.kind = .all }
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
                if tab == .trakt {
                    PageNote(symbol: "bookmark", title: lists.traktHistory ? tr("No history yet.") : tr("Nothing saved on Trakt yet."), text: "")
                } else if tab == .simkl {
                    PageNote(symbol: "bookmark", title: tr("No items found in this section."), text: "")
                } else if tab == .publicMeta {
                    PageNote(symbol: "bookmark", title: lists.sites.list != nil ? tr("This PublicMetaDB list is empty.") : lists.sites.usualGone ? tr("Your default PublicMetaDB list is unavailable. Select a list and set it as default.") : tr("Your first \"Add to PMDB\" will create a private watchlist."), text: "")
                } else if tab == .letterboxd {
                    PageNote(symbol: "bookmark", title: tr("Your Letterboxd watchlist is empty."), text: "")
                } else if tab == .saved {
                    PageNote(symbol: "bookmark", title: tr("Your library is empty"), text: tr("Titles you save show up here. What you have watched is under History."))
                } else {
                    PageNote(symbol: "clock", title: tr("Nothing watched yet"), text: tr("Press play on something. It'll show up here once you start watching."))
                }
            } else if groups.isEmpty {
                none
            } else {
                VStack(alignment: .leading, spacing: 36) {
                    ForEach(groups) { g in
                        let row = "\(session.libraryTab)-\(g.id)"
                        VStack(alignment: .leading, spacing: CardSizes.headGap) {
                            if groups.count > 1 || session.libraryView.sort == .recent && session.libraryView.byDate && tab != .letterboxd {
                                Text(Self.shown(g.title)).font(Typeface.heading).foregroundStyle(Theme.ink)
                            }
                            LazyVGrid(columns: columns(sizes), alignment: .leading, spacing: 24) {
                                ForEach(g.items) { e in card(e, row, w) }
                            }
                        }
                        .id(row)
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                .opacity(tab == .publicMeta && lists.sites.turning ? 0.4 : 1)
                .transition(.opacity)
            }
        }
    }

    private var none: some View {
        PageNote(symbol: "line.3.horizontal.decrease", title: tr("No matches for these filters."), text: tr("Try another word, or show everything."),
                 action: (tr("Show everything"), { withAnimation(Motion.quick) { session.libraryView = LibraryView(sort: session.libraryView.sort, byDate: session.libraryView.byDate) } }))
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
            PosterCard(title: t, width: w, lit: lit, watched: e.isMovie && (e.watched || session.isWatched(t)), caption: caption(e))
                .frame(height: look.height(poster: w * 1.5), alignment: .top)
        }
        .contextMenu {
            Button(tr("View details"), systemImage: "info.circle") { model.open(t) }
            Divider()
            if session.isSaved(t) {
                Button(tr("Remove from watchlist"), systemImage: "bookmark.slash") { model.save(t, false) }
            } else {
                Button(tr("Add to watchlist"), systemImage: "bookmark") { model.save(t, true) }
            }
            if t.isMovie {
                let seen = session.isWatched(t)
                Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") { model.markFilm(t, !seen) }
            }
            CollectionsMenu(model: model, session: session, title: t)
            if session.libraryTab == .publicMeta, let l = lists.sites.list {
                Divider()
                Button(tr("Remove from {list} on PMDB", ["list": l.name]), systemImage: "minus.circle", role: .destructive) { lists.sites.remove(e.id) { model.say(tr($0), "exclamationmark.triangle") } }
            }
            if session.libraryTab == .history, model.hasStremioLogin {
                Divider()
                Button(tr("Clear Stremio watch history for this title…"), systemImage: "clock.badge.xmark", role: .destructive) { clearing = t }
            }
            Divider()
            Button(tr("Share as link"), systemImage: "link") { model.copyLink(t) }
        }
    }

    private func caption(_ e: LibraryEntry) -> String {
        if session.libraryTab == .history {
            let day = e.date.map { Date(timeIntervalSince1970: Double($0) / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: Words.current.language)).day().month(.abbreviated)) }
            let at = e.episode.map { tr("S{s} E{e}", ["s": $0.season, "e": $0.episode]) } ?? (e.watched || !e.isMovie || e.progress <= 0 ? nil : "\(Int((e.progress * 100).rounded()))%")
            return [at, day].compactMap { $0 }.joined(separator: " · ")
        }
        let year = e.year ?? e.ids.lazy.compactMap { session.ids.year($0) }.first
        return year.map(String.init) ?? (e.isMovie ? tr("Movie") : tr("Show"))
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
        Task {
            if (try? await session.titles.clearHistory(t.id)) == true {
                await session.loadLibrary()
                model.say(tr("History cleared"), "clock.badge.xmark")
            } else { model.say(tr("Couldn't clear it. Its history isn't kept in Stremio, or Stremio didn't answer."), "exclamationmark.triangle") }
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
