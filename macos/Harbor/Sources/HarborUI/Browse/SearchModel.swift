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
    /// The person whose name was typed.
    private(set) var person: PersonRef?
    private(set) var series: [SeriesHit] = []
    private(set) var addons: [DirectoryAddon] = []
    private(set) var character: CharacterHit?
    /// What is looked at closer, the last on top.
    private(set) var panes: [SearchPane] = []
    /// Finds more than titles, people and fixtures. The one over the player doesn't.
    @ObservationIgnored private let whole: Bool
    @ObservationIgnored private(set) lazy var links = LinkDesk(session)
    /// The session has this model, not the other way round, and a page may outlast it: nothing is asked once it is gone.
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private let search: TitleSearch
    @ObservationIgnored private let kept: RecentSearches
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var began = Date.distantPast
    @ObservationIgnored private var last: TitleSearch.Shown?
    @ObservationIgnored private var letGo: Task<Void, Never>?
    @ObservationIgnored private var sent: Task<Void, Never>?
    @ObservationIgnored private var fixtures: Task<Void, Never>?
    @ObservationIgnored private var more: [Task<Void, Never>] = []
    /// It has closed, and keeps what it shows until it is out of sight.
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// What is being opened is wanted as a page of its own.
    @ObservationIgnored private var passing = false
    @ObservationIgnored var findEvents: ((String) async -> [SportsHit])?

    init(_ session: BrowseSession, whole: Bool = false) {
        self.session = session
        self.whole = whole && !session.isKid
        search = TitleSearch(browsing: session.browsing, addons: session.descriptors, tmdbFirst: session.settings?["searchTmdbTopMatch"]?.text != "false", children: session.app.childrenSearch)
        kept = RecentSearches(session.store, profile: session.profile.syncId)
        recent = kept.list
        listening = Task { [weak self, search] in
            for await s in await search.updates() { guard let self else { return }; self.take(s) }
        }
    }

    /// The addons have come. What was typed is asked of them too.
    func use(_ addons: [JSON.Object]) { Task { [search] in await search.use(addons) } }

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    private func typed() {
        if leaving != nil {
            if isEmpty { return }
            gone()
        }
        let link = whole ? PastedLink(text) : nil
        if !panes.isEmpty { withAnimation(Motion.quick) { panes = [] } }
        if whole, link != links.link { withAnimation(Motion.quick) { links.take(link); if link != nil { clear(); asking = true } } }
        if isEmpty { withAnimation(Motion.quick) { clear() } } else if link == nil, !waiting { withAnimation(Motion.quick) { asking = true; waiting = true } }
        ask(link == nil ? text : "")
    }

    private func ask(_ text: String) {
        let isEmpty = text.trimmingCharacters(in: .whitespaces).isEmpty
        began = Date()
        guard let session else { return }
        session.ai.typed(text)
        let before = sent
        // In the order they were typed.
        sent = Task { [search] in await before?.value; await search.type(text) }
        tuning?.cancel()
        tuning = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil, let self else { return }
            let found = isEmpty ? [] : await live?.search(text) ?? []
            if !Task.isCancelled, found != channels { withAnimation(Motion.quick) { channels = found } }
        }
        fixtures?.cancel()
        more.forEach { $0.cancel() }
        more = isEmpty || !whole ? [] : [after(350, text, { [tvdb = session.tvdb] in await tvdb.series(named: $0) }) { $0.series = $1 },
                                         after(180, text, { [browsing = session.browsing] in await browsing.character($0) }) { $0.character = $1 }]
        guard !isEmpty, let findEvents else { return }
        fixtures = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(450))) != nil else { return }
            let found = await findEvents(text)
            guard !Task.isCancelled, let self, self.text == text else { return }
            withAnimation(Motion.quick) { self.events = found; if self.kind == .sports, found.isEmpty { self.kind = .all } }
        }
    }

    private func after<T: Sendable>(_ ms: Int, _ text: String, _ find: @escaping @Sendable (String) async -> T, _ keep: @escaping @MainActor (SearchModel, T) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(ms))) != nil else { return }
            let found = await find(text)
            guard !Task.isCancelled, let self, self.text == text else { return }
            withAnimation(Motion.quick) { keep(self, found) }
        }
    }

    // MARK: One thing looked at after another

    func show(_ kind: SearchPane.Kind) {
        remember()
        session?.app.searching = false
        withAnimation(Motion.open) { panes.append(SearchPane(kind)) }
    }

    /// Back to what was there before. False: nothing is looked at closer.
    @discardableResult func stepBack() -> Bool {
        guard !panes.isEmpty, leaving == nil else { return false }
        withAnimation(Motion.close) { _ = panes.removeLast() }
        return true
    }

    /// Escape goes one step back, and in the field takes the words away before it closes the search.
    func escape(_ model: AppModel, field: Bool = false) {
        if leaving == nil {
            if stepBack() || links.stepBack() { return }
            if field, !text.isEmpty { text = ""; return }
        }
        close(model)
    }

    func close(_ model: AppModel) {
        model.searching = false
        guard case .search = model.pages.last?.page else { return }
        remember()
        leave()
        model.back()
    }

    /// Titles and people opened from what is looked at are looked at here as well.
    func takes(_ page: Page) -> Bool {
        guard !passing, let p = panes.last, p.explores else { return false }
        switch page {
        case .title(let t): show(.title(TitleModel(ref: t)))
        case .person(let p): show(.person(PersonModel(p)))
        default: return false
        }
        return true
    }

    func outside(_ go: () -> Void) {
        passing = true
        go()
        passing = false
    }

    func leaveGuide() { if case .guide? = panes.last?.kind { stepBack() } }

    /// The search has closed. The field is empty at once; the rest goes once nobody sees it.
    func shut() {
        leave()
        text = ""
    }

    private func leave() {
        guard leaving == nil else { return }
        leaving = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            self?.gone()
        }
    }

    /// Opened again before it was out of sight, it starts anew.
    func appeared() { if leaving != nil { gone() } }

    private func gone() {
        leaving?.cancel(); leaving = nil
        panes = []
        guard isEmpty else { return }
        links.take(nil)
        clear()
        ask("")
    }

    private func clear() {
        person = nil; series = []; addons = []; character = nil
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
            let named = whole ? r.people.named(s.query)?.id : nil
            person = people.first { $0.number == named }
            addons = session.map { whole ? AddonManager.named(s.query, among: $0.descriptors, adult: !$0.browsing.options.hideAdult) : [] } ?? []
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
        // A pasted address can carry somebody's key.
        guard !q.isEmpty, links.link == nil else { return }
        kept.add(q)
        recent = kept.list
    }

    func forget(_ q: String?) {
        if let q { kept.remove(q) } else { kept.clear() }
        withAnimation(Motion.quick) { recent = kept.list }
    }

    func retry() { began = Date(); withAnimation(Motion.quick) { waiting = true }; Task { [search] in await search.retry() } }
}
