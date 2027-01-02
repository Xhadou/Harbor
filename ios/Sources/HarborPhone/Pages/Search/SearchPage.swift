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
    @Bindable var search: SearchModel
    @State private var scope = SearchScope.all
    /// Of the trending row, before anything is typed.
    @State private var resting = SearchScope.all
    @State private var trending = SearchTrending.Lists()
    @State private var sagas = SagaFinds()
    @State private var pictures: KindPictures?
    @State private var way = Way.shared
    @FocusState private var writes: Bool
    /// Written into, or holding words. Kept beside the focus so that the page can move to it, which the focus by itself doesn't.
    @State private var open = false
    @Environment(AppModel.self) private var app

    private var scopes: [SearchScope] { SearchScope.offered(Set(app.places), kid: session.isKid, people: session.hasKey) }

    /// Who looks, with what key, and what is locked or hidden: what was fetched under other rules isn't shown.
    private var rules: String { KindPictures.rules(session, app.heldTitles) }

    private var list: SearchList {
        let q = search.text.trimmingCharacters(in: .whitespaces)
        let places = Set(app.places)
        let own = q.isEmpty || !places.contains(.collections) ? [] : session.mine.filter { $0.name.localizedStandardContains(q) }
        return SearchList(SearchFound(person: search.person, top: search.top, people: search.people, groups: search.groups, sagas: places.contains(.collections) ? sagas.found : [], own: own),
                          scope: scopes.contains(scope) ? scope : .all, locked: app.heldPlaces)
    }

    var body: some View {
        let list = list, asking = search.asking
        let lists = trending.under(rules)
        let top = SearchTrending.mix(movies: lists.movies, shows: lists.shows, scope: resting.within(scopes), locked: app.heldPlaces)
        let offered = open ? scopes : SearchTrending.pills(scopes, movies: lists.movies, shows: lists.shows, locked: app.heldPlaces)
        ScrollViewReader { reader in
            List {
                if search.links.link != nil { LinkCard(desk: search.links).plainLine().transition(.opacity) }
                else if asking { found(list) }
                else { SearchStart(session: session, search: search, trending: top, pictures: pictures?.rules == rules ? pictures : nil) }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 1).scrollDismissesKeyboard(.immediately)
            .background {
                Theme.canvas.overlay(alignment: .top) { SearchGlow(colour: app.active?.color).opacity(open ? 0 : 1) }.ignoresSafeArea()
            }
            .overlay { if asking, search.links.link == nil, list.isEmpty { empty.transition(.opacity) } }
            .animation(Motion.quick, value: list).animation(Motion.quick, value: scope)
            .animation(Motion.quick, value: top)
            .navigationTitle(tr("Search")).toolbarTitleDisplayMode(.inlineLarge)
            // The title row is the page's own: the system's bar comes and goes on its own time, across the field.
            .toolbarVisibility(.hidden, for: .navigationBar)
            .safeAreaBar(edge: .top, spacing: 0) { head(top, offered: offered) }
            .onChange(of: writes || !search.text.isEmpty, initial: true) { was, now in
                // Come back to with words in it, it is simply open.
                if was == now { open = now } else { withAnimation(Motion.open) { open = now } }
            }
            .onChange(of: way.wantsKeys, initial: true) {
                guard way.wantsKeys else { return }
                way.wantsKeys = false
                // Whoever is about to type begins at the top: the last searches are there.
                if !asking { reader.scrollTo(SearchStart.top, anchor: .top) }
                writes = true
            }
            .onChange(of: search.asking) { _, on in if !on { scope = .all } }
            .task(id: app.heldTitles) {
                let held = app.heldTitles
                if pictures?.rules != KindPictures.rules(session, held) { pictures = KindPictures(session, held) }
            }
            .task(id: search.text) { await sagas.look(search.text, session) }
            .task(id: TrendingAsked(rules: rules, on: Reach.shared.on)) { await look() }
            .onChange(of: scopes) { _, now in scope = scope.within(now); resting = resting.within(now) }
            .sensoryFeedback(.selection, trigger: scope)
        }
    }

    private func head(_ top: [TitleRef], offered: [SearchScope]) -> some View {
        VStack(spacing: 10) {
            // While it is written the field has the top of the page to itself.
            // Gone before the field has reached its place, and back once the field has left it.
            if !open { SearchHead().transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.18).delay(0.16)), removal: .opacity.animation(.easeOut(duration: 0.09)))) }
            SearchField(text: $search.text, writes: $writes, prompt: prompt(top), done: remember, open: open)
            if !offered.isEmpty { ScopePills(scopes: offered, on: open ? $scope : $resting) }
        }
        .padding(.bottom, 8)
    }

    private func remember() { if app.keepsSearches { search.remember() } }

    private struct TrendingAsked: Equatable { let rules: String, on: Bool }

    /// TMDB's list isn't filtered by age: a child gets none.
    private func look() async {
        guard !session.isKid, session.hasKey else { trending = .init(); return }
        let asked = rules, from = session.browsing(app.heldTitles)
        async let movies = try? from.trending("movie")
        async let shows = try? from.trending("tv")
        let got = await (movies: (movies ?? []).map(TitleRef.init), shows: (shows ?? []).map(TitleRef.init))
        if !Task.isCancelled { trending = trending.taking(movies: got.movies, shows: got.shows, under: asked) }
    }

    private func prompt(_ top: [TitleRef]) -> String {
        if session.isKid { return tr("Search movies, shows…") }
        return top.first.map { tr("Search “{title}”", ["title": $0.name]) } ?? tr("Search movies, shows, people...")
    }

    @ViewBuilder private func found(_ list: SearchList) -> some View {
        if let i = search.intent, scope == .all, !app.heldPlaces.leaves([i.kind]).isEmpty {
            Button { remember(); Way.shared.open(.list(.filter(i.filter, kind: i.kind)), from: nil) } label: { GoLine(symbol: "square.grid.2x2", title: SearchWords.intent(i)) }.buttonStyle(.plain).plainLine()
        }
        if !Reach.shared.on, !list.isEmpty { QuietLine(symbol: "wifi.slash", words: tr("You're offline")).plainLine(14, 0) }
        else if search.tmdbDown, !list.isEmpty { QuietLine(symbol: "exclamationmark.circle", words: tr("TMDB didn't answer, so this may not be everything.")).plainLine(14, 0) }
        // The headings are lines, not a section's: one held at the top when it goes is still counted there by iOS, whose
        // blur under the bar then reaches down the page to where it was.
        if let best = list.best {
            ListHead(tr("Best match")).padding(.top, 22).plainLine(14, 8)
            BestMatch(item: best, opens: remember).plainLine(2, 10)
        }
        ForEach(list.parts) { p in
            if scope == .all {
                ListHead(title: p.name ?? p.scope?.name ?? "") {
                    if p.more, let s = p.scope, scopes.contains(s) { Button(tr("See all")) { withAnimation(Motion.open) { scope = s } }.frame(minHeight: 44).buttonStyle(.plain) }
                }
                .padding(.top, 22).plainLine(14, 8)
            }
            ForEach(p.items) { i in ItemRow(item: i, row: "search \(p.id)", opens: remember).plainLine(scope != .all && i.id == p.items.first?.id ? 14 : 6) }
        }
        if search.waiting, list.isEmpty { ForEach(0..<7, id: \.self) { _ in LineWaiting() }.plainLine().transition(.opacity) }
    }

    @ViewBuilder private var empty: some View {
        if !Reach.shared.on { Failed(why: .unreachable) { search.retry() } }
        else if search.waiting { EmptyView() }
        else if search.tmdbDown { Nothing(symbol: "wifi.exclamationmark", title: tr("Nothing found for \"{q}\"", ["q": search.query]), text: tr("TMDB didn't answer, so this may not be everything."), action: tr("Try again")) { search.retry() } }
        else if session.isKid, !session.hasKey { Nothing(symbol: "key", title: tr("A TMDB key is needed"), text: tr("Without one, ages aren't known and nothing can be shown here. A parent can add it in Settings, on their own profile.")) }
        else if search.nothing || !search.query.isEmpty {
            if scope == .all { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": search.text]), text: tr("Check the spelling, or try fewer words.")) }
            else { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": search.text]), text: scope.name, action: tr("Search everything")) { withAnimation(Motion.open) { scope = .all } } }
        }
    }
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
        case .title(let t): TitleRow(title: t, row: row, line: TitleLine.joined([LineWords.of(t), app.browse?.isWatched(t) == true ? tr("Watched") : nil]), opens: opens) { EmptyView() }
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
