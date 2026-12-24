import HarborKit
import Observation
import SwiftUI

/// What the library's Local and Media Servers pages share with the page around them.
@MainActor
@Observable
final class HomeShelves {
    /// Their cards, for the page's arrow keys.
    @ObservationIgnored var lines: [LibraryTab: () -> [CardNav.Line]] = [:]
    /// A search box of theirs has the keyboard.
    var typing = false
    /// The titles they show, for the banner over the page.
    @ObservationIgnored var titles: [LibraryTab: () -> [TitleRef]] = [:]
    @ObservationIgnored var servers: ServersModel?
    @ObservationIgnored var local: LocalModel?
}

@MainActor
@Observable
final class ServersModel {
    var shelf: ServerShelf { didSet { if shelf != oldValue { shelf.keep(store, section: "media-servers", profile: profile) } } }
    private(set) var collections: [ServerCollection]?
    private(set) var members: [String: Set<String>] = [:]
    var open: ServerCollection?
    /// Posters TMDB has for titles whose server has none.
    private(set) var posters: [String: String] = [:]
    /// How many unknown titles there were when the reminder was put away: more bring it back.
    private(set) var dismissed: Int
    @ObservationIgnored private let store: Store
    @ObservationIgnored private let profile: String
    @ObservationIgnored private var asking: Set<String> = []
    @ObservationIgnored private var last: (key: [AnyHashable], titles: [ServerTitle])?

    private var dismissedKey: String { "media-server.review-dismissed.v2.\(profile)" }

    init(store: Store, profile: String) {
        self.store = store; self.profile = profile
        shelf = ServerShelf(store, section: "media-servers", profile: profile)
        dismissed = store.string("media-server.review-dismissed.v2.\(profile)").flatMap(Int.init) ?? 0
    }

    func dismiss(_ count: Int) { dismissed = count; store.set("\(count)", for: dismissedKey) }

    /// The titles as filtered, worked out again only when something about them changed.
    func titles(_ s: HomeServers) -> [ServerTitle] {
        let key: [AnyHashable] = [shelf, s.revision, s.syncing.isEmpty, open, open.flatMap { members[$0.id] }]
        if let last, last.key == key { return last.titles }
        var list: [ServerTitle]
        if shelf.kind == .collections, let open {
            let inside = members[open.id] ?? []
            list = s.titles.filter { !inside.isDisjoint(with: $0.itemKeys) }
        } else { list = shelf.shown(s.titles, settled: s.syncing.isEmpty) }
        if shelf.kind == .collections, open == nil { list = [] }
        last = (key, list)
        return list
    }

    func readCollections(_ s: HomeServers) async {
        let on = s.enabled, way = s.way
        let found = await withTaskGroup(of: (Int, [ServerCollection]).self) { group in
            for (i, c) in on.enumerated() { group.addTask { (i, (try? await way.adapter(c).collections(c)) ?? []) } }
            var out: [Int: [ServerCollection]] = [:]
            for await (i, l) in group { out[i] = l }
            return on.indices.flatMap { out[$0] ?? [] }
        }
        guard !Task.isCancelled else { return }
        withAnimation(Motion.quick) { collections = found; members = [:] }
        if shelf.kind == .collections { await readMembers(s) }
    }

    /// What is in the collections: of the open one first, of all of them when they are searched.
    func readMembers(_ s: HomeServers) async {
        let wanted = open.map { [$0] } ?? (shelf.text.isEmpty ? [] : collections ?? [])
        for c in wanted where members[c.id] == nil {
            guard let server = s.enabled.first(where: { $0.id == c.connectionId }), !Task.isCancelled else { continue }
            let ids = (try? await s.way.adapter(server).members(server, of: c.serverId)) ?? []
            withAnimation(Motion.quick) { members[c.id] = Set(ids.map { "\(server.id):\($0)" }) }
        }
    }

    func poster(_ t: ServerTitle, _ s: HomeServers, _ b: BrowseSession) -> String? {
        if let own = s.picture(t.posterPath, on: t.posterConnection) { return own }
        if let tt = t.identity.imdbId { return "https://images.metahub.space/poster/medium/\(tt)/img" }
        if let found = posters[t.id] { return found }
        if t.isKnown, b.hasKey, asking.insert(t.id).inserted {
            Task { if let p = await b.browsing.poster(of: t.identity, t.kind) { posters[t.id] = p } }
        }
        return nil
    }
}

/// The library's Media Servers page (media-servers-tab.tsx).
struct ServersTab: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let shelves: HomeShelves
    let sizes: CardSizes
    @FocusState private var searching: Bool
    @Environment(\.cardLook) private var look

    private var servers: HomeServers { model.servers }
    private var page: ServersModel {
        if let m = shelves.servers { return m }
        let m = ServersModel(store: model.store, profile: session.profile.syncId)
        shelves.servers = m
        return m
    }

    var body: some View {
        let page = page, list = page.titles(servers)
        VStack(alignment: .leading, spacing: 0) {
            if servers.connections.isEmpty {
                PageNote(symbol: "server.rack", title: tr("You haven’t connected a media server"), text: tr("Connect Jellyfin, Emby, or Plex in Streaming sources."),
                         action: (tr("Connect now"), model.manageServers))
            } else {
                controls(page).padding(.top, 24)
                review(page)
                if page.shelf.kind == .collections, page.open == nil { sets(page).padding(.top, 26) } else { titles(page, list).padding(.top, 26) }
            }
        }
        .animation(Motion.quick, value: page.shelf.kind)
        .animation(Motion.quick, value: page.open)
        .onChange(of: searching) { _, on in shelves.typing = on }
        .onAppear {
            shelves.titles[.servers] = { [servers, page] in page.titles(servers).filter(\.isKnown).map { $0.ref(poster: nil) } }
            shelves.lines[.servers] = { [servers, page] in
                if page.shelf.kind == .collections, page.open == nil { return [.init(row: "sets", items: shownSets(page).map(\.id), columns: sizes.columns)] }
                return [.init(row: "servers", items: page.titles(servers).map(\.id), columns: sizes.columns)]
            }
        }
        .onDisappear { shelves.typing = false }
        .task(id: servers.enabled.map(\.id)) { if page.collections == nil || !servers.enabled.isEmpty { await page.readCollections(servers) } }
        .task(id: "\(page.open?.id ?? "")|\(page.shelf.kind)|\(page.shelf.text)|\(page.collections?.count ?? 0)") { if page.shelf.kind == .collections { await page.readMembers(servers) } }
        .onChange(of: servers.syncing.isEmpty) { _, done in if done { Task { await page.readCollections(servers) } } }
    }

    // MARK: Controls

    private func controls(_ page: ServersModel) -> some View {
        @Bindable var page = page
        let all = servers.titles
        let libraries = Dictionary(servers.items.map { ($0.libraryId, $0.libraryName ?? $0.libraryId) }) { a, _ in a }.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
        let genres = ServerShelf.genres(all)
        return FlowLine(spacing: 12) {
            PillPicker(counted: [(ServerShelf.Kind.all, tr("All"), all.count), (.movie, tr("Movies"), all.count { $0.kind == .movie }), (.series, tr("Shows"), all.count { $0.kind == .series }),
                                 (.collections, tr("Collections"), page.collections?.count ?? 0)],
                       value: Binding(get: { page.shelf.kind }, set: { k in withAnimation(Motion.quick) { page.open = nil; page.shelf.kind = k } }))
            PageSearchField(prompt: tr("Search title…"), text: $page.shelf.text, focus: $searching).frame(width: 170)
            if servers.connections.count > 1 {
                SortMenu(options: [(String?.none, tr("All servers"))] + servers.connections.map { ($0.id, $0.name) }, value: animated(page, \.server), symbol: "server.rack")
            }
            if libraries.count > 1 {
                SortMenu(options: [(String?.none, tr("All libraries"))] + libraries.map { ($0.key, $0.value) }, value: animated(page, \.library), symbol: "square.stack")
            }
            if !genres.isEmpty { GenrePicker(all: genres, picked: animated(page, \.genres)) }
            HStack(spacing: 12) { ShelfSort(shelf: $page.shelf); refresh }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private func animated<V>(_ page: ServersModel, _ path: WritableKeyPath<ServerShelf, V>) -> Binding<V> {
        Binding(get: { page.shelf[keyPath: path] }, set: { v in withAnimation(Motion.quick) { page.shelf[keyPath: path] = v } })
    }

    @ViewBuilder private var refresh: some View {
        if let step = servers.syncing.values.max(by: { $0.total < $1.total }) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(step.total > 0 ? "\(step.processed.formatted()) / \(step.total.formatted())" : tr("Loading…")).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkMuted)
            }
            .frame(height: 34)
            .transition(.opacity)
        } else {
            Button { Task { await servers.readAll() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(PillButton(large: true)).help(tr("Refresh")).accessibilityLabel(tr("Refresh")).transition(.opacity)
        }
    }

    @ViewBuilder private func review(_ page: ServersModel) -> some View {
        let unknown = servers.titles.filter { !$0.isKnown }
        if unknown.count > page.dismissed, let first = unknown.first {
            ReviewNote(count: unknown.count, review: { model.identify(first) }, dismiss: { withAnimation(Motion.quick) { page.dismiss(unknown.count) } })
                .padding(.horizontal, Theme.pageInset).padding(.top, 20).transition(.opacity)
        }
    }

    // MARK: Titles

    private var columns: [GridItem] { Array(repeating: GridItem(.fixed(sizes.gridPoster), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns) }

    @ViewBuilder private func titles(_ page: ServersModel, _ list: [ServerTitle]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if let set = page.open {
                Button { page.open = nil } label: { Label(set.name, systemImage: "chevron.backward") }.buttonStyle(PillButton(large: true)).padding(.horizontal, Theme.pageInset)
            }
            if !servers.ready || page.open.map({ page.members[$0.id] == nil }) ?? false {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) { ForEach(0..<(sizes.columns * 2), id: \.self) { _ in CardPlaceholder(width: sizes.gridPoster, picture: sizes.gridPoster * 1.5) } }
                    .padding(.horizontal, Theme.pageInset).transition(.opacity)
            } else if list.isEmpty {
                if servers.syncing.isEmpty { PageNote(symbol: "line.3.horizontal.decrease", title: tr("No matches for these filters."), text: tr("Try another word, or show everything."), action: (tr("Show everything"), { withAnimation(Motion.quick) { page.open = nil; page.shelf = ServerShelf() } })) }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) { ForEach(list) { card($0, page) } }.padding(.horizontal, Theme.pageInset)
            }
        }
    }

    private func card(_ t: ServerTitle, _ page: ServersModel) -> some View {
        let w = sizes.gridPoster, ref = t.ref(poster: page.poster(t, servers, session))
        return CardButton(id: CardID(row: "servers", item: t.id), nav: nav, press: { _ in model.openAtHome(t, as: ref) }) { lit in
            PosterCard(title: ref, width: w, lit: lit, watched: t.kind == .movie && (session.isWatched(ref) || t.progress?.played == true), caption: caption(t))
                .overlay(alignment: .top) {
                    ZStack {
                        if ref.poster == nil { NoPicture(lit: lit) }
                        CardPlay(lit: lit)
                        tags(t, lit: lit)
                    }
                    .frame(width: w, height: w * 1.5)
                    .modifier(WithLift(on: lit, width: w))
                }
                .frame(height: look.height(poster: w * 1.5), alignment: .top)
                // The awards would lie under the tags and the buttons.
                .environment(\.cardDesk, nil)
        }
        .overlay(alignment: .topTrailing) { CardTools(nav: nav, id: CardID(row: "servers", item: t.id), tools: tools(t, ref)) { menu(t, ref) } }
        .panelMenu { menu(t, ref) }
    }

    /// Whose it is and how much of it there is, on its picture.
    private func tags(_ t: ServerTitle, lit: Bool) -> some View {
        let first = servers.connections.first { t.connections.contains($0.id) }, n = t.kind == .series ? t.episodes : t.versions
        return ZStack {
            if let first {
                CardTag(provider: AnyView(ServerMark(provider: first.provider, size: 13)), text: first.name + (t.connections.count > 1 ? " +\(t.connections.count - 1)" : ""))
                    // Beside the buttons while they are there.
                    .padding(.trailing, lit ? 38 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if n > 0 { CardTag(symbol: t.kind == .series ? "play.rectangle.on.rectangle" : "square.stack", text: n.formatted()).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing) }
        }
        .animation(Motion.quick, value: lit)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func tools(_ t: ServerTitle, _ ref: TitleRef) -> [CardTool] {
        var out: [CardTool] = []
        if t.isKnown { out.append(CardTool("info", tr("Open details")) { model.openDetails(t, as: ref) }) }
        out.append(CardTool("wand.and.sparkles", tr("Fix match")) { model.identify(t) })
        if t.isKnown, model.canDownload { out.append(CardTool("arrow.down.to.line", tr("Choose version to download")) { model.openAtHome(t, as: ref, saving: true) }) }
        return out
    }

    @ViewBuilder private func menu(_ t: ServerTitle, _ ref: TitleRef) -> some View {
            if t.isKnown {
                Button(t.kind == .series ? tr("Choose episode") : tr("Choose version"), systemImage: "play") { model.openAtHome(t, as: ref) }
                Button(tr("View details"), systemImage: "info.circle") { model.openDetails(t, as: ref) }
                if model.canDownload { Button(tr("Choose version to download"), systemImage: "arrow.down.to.line") { model.openAtHome(t, as: ref, saving: true) } }
            }
            Button(tr("Fix match"), systemImage: "wand.and.sparkles") { model.identify(t) }
            PanelRule()
            Button(tr("Manage home servers"), systemImage: "server.rack", action: model.manageServers)
    }

    private func caption(_ t: ServerTitle) -> String {
        var parts = [t.year.map(String.init)]
        if t.kind == .series { parts.append(t.episodes == 1 ? tr("1 episode") : tr("{n} episodes", ["n": t.episodes])) } else if t.versions > 1 { parts.append(tr("{n} versions", ["n": t.versions])) }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Collections

    private func shownSets(_ page: ServersModel) -> [ServerCollection] { page.shelf.shown(page.collections ?? [], members: page.members, titles: servers.titles) }

    @ViewBuilder private func sets(_ page: ServersModel) -> some View {
        let list = shownSets(page), w = sizes.gridPoster
        if page.collections == nil {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) { ForEach(0..<sizes.columns, id: \.self) { _ in CardPlaceholder(width: w, picture: w * 1.5) } }.padding(.horizontal, Theme.pageInset)
        } else if list.isEmpty {
            PageNote(symbol: "square.stack", title: page.shelf.text.isEmpty ? tr("No collections on these servers.") : tr("No matches for these filters."), text: "")
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                ForEach(list) { c in
                    let name = servers.connections.first { $0.id == c.connectionId }?.name
                    CardButton(id: CardID(row: "sets", item: c.id), nav: nav, press: { _ in page.open = c }) { lit in
                        PosterCard(title: TitleRef(id: c.id, type: "collection", name: c.name, poster: servers.picture(c.posterPath, on: c.connectionId)), width: w, lit: lit,
                                   caption: [name, c.childCount.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                            .frame(height: look.height(poster: w * 1.5), alignment: .top)
                    }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }
}

/// Some titles aren't known: a way to say what they are, or not to be told again.
struct ReviewNote: View {
    let count: Int
    let review: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "questionmark.circle").font(.system(size: 16)).foregroundStyle(Theme.inkMuted)
            Text(count == 1 ? tr("1 title needs review — help us identify it.") : tr("{n} titles need review — help us identify them.", ["n": count])).font(Typeface.body).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            Button(tr("Review"), action: review).buttonStyle(PillButton())
            Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.inkMuted).frame(width: 26, height: 26).contentShape(Circle()) }
                .buttonStyle(.plain).help(tr("Dismiss")).accessibilityLabel(tr("Dismiss"))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.surface, in: .rect(cornerRadius: 12))
    }
}

struct GenrePicker: View {
    let all: [(name: String, count: Int)]
    @Binding var picked: Set<String>

    var body: some View {
        PanelMenu {
            ForEach(all, id: \.name) { g in
                Toggle("\(GenreNames.shown(g.name)) (\(g.count))", isOn: Binding(get: { picked.contains(g.name) }, set: { on in if on { picked.insert(g.name) } else { picked.remove(g.name) } }))
            }
            .environment(\.panelStays, true)
            if !picked.isEmpty { PanelRule(); Button(tr("Clear genres")) { picked = [] } }
        } label: { MenuPill(text: picked.isEmpty ? tr("Genre") : picked.count == 1 ? GenreNames.shown(picked.first!) : tr("{n} genres", ["n": picked.count]), on: !picked.isEmpty) }
            .buttonStyle(.plain).fixedSize()
    }
}

struct ShelfSort: View {
    @Binding var shelf: ServerShelf

    var body: some View {
        PanelMenu {
            ForEach(ServerShelf.Sort.allCases, id: \.self) { s in PanelChoice(tr(s.label), on: shelf.sort == s) { withAnimation(Motion.quick) { shelf.sort = s } } }
            PanelRule()
            ForEach([false, true], id: \.self) { d in PanelChoice(d ? tr("Descending") : tr("Ascending"), on: shelf.descending == d) { withAnimation(Motion.quick) { shelf.descending = d } } }
        } label: { MenuPill(text: tr(shelf.sort.label), symbol: shelf.descending ? "arrow.down" : "arrow.up") }
            .buttonStyle(.plain).fixedSize()
            .accessibilityLabel(tr("Sort"))
    }
}

// MARK: What pressing one does

extension ServerTitle {
    var isMovie: Bool { kind == .movie }
    func ref(poster: String?) -> TitleRef {
        TitleRef(id: identity.id(kind) ?? id, type: isMovie ? "movie" : "series", name: name, poster: poster, releaseInfo: year.map(String.init), genres: genres)
    }
}

extension AppModel {
    func openDetails(_ t: ServerTitle, as ref: TitleRef) { if t.identity.id(t.kind) != nil { open(ref) } else { identify(t) } }

    /// A film's versions, a show's episodes; what it is, where that isn't known.
    func openAtHome(_ t: ServerTitle, as ref: TitleRef, saving: Bool = false) {
        guard t.isKnown else { return identify(t) }
        fits(ref) { [self] in
            Task {
                let known = await browse?.resolved(ref) ?? ref
                let keys = Set(t.itemKeys), items = servers.items.filter { keys.contains($0.key) }
                if t.isMovie {
                    chooseCopy(of: SourcesRequest(title: known, videoId: known.id), items.filter { $0.kind == .movie }.copies(servers.enabled).map(HeldCopy.server), poster: ref.poster, saving: saving)
                } else { chooseEpisode(items, of: known, poster: ref.poster, identity: t.identity, saving: saving) }
            }
        }
    }

    private func chooseEpisode(_ items: [ServerItem], of title: TitleRef, poster: String?, identity: ServerIdentity, saving: Bool) {
        let on = Dictionary(servers.enabled.map { ($0.id, $0) }) { a, _ in a }
        let list = items.episodes(of: identity).filter { on[$0.connectionId] != nil }
        let manage = MenuButton.MenuItem(title: tr("Manage home servers"), action: manageServers)
        let held = list.compactMap { i -> HeldEpisode? in
            let v = i.versions.first
            guard let s = v?.season ?? i.identity.season, let e = v?.episode ?? i.identity.episode else { return nil }
            let end = max(v?.episodeEnd ?? i.identity.episodeEnd ?? e, e), p = i.progress
            let part = p.flatMap { p in p.played ? nil : (p.durationMs ?? i.runtimeMs).flatMap { $0 > 0 ? Double(p.positionMs) / Double($0) : nil } } ?? 0
            return HeldEpisode(id: i.key, span: EpisodeSpan(season: s, episode: e, episodeEnd: end), file: v?.filename ?? v?.name ?? i.title, quality: v?.resolution?.uppercased(), mark: on[i.connectionId], progress: part)
        }
        desk.ask { close in
            EpisodeChooser(model: self, title: title, poster: poster, note: tr("{n} episodes on home servers", ["n": held.count]), place: tr("Home servers"),
                           episodes: held.map { e in
                               var e = e
                               e.menu = [.init(title: tr("Choose source for this episode")) { self.pickEpisode(e, items, of: title, poster: poster, always: true) }]
                               if self.canDownload { e.menu.append(.init(title: tr("Choose version to download")) { self.pickEpisode(e, items, of: title, poster: poster, always: true, saving: true) }) }
                               e.menu.append(manage)
                               return e
                           },
                           pick: { self.pickEpisode($0, items, of: title, poster: poster, always: saving, saving: saving) },
                           save: self.canDownload ? { list in close(); self.saveEpisodes(list, items, of: title) } : nil,
                           symbol: saving ? "arrow.down.to.line" : "play.fill", close: close)
        }
    }

    /// One episode of those: its only copy at once, else a choice of them.
    private func pickEpisode(_ e: HeldEpisode, _ items: [ServerItem], of title: TitleRef, poster: String?, always: Bool = false, saving: Bool = false) {
        Task {
            let r = request(e, of: title, await soon(title)), copies = copies(e, items).map(HeldCopy.server)
            if copies.count == 1, !always { await play(copies[0], for: r) } else { chooseCopy(of: r, copies, poster: poster, saving: saving) }
        }
    }

    private func copies(_ e: HeldEpisode, _ items: [ServerItem]) -> [ServerCopy] {
        items.filter { $0.kind == .episode && $0.identity.season == e.span.season && $0.identity.episode == e.span.episode }.copies(servers.enabled)
    }

    private func request(_ e: HeldEpisode, of title: TitleRef, _ meta: Meta?) -> SourcesRequest {
        let there = meta?.videos.first { $0.season == e.span.season && $0.episode == e.span.episode }
        return SourcesRequest(title: title, videoId: there?.id ?? "\(title.id):\(e.span.season):\(e.span.episode)", episode: there)
    }

    /// The first copy of each, as the servers were connected; what is saved or under way stays as it is.
    private func saveEpisodes(_ list: [HeldEpisode], _ items: [ServerItem], of title: TitleRef) {
        Task {
            let meta = await soon(title)
            var added = 0
            for e in list {
                let r = request(e, of: title, meta)
                if let d = extras.downloads.item(title: title.id, video: r.videoId), d.active || d.status == .done { continue }
                if let c = copies(e, items).first, save(c, for: r) { added += 1 }
            }
            say(added == 0 ? tr("Saved offline") : tr("Added to downloads"), "arrow.down.to.line")
        }
    }

    func identify(_ t: ServerTitle) {
        guard let b = browse, active?.kid != true else { return }
        desk.ask { close in
            MatchDialog(session: b, file: t.name, words: t.name, movie: t.isMovie, done: { [servers] _, identity, _ in await servers.match(t, identity) }, close: close)
        }
    }
}
