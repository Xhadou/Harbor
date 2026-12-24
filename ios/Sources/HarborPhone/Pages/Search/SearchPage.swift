import HarborKit
import SwiftUI

/// Films, shows, people and collections by name; before anything is typed, where to begin.
struct SearchPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let b = app.browse { SearchView(session: b, search: b.search).id(ObjectIdentifier(b)) } else { WaitingPage() }
    }
}

private struct SearchView: View {
    let session: BrowseSession
    /// It keeps the words while the profile is in use, so whoever comes back from a title finds them.
    let search: SearchModel
    @State private var sagas = SagaFinds()
    @State private var way = Way.shared
    @Environment(AppModel.self) private var app

    private var scopes: [SearchScope] { app.scopes }
    private var scope: SearchScope {
        get { way.scope }
        nonmutating set { way.scope = newValue }
    }

    private var list: SearchList {
        let q = search.text.trimmingCharacters(in: .whitespaces)
        let places = Set(app.places)
        let own = q.isEmpty || !places.contains(.collections) ? [] : session.mine.filter { $0.name.localizedStandardContains(q) }
        return SearchList(SearchFound(person: search.person, top: search.top, people: search.people, groups: search.groups, sagas: places.contains(.collections) ? sagas.found : [], own: own),
                          scope: scopes.contains(scope) ? scope : .all, locked: app.heldPlaces)
    }

    var body: some View {
        let list = list, asking = search.asking
        List {
            if search.links.link != nil { LinkCard(desk: search.links).plainLine().transition(.opacity) }
            else if asking { found(list) }
            else { SearchStart(session: session, search: search) }
        }
        .pageList().scrollDismissesKeyboard(.immediately)
        .overlay { if asking, search.links.link == nil, list.isEmpty { empty.transition(.opacity) } }
        .animation(Motion.quick, value: list).animation(Motion.quick, value: scope)
        .navigationTitle(tr("Search")).navigationBarTitleDisplayMode(.large)
        .onChange(of: search.asking) { _, on in if !on { scope = .all } }
        .task(id: search.text) { await sagas.look(search.text, session) }
        .sensoryFeedback(.selection, trigger: scope)
    }

    private func remember() { app.rememberSearch() }

    @ViewBuilder private func found(_ list: SearchList) -> some View {
        if let i = search.intent, scope == .all, !app.heldPlaces.contains(i.kind == "movie" ? .movies : .shows) {
            Button { remember(); Way.shared.open(.list(.filter(i.filter, kind: i.kind)), from: nil) } label: { GoLine(symbol: "square.grid.2x2", title: SearchWords.intent(i)) }.buttonStyle(.plain).plainLine()
        }
        if !Reach.shared.on, !list.isEmpty { QuietLine(symbol: "wifi.slash", words: tr("You're offline")).plainLine() }
        else if search.tmdbDown, !list.isEmpty { QuietLine(symbol: "exclamationmark.circle", words: tr("TMDB didn't answer, so this may not be everything.")).plainLine() }
        if let best = list.best {
            Section { BestMatch(item: best, opens: remember).plainLine(2, 10) } header: { ListHead(tr("Best match")) }
        }
        ForEach(list.parts) { p in
            Section { ForEach(p.items) { ItemRow(item: $0, row: "search \(p.id)", opens: remember).plainLine() } } header: {
                if scope == .all {
                    ListHead(title: p.name ?? p.scope?.name ?? "") {
                        if p.more, let s = p.scope, scopes.contains(s) { Button(tr("See all")) { withAnimation(Motion.open) { scope = s } }.frame(minHeight: 44).buttonStyle(.plain) }
                    }
                }
            }
        }
        if search.waiting, list.isEmpty { ForEach(0..<7, id: \.self) { _ in LineWaiting() }.plainLine().transition(.opacity) }
    }

    @ViewBuilder private var empty: some View {
        if !Reach.shared.on { Failed(why: .unreachable) { search.retry() } }
        else if search.waiting { EmptyView() }
        else if search.tmdbDown { Nothing(symbol: "wifi.exclamationmark", title: tr("Nothing found for \"{q}\"", ["q": search.query]), text: tr("TMDB didn't answer, so this may not be everything."), action: tr("Try again")) { search.retry() } }
        else if search.nothing || !search.query.isEmpty {
            if scope == .all { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": search.text]), text: tr("Check the spelling, or try fewer words.")) }
            else { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": search.text]), text: scope.name, action: tr("Search everything")) { withAnimation(Motion.open) { scope = .all } } }
        }
    }
}

/// The field of the search tab. Over the tabs, not inside its page: there iOS puts it at the thumb, in the tab bar's place.
struct SearchField: ViewModifier {
    let app: AppModel
    @State private var way = Way.shared

    init(app: AppModel) {
        self.app = app
        // Each scope as wide as its word: five equal ones cut "Collections" short.
        UISegmentedControl.appearance().apportionsSegmentWidthsByContent = true
    }

    func body(content: Content) -> some View {
        content
            .searchable(text: Binding { app.browse?.search.text ?? "" } set: { app.browse?.search.text = $0 }, prompt: app.browse?.isKid == true ? tr("Search movies, shows…") : tr("Search movies, shows, people..."))
            .searchScopes($way.scope, activation: .onTextEntry) { ForEach(app.scopes) { Text($0.name).tag($0) } }
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .onSubmit(of: .search) { app.rememberSearch() }
    }
}

extension AppModel {
    var scopes: [SearchScope] { SearchScope.offered(Set(places), kid: browse?.isKid == true, people: browse?.hasKey == true) }
    func rememberSearch() { if keepsSearches { browse?.search.remember() } }
}

enum SearchWords {
    /// "Movies from 1994", "All Comedy movies".
    @MainActor static func intent(_ i: SearchIntent) -> String {
        switch i.filter {
        case .year(let y): tr("Movies from {year}", ["year": y])
        case .genre(_, let n): i.kind == "movie" ? tr("All {name} movies", ["name": GenreNames.shown(n)]) : tr("All {name} shows", ["name": GenreNames.shown(n)])
        default: i.label
        }
    }
}

/// A line that leads to a page: a symbol, words, and the way on.
struct GoLine: View {
    let symbol: String
    let title: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.body).foregroundStyle(Theme.inkMuted).frame(minWidth: 26)
            Text(verbatim: title).font(.body).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle)
        }
        .frame(minHeight: 44).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// Before anything is typed: what was looked for last, and the genres.
private struct SearchStart: View {
    let session: BrowseSession
    let search: SearchModel
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    /// Animation is Anime's too, and goes with it.
    private var genres: [TileList.Tile] {
        guard session.hasKey, !session.isKid, !app.heldPlaces.contains(.movies) else { return [] }
        return TileList.genres.filter { $0.id != "Animation" || app.places.contains(.anime) }
    }

    var body: some View {
        if !search.recent.isEmpty {
            Section {
                ForEach(search.recent, id: \.self) { q in
                    Button { search.text = q } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "clock").foregroundStyle(Theme.inkSubtle).frame(minWidth: 26)
                            Text(verbatim: q).foregroundStyle(Theme.ink).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .font(.body).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain).plainLine(0, 0)
                    .swipeActions { Button(tr("Remove"), systemImage: "trash", role: .destructive) { search.forget(q) }.tint(.red) }
                }
            } header: {
                ListHead(title: tr("Recent searches")) { Button(tr("Clear")) { search.forget(nil) }.frame(minHeight: 44).buttonStyle(.plain) }
            }
        }
        if !genres.isEmpty {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: size.isAccessibilitySize ? 1 : 2), spacing: Theme.gap) {
                    ForEach(genres) { t in
                        let from = "genres|\(t.id)"
                        Button { Way.shared.open(.list(.filter(t.filter, kind: t.kind)), from: from) } label: { NameTile(name: t.name, art: session.tiles.known(t.id), source: from) }
                            .buttonStyle(.sinks).task { await session.tiles.ask(t) }
                    }
                }
                .plainLine(4, 24)
            } header: { ListHead(tr("Try a genre")) }
        } else if search.recent.isEmpty {
            hint.frame(maxWidth: .infinity).frame(minHeight: 380).plainLine()
        }
    }

    @ViewBuilder private var hint: some View {
        if session.isKid { Nothing(symbol: "magnifyingglass", title: tr("What would you like to watch?")) }
        else if session.hasKey { Nothing(symbol: "magnifyingglass", title: tr("Search movies, shows, people...")) }
        else { Nothing(symbol: "magnifyingglass", title: tr("Search any show or movie"), text: tr("With a TMDB key, search also finds people, genres and titles your addons don't list."), action: app.canOpenSettings ? tr("Open Settings") : nil) { app.openSettings(page: "advanced", tab: "metadata") } }
    }
}

/// The first of what was found, as wide as the page.
private struct BestMatch: View {
    let item: SearchList.Item
    let opens: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        if case .title(let t) = item {
            let from = "best|\(t.id)"
            Button { opens(); Way.shared.open(t, from: from) } label: {
                WideCard(url: Portraits.shared.wide(t, app.browse), or: t.backdrop, logo: TitleMark(t, width: (page - Theme.inset * 2) * 0.6, height: 84, font: .title.bold(), side: .center), width: page - Theme.inset * 2, source: from) {
                    Text(verbatim: TitleLine.joined([LineWords.of(t), app.browse?.isWatched(t) == true ? tr("Watched") : nil])).font(.footnote.weight(.semibold))
                }
            }
            .buttonStyle(.sinks).contextMenu { TitleMenu(title: t) }.seeksArt(of: t).accessibilityLabel(t.name).accessibilityValue(LineWords.of(t))
        } else { ItemRow(item: item, row: "best", opens: opens) }
    }
}

/// One thing found, whatever it is.
private struct ItemRow: View {
    let item: SearchList.Item
    let row: String
    let opens: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        switch item {
        case .title(let t): TitleRow(title: t, row: row, line: TitleLine.joined([LineWords.of(t), app.browse?.isWatched(t) == true ? tr("Watched") : nil]), opens: opens)
        case .person(let p): person(p)
        case .saga(let s): SagaRow(saga: s, row: row, opens: opens)
        case .own(let c): OwnRow(collection: c, row: row, opens: opens)
        }
    }

    private func person(_ p: PersonRef) -> some View {
        let from = "\(row)|\(p.id)"
        return Button { opens(); Way.shared.open(.person(p), from: from) } label: {
            LineLook(name: p.name, line: p.note ?? "") { PortraitArt(name: p.name, photo: p.photo, width: LineSize.picture).modifier(Grows(from: from)) } under: {}
        }
        .buttonStyle(.plain)
    }
}

/// Where in a page's tree the namespace isn't at hand.
struct Grows: ViewModifier {
    let from: String
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View { content.growsPage(from, zoom) }
}

/// A film series in a list, with its own poster and how many films it has.
struct SagaRow: View {
    let saga: Saga
    let row: String
    var opens: () -> Void = {}
    @Environment(AppModel.self) private var app
    @State private var facts: SagasModel.Facts?

    var body: some View {
        let from = "\(row)|\(saga.id)"
        Button { opens(); Way.shared.open(.saga(saga), from: from) } label: {
            LineLook(name: saga.name, line: (facts?.count ?? saga.count).map { tr("{count} films", ["count": $0]) } ?? tr("Film series")) {
                Art(url: facts?.poster, or: saga.backdrop, side: LineSize.picture * 1.5).frame(width: LineSize.picture, height: LineSize.picture * 1.5).clipShape(.rect(cornerRadius: 8)).growsPageHere(from)
            } under: {}
        }
        .buttonStyle(.plain).task(id: saga.id) { facts = await app.browse?.sagas.ask(saga, poster: true) }
    }
}

/// A collection of the profile's own in a list.
struct OwnRow: View {
    let collection: TitleCollection
    let row: String
    var opens: () -> Void = {}

    var body: some View {
        let from = "\(row)|\(collection.id)"
        Button { opens(); Way.shared.open(.collection(collection.id), from: from) } label: {
            LineLook(name: collection.name, line: titleCount(collection.titles.count)) {
                Art(url: collection.coverImage ?? collection.items.first?.poster, or: collection.cover, side: LineSize.picture * 1.5).frame(width: LineSize.picture, height: LineSize.picture * 1.5).clipShape(.rect(cornerRadius: 8)).growsPageHere(from)
            } under: {}
        }
        .buttonStyle(.plain)
    }
}

extension View { func growsPageHere(_ from: String) -> some View { modifier(Grows(from: from)) } }
