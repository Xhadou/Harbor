import HarborKit
import HarborPlayer
import Observation
import SwiftUI

// The sheet over the film (cast-modal.tsx): what this title is, who is in it, and from there any
// other title, person, genre, the queue and the library, without leaving the film.

/// One view of the sheet. Those under it stay as they were left, for going back.
@MainActor
@Observable
final class AboutPage: Identifiable {
    enum Kind: Hashable { case title, person, search, queue, library, episodes, genre }

    let kind: Kind
    @ObservationIgnored let nav = CardNav()
    @ObservationIgnored let shape = GridShape()
    @ObservationIgnored let title: TitleModel?
    @ObservationIgnored let person: PersonModel?
    @ObservationIgnored let search: SearchModel?
    /// A genre's name and "movie" or "tv".
    @ObservationIgnored let genre: (name: String, kind: String)?
    /// A genre's pictures, one after another behind the top of the sheet.
    var art: String?
    /// As tall as what is in it.
    var height: CGFloat = 320

    init(_ kind: Kind, title: TitleModel? = nil, person: PersonModel? = nil, search: SearchModel? = nil, genre: (name: String, kind: String)? = nil) {
        self.kind = kind; self.title = title; self.person = person; self.search = search; self.genre = genre
    }
}

extension PlayerModel {
    /// Not for a kid, nor for a channel, which is no title.
    var hasAbout: Bool { !kid && !request.isLive && app?.browse != nil }

    func openAbout() {
        guard hasAbout, let app else { return }
        app.aside = { [weak self] page in self?.takes(page) ?? false }
        tools.set {
            tools.closePanel()
            tools.episodes = false
            tools.about = [AboutPage(.title, title: TitleModel(ref: request.title))]
        }
    }

    func closeAbout() { tools.set { tools.about = []; tools.aboutLeave = nil } }

    /// True when the sheet shows the page itself. What it has no view for is outside the player.
    private func takes(_ page: Page) -> Bool {
        guard !closed, !tools.about.isEmpty, let app else { return false }
        switch page {
        case .title(let t): show(AboutPage(.title, title: TitleModel(ref: t)))
        case .person(let p): show(AboutPage(.person, person: PersonModel(p)))
        case .list(.filter(.genre(_, let name), let kind)): show(AboutPage(.genre, genre: (name, kind)))
        case .sources: close(); return false
        default: leaveAbout { app.open(page) }
        }
        return true
    }

    func show(_ page: AboutPage) {
        if [.search, .queue, .library].contains(page.kind), tools.about.last?.kind == page.kind { return }
        tools.set { tools.about.append(page) }
    }

    /// Out of the player to a page of the app, once that is wanted.
    func leaveAbout(_ go: @escaping () -> Void) {
        let leave = { [self] in close(); go() }
        if app?.store.string("harbor.player.skipExitConfirm") == "1" { leave() } else { tools.set { tools.aboutLeave = leave } }
    }

    // MARK: Playing from it

    func play(fromAbout title: TitleRef, _ video: Video?) {
        guard !turnedAway, let app else { return }
        closeAbout()
        if let video, title.id == request.title.id { play(episode: video); return }
        close()
        if let video { app.launch(SourcesRequest(title: title, videoId: video.id, episode: video, startMs: app.resumeMs(title, videoId: video.id))) } else { app.playTitle(title) }
    }

    func play(fromAbout item: WatchQueue.Item) {
        guard !turnedAway else { return }
        closeAbout()
        remember("queueDrivesNav", true)
        play(queued: item)
    }

    func play(fromAbout item: ContinueItem) {
        guard !turnedAway, let app else { return }
        closeAbout()
        close()
        app.resume(item)
    }

    /// A guest of a watch party watches what its host plays.
    private var turnedAway: Bool {
        if follows { room?.refuse() }
        return follows
    }

    func isQueued(_ title: TitleRef, _ video: Video? = nil) -> Bool { queued.contains { $0.id == video?.id ?? title.id } }

    func toggleQueued(_ title: TitleRef, _ video: Video? = nil, runtime: String? = nil) {
        let item = WatchQueue.Item(type: title.type, titleId: title.id, name: title.name, poster: title.poster, background: title.backdrop, genres: title.genres, runtime: runtime, video: video)
        tools.set { changeQueue { $0.toggle(item) } }
    }

    // MARK: Keys

    /// The sheet has the keyboard to itself.
    func aboutKey(_ e: NSEvent, _ stroke: KeyStroke) -> Bool {
        guard let page = tools.about.last else { return false }
        if e.modifierFlags.contains(.command) { return false }
        let down = e.type == .keyDown
        if KeyWatch.typing {
            guard ["Escape", "ArrowDown"].contains(stroke.key) else { return false }
            guard down else { return true }
            NSApp.keyWindow?.makeFirstResponder(nil)
            if stroke.key == "Escape" { _ = tools.closeTop() } else { page.nav.move(dx: 0, dy: 1) }
            return true
        }
        guard down else { return true }
        if let leave = tools.aboutLeave {
            if stroke.key == "Escape" { _ = tools.closeTop() } else if stroke.key == "Enter" { leave() }
            return true
        }
        let next = Words.current.language == "ar" ? -1 : 1
        switch stroke.key {
        case "Escape": _ = tools.closeTop()
        case "ArrowLeft": page.nav.move(dx: -next, dy: 0)
        case "ArrowRight": page.nav.move(dx: next, dy: 0)
        case "ArrowUp": page.nav.move(dx: 0, dy: -1)
        case "ArrowDown": page.nav.move(dx: 0, dy: 1)
        case "Enter": _ = page.nav.press()
        default: break
        }
        return true
    }
}

struct AboutLayer: View {
    let model: PlayerModel

    var body: some View {
        ZStack {
            if let app = model.app, let session = app.browse, !model.tools.about.isEmpty {
                AboutSheet(model: model, app: app, session: session, pages: model.tools.about).transition(.opacity)
            }
            if let leave = model.tools.aboutLeave {
                LeaveQuestion(title: tr("Exit this video?"), text: tr("You'll leave the player and open the full details page."), leave: tr("Exit"), stay: { _ = model.tools.closeTop() }) { never in
                    if never { model.app?.store.set("1", for: "harbor.player.skipExitConfirm") }
                    leave()
                }
                .transition(.opacity)
            }
        }
    }
}

private struct AboutSheet: View {
    let model: PlayerModel
    let app: AppModel
    let session: BrowseSession
    /// Handed over, so the sheet keeps what it showed while it goes.
    let pages: [AboutPage]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let head: CGFloat = 62

    var body: some View {
        GeometryReader { g in
            let width = min(g.size.width * 0.72, 1152).rounded(), most = (g.size.height * 0.88).rounded()
            let height = min(most, (pages.last?.height ?? 320).rounded(.up) + Self.head)
            ZStack {
                Rectangle().fill(.black.opacity(0.62)).background(.ultraThinMaterial)
                    .contentShape(Rectangle()).onTapGesture { model.closeAbout() }
                VStack(spacing: 0) {
                    header.frame(height: Self.head)
                    ZStack(alignment: .top) {
                        ForEach(pages) { p in
                            let top = p.id == pages.last?.id
                            AboutPageView(model: model, app: app, session: session, page: p, width: width)
                                .opacity(top ? 1 : 0).allowsHitTesting(top).accessibilityHidden(!top)
                                .transition(.opacity)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .frame(width: width, height: height)
                .background(alignment: .top) { backdrop(width) }
                .background(Theme.canvas.opacity(0.94))
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.6), radius: 48, y: 24)
                .contentShape(.rect(cornerRadius: 18)).onTapGesture {}
                .opacity(model.tools.aboutLeave == nil ? 1 : 0)
                .animation(Motion.pick(Motion.open, reduce: reduceMotion), value: height)
                .animation(Motion.quick, value: pages.last?.id)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(pages.last?.person?.ref.name ?? tr("About this title"))
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    /// The picture of the genre, or of the title last looked at, behind the top of the sheet.
    private func backdrop(_ width: CGFloat) -> some View {
        let art = pages.last?.art ?? pages.last { $0.kind == .title }?.title?.ref.backdrop
        return ZStack {
            RemoteImage(art, width: width, height: 300).frame(width: width, height: 300).clipped().opacity(0.4)
                .id(art).transition(.opacity)
            LinearGradient(colors: [Theme.canvas.opacity(0.3), Theme.canvas.opacity(0.7), Theme.canvas], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: width, height: 300)
        .allowsHitTesting(false)
    }

    private var header: some View {
        let kind = pages.last?.kind
        return HStack(spacing: 8) {
            if pages.count > 1 {
                Button { _ = model.tools.closeTop() } label: {
                    HStack(spacing: 5) { Image(systemName: "chevron.backward").font(.system(size: 12, weight: .bold)); Text(tr("Back")) }
                        .font(.system(size: 13, weight: .semibold)).padding(.leading, 10).padding(.trailing, 14).frame(height: 32)
                        .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            } else {
                FactLabel(text: tr("About this title")).padding(.leading, 6).transition(.opacity)
            }
            Spacer(minLength: 12)
            if kind != .queue {
                IconChip(icon: "list.bullet", label: tr("Queue")) { model.show(AboutPage(.queue)) }
                    .overlay(alignment: .topTrailing) {
                        if !model.queued.isEmpty {
                            Text("\(model.queued.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Capsule().fill(.white)).offset(x: 5, y: -5).allowsHitTesting(false)
                        }
                    }
            }
            if kind != .library { IconChip(icon: "books.vertical", label: tr("Library")) { model.show(AboutPage(.library)) } }
            if kind != .search { IconChip(icon: "magnifyingglass", label: tr("Search")) { model.show(AboutPage(.search, search: SearchModel(session))) } }
            IconChip(icon: "xmark", label: tr("Close")) { model.closeAbout() }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 20)
    }
}

/// The scrolling part: what the view holds, and how tall it is for the sheet to fit it.
private struct AboutPageView: View {
    let model: PlayerModel
    let app: AppModel
    let session: BrowseSession
    let page: AboutPage
    let width: CGFloat

    var body: some View {
        let sizes = CardSizes(width: width, windowWidth: width)
        let _ = (page.shape.columns = sizes.columns)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    switch page.kind {
                    case .title:
                        let t = page.title!
                        AboutTitle(player: model, app: app, session: session, nav: page.nav, title: t, sizes: sizes) { model.leaveAbout { app.open(t.ref) } }
                    case .person: AboutPerson(app: app, session: session, nav: page.nav, person: page.person!, sizes: sizes)
                    case .search: AboutSearch(app: app, session: session, page: page, search: page.search!, sizes: sizes)
                    case .queue: AboutQueue(model: model, app: app, page: page)
                    case .library: AboutLibrary(app: app, session: session, page: page, sizes: sizes)
                    case .episodes: AboutEpisodes(model: model, app: app, page: page, title: page.title!)
                    case .genre: AboutGenre(app: app, session: session, page: page, sizes: sizes)
                    }
                }
                .frame(width: width, alignment: .topLeading)
                .padding(.top, 6).padding(.bottom, 32)
                .background(alignment: .top) { KeyScroller(nav: page.nav, proxy: proxy) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { page.height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .quiets(page.nav)
        }
        .environment(\.rowAtOnce, true)
    }
}

// MARK: A title

struct AboutTitle: View {
    /// Nil in the search, which plays nothing itself and has no queue.
    let player: PlayerModel?
    let app: AppModel
    let session: BrowseSession
    let nav: CardNav
    let title: TitleModel
    let sizes: CardSizes
    /// To the title's own page.
    let details: () -> Void
    @State private var whole = false
    private var playing: Bool { title.ref.id == player?.request.title.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            head
            story
            if !crew.isEmpty { CrewSection(model: app, credits: crew, nav: nav).transition(.opacity) }
            if !cast.isEmpty {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Cast"))
                    Strip(row: "cast", items: cast, nav: nav, cell: sizes.person, height: sizes.person + 10 + CardSizes.words, spacing: 20) { p, _ in
                        app.open(.person(p), from: nil)
                    } card: { p, _, lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit) }
                }
                .id("cast")
                .transition(.opacity)
            } else if !session.hasKey {
                Text(tr("Add a TMDB key in Settings to see the cast, crew and recommendations for every title."))
                    .font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
            }
            if !title.related.isEmpty {
                TitleRow(model: app, session: session, nav: nav, row: "related", title: tr("More Like This"), items: title.related, sizes: sizes, first: true).transition(.opacity)
            }
        }
        .onAppear { nav.lines = { [self] in lines } }
        .task { if title.extras == nil { await title.load(app) } }
    }

    private var cast: [PersonRef] { title.people.first?.number == 0 ? [] : title.people }
    /// Who made it; the rest of the crew is on the title's own page.
    private var crew: [TitleFacts.Credit] { TitleFacts.makers(title.extras?.facts?.credits ?? []) }
    private var genres: [String] { Array((title.meta?.genres ?? title.ref.genres).prefix(5)) }
    private var kind: String { title.ref.isMovie ? "movie" : "tv" }
    private func opens(_ genre: String) -> Int? { kind == "movie" ? Genres.movieId(genre) : Genres.tvId(genre) }

    private var lines: [CardNav.Line] {
        [.init(row: "genres", items: genres.filter { opens($0) != nil }),
         .init(row: "top", items: (player == nil ? ["details"] : [title.ref.isMovie ? (playing ? nil : "play") : "episodes", "details", "queue"]).compactMap { $0 }),
         .init(row: "crew", items: CrewSection.items(crew)), .init(row: "cast", items: cast.map(\.id)), .init(row: "related", items: title.related.map(\.id))]
    }

    private var head: some View {
        let t = title.ref, seen = session.isWatched(t)
        return HStack(alignment: .top, spacing: 24) {
            RemoteImage(t.poster, width: 148, height: 222)
                .frame(width: 148, height: 222).background(Theme.elevated)
                .overlay { Color.black.opacity(seen ? 0.35 : 0) }
                .overlay(alignment: .topTrailing) {
                    if seen { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(Circle().fill(.black.opacity(0.6))).padding(8).accessibilityLabel(tr("Watched")) }
                }
                .clipShape(.rect(cornerRadius: 12))
                .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(t.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.8)
                HStack(spacing: 12) {
                    ForEach([title.meta?.releaseInfo ?? t.releaseInfo, title.meta?.runtime, score].compactMap { $0 }.filter { !$0.isEmpty }, id: \.self) { Text($0) }
                }
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkMuted).padding(.top, 8)
                if !genres.isEmpty {
                    FlowLine(spacing: 8) { ForEach(genres, id: \.self) { pill($0) } }.padding(.top, 16).id("genres").transition(.opacity)
                }
                actions.padding(.top, 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let won = TitleAward.forCorner(title.awards)
            if width > 860, !won.isEmpty {
                AwardsCorner(awards: won, id: CardID(row: "awards", item: "awards"), nav: nav) {}.allowsHitTesting(false).transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: title.meta != nil)
    }

    private var width: CGFloat { sizes.available }

    /// The one score the Mac shows here.
    private var score: String? {
        let id = title.meta?.id ?? title.ref.id
        return headScores(id: id, listed: title.meta?.imdbRating ?? title.ref.imdbRating, anime: nil, omdbImdb: title.ratings?.imdb, rt: nil).imdb.map { "IMDb \($0)" }
    }

    @ViewBuilder private func pill(_ g: String) -> some View {
        let id = CardID(row: "genres", item: g)
        if opens(g) != nil {
            let open = { app.open(.list(.filter(.genre(id: opens(g) ?? 0, name: g), kind: kind)), from: nil) }
            let _ = nav.pressing(id, open)
            Button(GenreNames.shown(g), action: open).buttonStyle(PillButton(lit: nav.lit(id).on)).onHover { nav.hover(id, $0) }.id(id.key)
        } else {
            Text(GenreNames.shown(g)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 12).frame(height: 28).background(Theme.fillWell, in: .capsule)
        }
    }

    private var actions: some View {
        FlowLine(spacing: 12) {
            if let player {
                if !title.ref.isMovie {
                    ArtAction(id: CardID(row: "top", item: "episodes"), nav: nav, primary: true, title: tr("Episodes"), symbol: "play.fill") { player.show(AboutPage(.episodes, title: title)) }
                        .disabled(title.meta == nil)
                } else if !playing {
                    ArtAction(id: CardID(row: "top", item: "play"), nav: nav, primary: true, title: tr("Play"), symbol: "play.fill") { player.play(fromAbout: title.ref, nil) }
                }
            }
            ArtAction(id: CardID(row: "top", item: "details"), nav: nav, primary: player == nil, title: title.ref.isMovie ? tr("Full details") : tr("All episodes & details"), symbol: "arrow.up.forward", action: details)
            if let player {
                let queued = player.isQueued(title.ref)
                ArtAction(id: CardID(row: "top", item: "queue"), nav: nav, title: queued ? tr("Queued") : tr("Queue"), symbol: queued ? "checkmark" : "plus") {
                    player.toggleQueued(title.ref, runtime: title.meta?.runtime)
                }
                .contentTransition(.opacity)
            }
        }
        .id("top")
    }

    @ViewBuilder private var story: some View {
        let words = title.meta?.description ?? title.ref.description ?? ""
        if !words.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(words).font(Typeface.lead).lineSpacing(3).foregroundStyle(Theme.ink.opacity(0.82)).lineLimit(whole ? nil : 3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 760, alignment: .leading)
                if words.count > 330 { SheetMore(on: $whole) }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }
}

struct SheetMore: View {
    @Binding var on: Bool
    var body: some View {
        Button(on ? tr("Show less") : tr("Read more")) { withAnimation(Motion.open) { on.toggle() } }
            .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
    }
}

// MARK: A person

struct AboutPerson: View {
    let app: AppModel
    let session: BrowseSession
    let nav: CardNav
    let person: PersonModel
    let sizes: CardSizes
    @State private var whole = false

    var body: some View {
        let bio = person.bio.map(\.text).joined()
        VStack(alignment: .leading, spacing: 34) {
            HStack(alignment: .top, spacing: 24) {
                PersonPicture(name: person.ref.name, photo: person.page?.photo ?? person.ref.photo, width: 148, height: 222).clipShape(.rect(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                VStack(alignment: .leading, spacing: 8) {
                    Text(person.ref.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(person.facts).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    if !bio.isEmpty {
                        Text(bio).font(Typeface.lead).lineSpacing(3).foregroundStyle(Theme.ink.opacity(0.82)).lineLimit(whole ? nil : 5).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                        if bio.count > 420 { SheetMore(on: $whole) }
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.pageInset)
            switch person.state {
            case .loading: RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5).transition(.opacity)
            case .missing, .failed:
                Text(tr("No details available for this person.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset).transition(.opacity)
            case .ready:
                row("known", tr("Known For"), person.knownFor)
                ForEach(person.work, id: \.group) { g in row(g.group.rawValue, Words.current.text(g.group.title), g.credits) }
            }
        }
        .onAppear {
            nav.lines = { [person] in
                [.init(row: "known", items: person.knownFor.items.map(\.id))] + person.work.map { .init(row: $0.group.rawValue, items: $0.credits.items.map(\.id)) }
            }
        }
        .task { await person.load(session) }
    }

    @ViewBuilder private func row(_ id: String, _ title: String, _ c: PersonModel.Credits) -> some View {
        if !c.items.isEmpty { TitleRow(model: app, session: session, nav: nav, row: id, title: title, items: c.items, sizes: sizes, first: true, captions: c.roles).transition(.opacity) }
    }
}

// MARK: Search

private struct AboutSearch: View {
    let app: AppModel
    let session: BrowseSession
    let page: AboutPage
    @Bindable var search: SearchModel
    let sizes: CardSizes
    @State private var trending: [String: [TitleRef]] = [:]
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            PageSearchField(prompt: tr("Search movies, shows, people..."), text: $search.text, focus: $typing).padding(.horizontal, Theme.pageInset)
            if !search.asking {
                let films = trending["movie"] ?? [], shows = trending["tv"] ?? []
                if films.isEmpty, shows.isEmpty { note(tr("Find a movie, show, or person and jump straight to it without leaving the player.")) }
                if !films.isEmpty { TitleRow(model: app, session: session, nav: page.nav, row: "films", title: tr("Trending movies"), items: films, sizes: sizes, first: true).transition(.opacity) }
                if !shows.isEmpty { TitleRow(model: app, session: session, nav: page.nav, row: "shows", title: tr("Trending shows"), items: shows, sizes: sizes, first: true).transition(.opacity) }
            } else if search.waiting, search.groups.isEmpty {
                RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5).transition(.opacity).accessibilityLabel(tr("Searching"))
            } else if search.nothing {
                note(tr("No results found."))
            } else {
                ForEach(search.groups) { g in
                    TitleRow(model: app, session: session, nav: page.nav, row: g.id, title: g.title, items: g.items, sizes: sizes, first: true).transition(.opacity)
                }
                if !search.people.isEmpty {
                    VStack(alignment: .leading, spacing: CardSizes.headGap) {
                        RowHeading(title: tr("People"))
                        Strip(row: "people", items: search.people, nav: page.nav, cell: sizes.person, height: sizes.person + 10 + CardSizes.words, spacing: 20) { p, _ in app.open(.person(p), from: nil) } card: { p, _, lit in
                            PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit)
                        }
                    }
                    .id("people")
                    .transition(.opacity)
                }
            }
        }
        .onAppear { page.nav.lines = { [self] in lines } }
        .task {
            await claimKeys($typing)
        }
        .task {
            for kind in ["movie", "tv"] where trending[kind] == nil {
                guard let found = try? await session.browsing.trending(kind) else { continue }
                withAnimation(Motion.quick) { trending[kind] = found.map(TitleRef.init) }
            }
        }
    }

    private var lines: [CardNav.Line] {
        search.asking ? search.groups.map { .init(row: $0.id, items: $0.items.map(\.id)) } + [.init(row: "people", items: search.people.map(\.id))]
            : [.init(row: "films", items: (trending["movie"] ?? []).map(\.id)), .init(row: "shows", items: (trending["tv"] ?? []).map(\.id))]
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset).padding(.vertical, 20).transition(.opacity)
    }
}

// MARK: Rows of things to play

/// A picture, two lines and what can be done: an episode, a title in the queue, one to carry on with.
private struct AboutRow<Trailing: View>: View {
    let nav: CardNav
    let id: CardID
    var number: Int?
    let art: String?
    let name: String
    let line: String
    var progress = 0.0
    var dim = false
    var busy = false
    let play: () -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        let lit = nav.lit(id).on
        let _ = nav.pressing(id, play)
        HStack(spacing: 14) {
            Button(action: play) {
                HStack(spacing: 14) {
                    if let number { Text("\(number)").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(Theme.inkSubtle).frame(width: 20) }
                    ZStack {
                        RemoteImage(art, width: 112, height: 63).frame(width: 112, height: 63).background(.white.opacity(0.08))
                        Rectangle().fill(.black.opacity(lit || busy ? 0.4 : dim ? 0.3 : 0))
                        if busy { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white).opacity(lit ? 1 : 0) }
                    }
                    .overlay(alignment: .bottomLeading) { if progress > 0 { Rectangle().fill(.white).frame(width: 112 * progress, height: 3) } }
                    .frame(width: 112, height: 63)
                    .clipShape(.rect(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(line).font(Typeface.small).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(lit ? 0.09 : 0.04)))
        .onHover { nav.hover(id, $0) }
        .animation(Motion.quick, value: lit)
        .id(id.key)
    }
}

private struct QueueToggle: View {
    let model: PlayerModel
    let title: TitleRef
    let video: Video?
    var runtime: String?

    var body: some View {
        let on = model.isQueued(title, video)
        IconChip(icon: on ? "checkmark" : "plus", label: on ? tr("Remove from queue") : tr("Add to queue"), on: on) { model.toggleQueued(title, video, runtime: runtime) }
    }
}

private func place(_ v: Video) -> String { tr("S{s} E{e}", ["s": v.season, "e": v.episode]) }

private struct AboutQueue: View {
    let model: PlayerModel
    let app: AppModel
    let page: AboutPage

    var body: some View {
        let queue = model.queued
        VStack(alignment: .leading, spacing: 24) {
            if queue.isEmpty { empty.transition(.opacity) } else { full(queue).transition(.opacity) }
        }
        .padding(.horizontal, Theme.pageInset)
        .onAppear { page.nav.lines = { [self] in lines } }
    }

    private var next: [Video] { model.request.title.isMovie ? [] : WatchQueue.following(model.request.videoId, in: model.videos, limit: 8) }
    private var carryOn: [ContinueItem] { app.home.continueWatching.filter { $0.title.id != model.request.title.id } }

    private var lines: [CardNav.Line] {
        if !model.queued.isEmpty { return [.init(row: "queue", items: model.queued.map(\.id), columns: 1)] }
        return [.init(row: "next", items: next.map(\.id), columns: 1), .init(row: "carry", items: carryOn.map(\.id), columns: 1)]
    }

    @ViewBuilder private var empty: some View {
        Text(tr("Your queue is empty. Add movies or shows and they'll play back-to-back here."))
            .font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Theme.fillWell, in: .rect(cornerRadius: 14))
        let t = model.request.title
        if !next.isEmpty {
            section(tr("Up next from {name}", ["name": t.name])) {
                ForEach(next, id: \.id) { v in
                    AboutRow(nav: page.nav, id: CardID(row: "next", item: v.id), art: v.thumbnail ?? t.backdrop, name: v.label, line: place(v), busy: model.starting == v.id) { model.play(fromAbout: t, v) } trailing: {
                        QueueToggle(model: model, title: t, video: v)
                    }
                }
            }
        }
        if !carryOn.isEmpty {
            section(tr("Continue watching")) {
                ForEach(carryOn) { c in
                    let v = c.video, done = Int((c.progress * 100).rounded())
                    AboutRow(nav: page.nav, id: CardID(row: "carry", item: c.id), art: c.title.backdrop, name: c.title.name,
                             line: [v.map(place), done > 0 ? tr("{pct}% watched", ["pct": done]) : nil].compactMap { $0 }.joined(separator: " · "), progress: c.progress) { model.play(fromAbout: c) } trailing: {
                        QueueToggle(model: model, title: c.title, video: v)
                    }
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Typeface.heading).foregroundStyle(Theme.ink).padding(.bottom, 4)
            rows()
        }
    }

    @ViewBuilder private func full(_ queue: [WatchQueue.Item]) -> some View {
        let time = WatchQueue.length(queue)
        HStack(spacing: 10) {
            Text(time.isEmpty ? tr("{count} in queue", ["count": queue.count]) : tr("{count} in queue · {time}", ["count": queue.count, "time": time]))
                .font(Typeface.body).foregroundStyle(Theme.inkMuted).contentTransition(.numericText())
            Spacer()
            Button(tr("Sleep at end")) { model.perform(.sleepAtEnd) }.buttonStyle(PillButton(on: model.sleep != .off, large: true))
            Button(tr("Clear")) { model.tools.set { model.changeQueue { $0.clear() } } }.buttonStyle(PillButton(large: true))
        }
        VStack(spacing: 8) {
            ForEach(Array(queue.enumerated()), id: \.element.id) { i, item in
                AboutRow(nav: page.nav, id: CardID(row: "queue", item: item.id), number: i + 1, art: item.background ?? item.poster, name: item.name,
                         line: [item.video.map { "\(place($0)) · \($0.label)" }, item.minutes > 0 ? "\(item.minutes)m" : nil].compactMap { $0 }.joined(separator: " · "), busy: model.starting == item.id) {
                    model.play(fromAbout: item)
                } trailing: {
                    IconChip(icon: "xmark", label: tr("Remove from queue")) { model.tools.set { model.changeQueue { $0.remove(item.id) } } }
                }
                .help(tr("Drag to reorder"))
                .draggable(item.id)
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first, model.queued.contains(where: { $0.id == id }) else { return false }
                    model.tools.set { model.changeQueue { $0.move(id, onto: item.id) } }
                    return true
                }
                .transition(.opacity)
            }
        }
    }
}

extension ContinueItem {
    /// The episode it stopped at.
    var video: Video? {
        guard !title.isMovie, let season, let episode else { return nil }
        return Video(id: videoId, season: season, episode: episode)
    }
}

/// A show's episodes, to play or line up (episode-picker.tsx).
private struct AboutEpisodes: View {
    let model: PlayerModel
    let app: AppModel
    let page: AboutPage
    let title: TitleModel
    @State private var season: Int?

    var body: some View {
        let t = title.ref, now = t.id == model.request.title.id ? model.request.videoId : nil
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Text(t.name).font(Typeface.title).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer()
                if title.seasons.count > 1 {
                    SortMenu(options: title.seasons.map { ($0, $0 == 0 ? tr("Specials") : tr("Season {n}", ["n": $0])) }, value: Binding(get: { shown }, set: { n in withAnimation(Motion.quick) { season = n } }), symbol: nil)
                }
            }
            if episodes.isEmpty { Text(tr("No episodes found.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted) }
            LazyVStack(spacing: 8) {
                ForEach(episodes, id: \.id) { v in
                    let seen = title.watched.contains(v.id)
                    AboutRow(nav: page.nav, id: CardID(row: "episodes", item: v.id), number: v.episode, art: v.thumbnail ?? t.backdrop, name: v.label,
                             line: v.id == now ? tr("Now Playing") : ReleaseDay.coming(v.released) ?? (seen ? tr("Watched") : place(v)), dim: seen, busy: model.starting == v.id) { model.play(fromAbout: t, v) } trailing: {
                        QueueToggle(model: model, title: t, video: v)
                    }
                }
            }
            .id(shown)
            .transition(.opacity)
        }
        .padding(.horizontal, Theme.pageInset)
        .onAppear { page.nav.lines = { [self] in [.init(row: "episodes", items: episodes.map(\.id), columns: 1)] } }
    }

    private var shown: Int { season ?? (title.ref.id == model.request.title.id ? model.request.numbers?.season : nil) ?? title.season }
    private var episodes: [Video] { (title.meta?.videos ?? []).filter { $0.season == shown }.sorted { $0.episode < $1.episode } }
}

// MARK: The library and a genre

private struct AboutLibrary: View {
    let app: AppModel
    let session: BrowseSession
    let page: AboutPage
    let sizes: CardSizes
    @State private var tab = LibraryTab.saved
    @State private var home = HomeShelves()
    private var lists: ListsModel { session.lists }

    var body: some View {
        let parts = parts
        VStack(alignment: .leading, spacing: 26) {
            ScrollView(.horizontal) { PillPicker(tabs.map { ($0, $0.title) }, value: $tab).padding(.horizontal, Theme.pageInset) }.scrollIndicators(.never).followsPick()
            Group {
                if tab == .local {
                    LocalTab(model: app, session: session, nav: page.nav, shelves: home, sizes: sizes)
                } else if waiting {
                    RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5).accessibilityLabel(tr("Loading your library…"))
                } else if parts.isEmpty {
                    PageNote(symbol: "books.vertical", title: tr("Nothing here yet."), text: "")
                } else {
                    VStack(alignment: .leading, spacing: 34) {
                        ForEach(parts, id: \.id) { p in
                            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                                if !p.name.isEmpty { RowHeading(title: p.name) }
                                TitleGridView(model: app, session: session, nav: page.nav, row: p.id, items: p.items, sizes: sizes)
                            }
                        }
                    }
                }
            }
            .id(tab)
            .transition(.opacity)
        }
        .animation(Motion.quick, value: tab)
        .onAppear {
            page.nav.lines = { [self] in tab == .local ? home.lines[.local]?() ?? [] : self.parts.map { .init(row: $0.id, items: $0.items.map(\.id), columns: page.shape.columns) } }
        }
        .task { await session.loadLibrary() }
        .task { await lists.connect() }
        .task(id: tab) { page.nav.set(nil); await lists.load(tab) }
    }

    /// Files and clouds outside the profile's lists have pages of their own.
    private var tabs: [LibraryTab] { LibraryTab.order.filter { ![.servers, .torbox, .groups, .publicMeta, .letterboxd].contains($0) && ($0.tracker.map(lists.connected.contains) ?? true) } }

    private var waiting: Bool {
        if tab == .saved || tab == .history { return session.libraryState == .loading }
        return tab.tracker != nil && lists.phase(tab) == .loading
    }

    private struct Part { var id: String; var name: String; var items: [TitleRef] }

    private var parts: [Part] {
        func refs(_ e: [LibraryEntry]) -> [TitleRef] { e.map { TitleRef($0.item) } }
        let all: [Part] = switch tab {
        case .saved: [Part(id: "saved", name: "", items: refs(session.library.saved))]
        case .history: [Part(id: "history", name: "", items: refs(session.library.history))]
        case .trakt: [Part(id: "watchlist", name: tr("Trakt watchlist"), items: refs(lists.watchlist)), Part(id: "watched", name: tr("Trakt history"), items: refs(lists.history))]
        case .simkl:
            [(tr("Movies"), lists.simkl.movies), (tr("TV Shows"), lists.simkl.shows), (tr("Anime"), lists.simkl.anime)].map { Part(id: $0.0, name: $0.0, items: $0.1.map { TitleRef($0.meta) }) }
        case .mal, .aniList: (tab.tracker.flatMap { lists.anime[$0] } ?? []).map { l in Part(id: l.id, name: AnimeLists.word(l.name), items: l.items.map { TitleRef($0.meta) }) }
        case .local, .servers, .torbox, .groups, .publicMeta, .letterboxd: []
        }
        return all.filter { !$0.items.isEmpty }
    }
}

/// A genre's films or shows, and what they can be narrowed to (genre-panel.tsx, genre-toolbar.tsx).
private struct AboutGenre: View {
    let app: AppModel
    let session: BrowseSession
    let page: AboutPage
    let sizes: CardSizes
    @State private var name: String
    @State private var kind: String
    @State private var filters = GenreFilters()
    @State private var grid: GridModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(app: AppModel, session: BrowseSession, page: AboutPage, sizes: CardSizes) {
        self.app = app; self.session = session; self.page = page; self.sizes = sizes
        let kind = page.genre?.kind ?? "movie"
        _kind = State(initialValue: kind)
        // The title's own word for it may be the other kind's, or TMDB's.
        _name = State(initialValue: Genres.name(page.genre?.name ?? "Drama", as: kind))
    }

    private struct Asked: Hashable { var name: String, kind: String, filters: GenreFilters }

    private var genres: [String] { (kind == "movie" ? Genres.movie : Genres.tv).map(\.name) }
    private var id: Int { (kind == "movie" ? Genres.movieId(name) : Genres.tvId(name)) ?? 18 }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Text(GenreNames.shown(name)).font(Typeface.title).foregroundStyle(Theme.ink).lineLimit(1).contentTransition(.opacity)
                    Spacer(minLength: 0)
                    PillPicker([("movie", tr("Movies")), ("tv", tr("Shows"))], value: Binding(get: { kind }, set: { k in withAnimation(Motion.quick) { name = Genres.name(name, as: k); kind = k } }))
                }
                FlowLine(spacing: 8) {
                    ForEach(genres, id: \.self) { g in
                        let card = CardID(row: "genres", item: g)
                        Button(GenreNames.shown(g)) { pick(g) }
                            .buttonStyle(PillButton(on: g == name, lit: page.nav.lit(card).on))
                            .accessibilityAddTraits(g == name ? .isSelected : [])
                            .onHover { page.nav.hover(card, $0) }
                            .id(card.key)
                            .transition(.opacity)
                    }
                }
                .id("genres")
                if session.hasKey { narrowing.padding(.top, 2) }
            }
            .padding(.horizontal, Theme.pageInset)
            if let grid {
                Group {
                    if let why = grid.failure, grid.items.isEmpty { FailureNote(why: why, model: app, retry: grid.more) } else if grid.done, grid.items.isEmpty {
                        Text(tr("No titles match these filters.")).font(Typeface.lead).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
                    } else {
                        TitleGridView(model: app, session: session, nav: page.nav, row: "grid", items: grid.items, sizes: sizes, loading: !grid.done, more: grid.more)
                    }
                }
                .id(ObjectIdentifier(grid))
                .transition(.opacity)
            }
        }
        .onAppear {
            page.nav.lines = { [self] in [.init(row: "genres", items: genres), .init(row: "grid", items: grid?.items.map(\.id) ?? [], columns: page.shape.columns)] }
            for g in Genres.movie + Genres.tv { page.nav.pressing(CardID(row: "genres", item: g.name)) { pick(g.name) } }
        }
        .onChange(of: Asked(name: name, kind: kind, filters: filters), initial: true) {
            let next = GridModel(session.browsing.grid(genre: id, name: name, kind: kind, filters: filters) { await session.listedScore($0) })
            next.more()
            withAnimation(Motion.quick) { grid = next }
        }
        .task(id: "\(kind)\(id)") { await pictures() }
    }

    private func pick(_ g: String) { withAnimation(Motion.quick) { name = g } }

    private var narrowing: some View {
        FlowLine(spacing: 8) {
            Label(tr("Refine"), systemImage: "slider.horizontal.3").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).frame(height: 34).padding(.trailing, 4)
            FilterMenu(title: tr("From"), none: tr("Any year"), options: years, value: $filters.from)
            FilterMenu(title: tr("To"), none: tr("Any year"), options: years, value: $filters.to)
            FilterMenu(title: tr("Rating"), none: tr("Any"), options: GenreFilters.ratings.map { ($0, "\($0.formatted(Self.number))+") }, value: $filters.rating)
            FilterMenu(title: tr("Votes"), none: tr("Any"), options: GenreFilters.votes.map { ($0, "\($0.formatted(.number.locale(Self.locale)))+") }, value: $filters.votes)
            FilterMenu(title: tr("Language"), none: tr("Any language"), options: languages, value: $filters.language)
            FilterMenu(title: tr("Country"), none: tr("Any country"), options: CalendarChoices.countries.map { ($0.id, TileList.countryName($0.id, $0.name)) }, value: $filters.country)
            FilterMenu(title: tr("Sort"), none: tr("Recommended"), options: GenreFilters.Order.allCases.map { ($0, Words.current.text($0.label)) }, value: $filters.order)
            if filters.active {
                Button { withAnimation(Motion.quick) { filters = GenreFilters() } } label: { Label(tr("Clear"), systemImage: "xmark").frame(height: 34) }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).padding(.horizontal, 6).transition(.opacity)
            }
        }
        .animation(Motion.quick, value: filters)
    }

    private static var locale: Locale { Locale(identifier: Words.current.language) }
    private static var number: FloatingPointFormatStyle<Double> { .number.locale(locale) }

    private var years: [(Int, String)] { stride(from: session.browsing.clock.wall().year, through: 1950, by: -1).map { ($0, String($0)) } }

    private var languages: [(String, String)] {
        GenreFilters.languages.map { c in (c, Self.locale.localizedString(forLanguageCode: c).map { $0.prefix(1).uppercased(with: Self.locale) + $0.dropFirst() } ?? c) }
    }

    /// Six of its best known titles' pictures, each for seven seconds.
    private func pictures() async {
        let known = try? await session.browsing.tmdb.discover(kind, ["with_genres": String(id), "sort_by": "popularity.desc", "vote_count.gte": "150"])
        let art = (known ?? []).compactMap(\.meta.background).prefix(6)
        guard !art.isEmpty, !Task.isCancelled else { return }
        var at = 0
        while !Task.isCancelled {
            withAnimation(.easeOut(duration: 1.3)) { page.art = art[at % art.count] }
            guard art.count > 1, !reduceMotion else { return }
            at += 1
            try? await Task.sleep(for: .seconds(7))
        }
    }
}

/// One thing to narrow a list by: what it is about, and what is chosen.
private struct FilterMenu<Value: Hashable>: View {
    let title: String
    let none: String
    let options: [(Value, String)]
    @Binding var value: Value?

    var body: some View {
        let chosen = options.first { $0.0 == value }?.1
        PanelMenu {
            PanelChoice(none, on: value == nil) { value = nil }
            PanelRule()
            ForEach(options, id: \.0) { o in PanelChoice(o.1, on: value == o.0) { value = o.0 } }
        } label: { MenuPill(text: chosen.map { "\(title) \($0)" } ?? title, on: chosen != nil) }
            .buttonStyle(.plain).fixedSize()
            .accessibilityLabel(title).accessibilityValue(chosen ?? none)
    }
}
