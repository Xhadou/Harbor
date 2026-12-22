import HarborKit
import SwiftUI

enum LibraryTab: Hashable { case saved, history, local, servers }

/// My Library: what the profile saved, and what it watched (library.tsx).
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

    private var entries: [LibraryEntry] {
        var list = session.libraryTab == .saved ? session.library.saved : session.library.history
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
                            PillPicker([(LibraryTab.saved, tr("Library")), (.history, tr("Watch history")), (.local, tr("Local")), (.servers, tr("Media Servers"))], value: $session.libraryTab)
                        }
                        if session.libraryTab == .servers {
                            ServersTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        } else if session.libraryTab == .local {
                            LocalTab(model: model, session: session, nav: nav, shelves: home, sizes: sizes).transition(.opacity)
                        } else {
                            if session.libraryState == .ready, !entries.isEmpty { controls.padding(.top, 24).transition(.opacity) }
                            content(groups, sizes).padding(.top, 26).id(session.libraryTab)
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
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty && !searching && !home.typing, model: model)
        .onAppear {
            nav.lines = { home.lines[session.libraryTab]?() ?? self.groups.map { .init(row: "\(session.libraryTab)-\($0.id)", items: $0.items.map(\.id), columns: shape.columns) } }
            nav.onDwell = { id in if let e = entries.first(where: { $0.id == id.item }) { session.rested(on: TitleRef(e.item)) } }
        }
        .task { await session.loadLibrary() }
        .task(id: "\(session.libraryView.sort)\(session.libraryTab)\(session.libraryState)") { if session.libraryView.sort == .year { await learnYears() } }
        .confirmationDialog(tr("Clear Stremio watch history for this title?"), isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } })) {
            Button(tr("Clear title history"), role: .destructive) { if let t = clearing { clear(t) } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { Text(tr("Its places and watched marks are taken out of your Stremio account. The title stays in your library if you saved it.")) }
    }

    // MARK: Controls

    private var controls: some View {
        let counts = LibraryView.counts(session.libraryTab == .saved ? session.library.saved : session.library.history)
        return FlowLine(spacing: 12) {
            PillPicker(counted: [(LibraryKind.all, tr("All"), counts[.all]), (.movie, tr("Movies"), counts[.movie]), (.series, tr("Shows"), counts[.series])], value: animated(\.kind))
            PageSearchField(prompt: tr("Search title…"), text: $session.libraryView.text, focus: $searching).frame(width: 220)
            SortMenu(options: LibrarySort.allCases.map { ($0, SortNames.shown($0.label)) }, value: animated(\.sort))
            if session.libraryView.sort == .recent {
                Button(tr("Group by date")) { withAnimation(Motion.quick) { session.libraryView.byDate.toggle() } }.buttonStyle(PillButton(on: session.libraryView.byDate, large: true)).transition(.opacity)
            }
            if session.libraryTab == .saved {
                Button(tr("Hide watched")) { withAnimation(Motion.quick) { session.libraryView.hideWatched.toggle() } }.buttonStyle(PillButton(on: session.libraryView.hideWatched, large: true)).transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .onChange(of: session.libraryView.sort) { _, s in model.change("librarySort", .string(s.rawValue)) }
    }

    private func animated<V>(_ path: WritableKeyPath<LibraryView, V>) -> Binding<V> {
        Binding(get: { session.libraryView[keyPath: path] }, set: { v in withAnimation(Motion.quick) { session.libraryView[keyPath: path] = v } })
    }

    // MARK: Titles

    @ViewBuilder private func content(_ groups: [LibraryGroup], _ sizes: CardSizes) -> some View {
        let w = sizes.gridPoster
        switch session.libraryState {
        case .loading:
            LazyVGrid(columns: columns(sizes), alignment: .leading, spacing: 24) { ForEach(0..<(sizes.columns * 3), id: \.self) { _ in CardPlaceholder(width: w, picture: w * 1.5) } }
                .padding(.horizontal, Theme.pageInset).padding(.top, 58).transition(.opacity)
        case .failed:
            PageNote(symbol: "wifi.exclamationmark", title: tr("Couldn't load your library"), text: tr("Check your connection and try again."), action: (tr("Try again"), { Task { await session.loadLibrary() } }))
        case .ready:
            if entries.isEmpty {
                if session.libraryTab == .saved {
                    PageNote(symbol: "bookmark", title: tr("Your library is empty"), text: tr("Titles you save show up here. What you have watched is under History."))
                } else {
                    PageNote(symbol: "clock", title: tr("Nothing watched yet"), text: tr("Press play on something. It'll show up here once you start watching."))
                }
            } else if groups.isEmpty {
                PageNote(symbol: "line.3.horizontal.decrease", title: tr("No matches for these filters."), text: tr("Try another word, or show everything."),
                         action: (tr("Show everything"), { withAnimation(Motion.quick) { session.libraryView = LibraryView(sort: session.libraryView.sort, byDate: session.libraryView.byDate) } }))
            } else {
                VStack(alignment: .leading, spacing: 36) {
                    ForEach(groups) { g in
                        let row = "\(session.libraryTab)-\(g.id)"
                        VStack(alignment: .leading, spacing: CardSizes.headGap) {
                            if groups.count > 1 || session.libraryView.sort == .recent && session.libraryView.byDate {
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
                .transition(.opacity)
            }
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
                Button(tr("Remove from library"), systemImage: "bookmark.slash") { model.save(t, false) }
            } else {
                Button(tr("Add to watchlist"), systemImage: "bookmark") { model.save(t, true) }
            }
            if t.isMovie {
                let seen = session.isWatched(t)
                Button(seen ? tr("Mark as unwatched") : tr("Mark as watched"), systemImage: seen ? "eye.slash" : "eye") { model.markFilm(t, !seen) }
            }
            CollectionsMenu(model: model, session: session, title: t)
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
        let list = session.libraryTab == .saved ? session.library.saved : session.library.history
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
