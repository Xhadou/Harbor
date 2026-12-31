import HarborKit
import Observation
import SwiftUI

/// One profile looking for something to watch: its `Browsing` and what every page made from it
/// shares. Made when the profile's Home opens and dropped when it leaves, so nothing of one
/// profile is ever shown to the next.
@MainActor
@Observable
final class BrowseSession {
    @ObservationIgnored let profile: Profile
    @ObservationIgnored let browsing: Browsing
    @ObservationIgnored let settings: JSON.Object?
    /// Of those, what a page is made from: another value of one of these, and the pages start again.
    @ObservationIgnored let reads: JSON.Object
    /// The addons' descriptors as the shelf holds them.
    private(set) var descriptors: [JSON.Object]
    /// Made from what is kept, while the account was still being asked: its addons have to come (`take(_:watched:)`).
    @ObservationIgnored var early = false
    @ObservationIgnored let keys: Keys
    var tmdbKey: String? { keys.tmdb }
    @ObservationIgnored let store: Store
    /// The profile's keys for the rating services.
    var omdbKey: String? { keys.omdb }
    @ObservationIgnored private var listedScores: [String: Double] = [:]
    var mdblistKey: String? { keys.mdblist }
    @ObservationIgnored let tvdb: Tvdb
    /// Nil without a key.
    @ObservationIgnored let fanart: Fanart?
    @ObservationIgnored private let service: String
    @ObservationIgnored let episodes: EpisodeBook
    @ObservationIgnored let http: HTTPClient
    /// The last person whose page a link opened by number alone: who that turned out to be.
    var met: PersonRef?
    /// What the cards say of their titles.
    @ObservationIgnored private(set) lazy var cards = CardDesk(self, settings: settings, local: local)
    @ObservationIgnored private let local: LocalFiles
    @ObservationIgnored let tmdb: Tmdb
    @ObservationIgnored let people: People
    @ObservationIgnored private let titles: TitleLibrary
    @ObservationIgnored let collections: MyCollections
    @ObservationIgnored let collectionRows: CollectionRows
    @ObservationIgnored let trackers: Trackers
    @ObservationIgnored let sites: SiteDesk
    @ObservationIgnored let ids: IdBook
    @ObservationIgnored let wikidata: WikidataAwards
    @ObservationIgnored let backgrounds: TitleBackgrounds
    @ObservationIgnored let fillers: AnimeFillers
    @ObservationIgnored var feeds: [Place: FeedModel] = [:]

    @ObservationIgnored let ai: AiDesk
    @ObservationIgnored private var searching: SearchModel?
    var search: SearchModel {
        if let s = searching { return s }
        let s = SearchModel(self, whole: true)
        searching = s
        return s
    }
    @ObservationIgnored private(set) lazy var calendar = CalendarModel(self)
    @ObservationIgnored private(set) lazy var sagas = SagasModel(self)
    @ObservationIgnored private(set) lazy var ranks = PeopleModel(self)
    @ObservationIgnored private(set) lazy var extras = DiscoverModel(self)
    @ObservationIgnored private(set) lazy var picks = AnimePicksModel(self)
    @ObservationIgnored private(set) lazy var lists = ListsModel(trackers: trackers, profile: profile, sites: sites, torbox: keys.torbox.flatMap { $0.isEmpty ? nil : TorBoxCloud(key: $0, http: outside) }, naming: browsing.options.animeNaming)
    @ObservationIgnored private(set) lazy var mover = WatchlistMover(self)
    @ObservationIgnored private var arounds: [String: AroundModel] = [:]
    @ObservationIgnored let outside: HTTPClient
    @ObservationIgnored let tiles: TileArt
    /// Posters in the artwork's language, where another than the usual is wanted.
    private(set) var localArt: LocalArt?
    var libraryTab = LibraryTab.saved
    private var libraryViews: [LibraryTab: LibraryView] = [:]
    private var librarySort: LibrarySort
    @ObservationIgnored let libraryKept: LibraryKept
    @ObservationIgnored var libraryFeatured = LibraryFeatured()
    /// What My Library's open tab is showing, kept while the profile is in use. The sort is one for all of them.
    var libraryView: LibraryView { get { self[libraryTab] } set { self[libraryTab] = newValue } }

    /// The same of any tab, open or not.
    subscript(tab: LibraryTab) -> LibraryView {
        get {
            var v = libraryViews[tab] ?? LibraryView()
            v.sort = librarySort
            return v
        }
        set {
            if (tab == .saved || tab == .history), newValue != self[tab] { libraryKept.keep(newValue, history: tab == .history) }
            libraryViews[tab] = newValue
            if librarySort != newValue.sort { librarySort = newValue.sort }
        }
    }

    /// The tab is left: Library and History stay as they were, what was looked for in the others goes.
    func leaves(_ tab: LibraryTab) {
        guard tab != .saved, tab != .history else { return }
        libraryViews[tab]?.text = ""
        libraryViews[tab]?.kind = .all
    }

    enum LibraryState: Equatable { case loading, ready, failed }
    private(set) var library = ProfileLibrary() { didSet { if library.saved.map(\.id) != oldValue.saved.map(\.id) { calendar.libraryChanged() } } }
    private(set) var libraryState = LibraryState.loading
    /// The library's and history's ids under every name they go by here.
    private(set) var savedIds: Set<String> = []
    private(set) var watchedIds: Set<String> = []
    @ObservationIgnored private var watched: Set<String>
    /// The profile's own collections, newest change first.
    private(set) var mine: [TitleCollection] = []

    static let fields = ["region", "tmdbLanguage", "translateTitles", "hideContent", "animeExcludeOrigins", "animeHideWatchedPicks", "streaming", "feedLocaleBias", "preferredLanguages",
                         "searchTmdbTopMatch", "cwPerProfile", "libraryPerProfile", "_libraryPerProfileV1", "libraryBookmarkedOnly", "uiLanguage",
                         "translateDescriptions", "animeTitleLanguage", "tmdbImageLangs", "homeLanguages", "addonOnlyMetadata", "posterBaseUrl"]
    static func reads(_ settings: JSON.Object?) -> JSON.Object { fields.reduce(into: JSON.Object()) { $0[$1] = settings?[$1] } }

    var hasKey: Bool { browsing.tmdb.hasKey }

    /// The services' keys it is made with, the profile's own or the primary's.
    struct Keys: Equatable { var tmdb, omdb, mdblist, torbox, tvdb, fanart, rpdb: String? }

    /// The addons have come, and nothing else is new: what is open, typed and scrolled to stays, and gets theirs too.
    func take(_ next: [JSON.Object], watched: Set<String>) {
        early = false
        watchedElsewhere(watched)
        guard next != descriptors else { return }
        descriptors = next
        searching?.use(next)
        guard feeds[.anime] != nil else { return }
        // Theirs are among its rows: the page as it is stands until the one with them does.
        let f = made(.anime)
        f.start()
        app.aside { [weak self] in
            for _ in 0..<100 where f.state == .loading { try? await Task.sleep(for: .milliseconds(100)) }
            guard let self, f.state == .ready else { return }
            feeds[.anime] = f
            withAnimation(Motion.quick) { self.feedTurn += 1 }
        }
    }
    /// Another feed took the place of one that may be open.
    private var feedTurn = 0

    /// The profile's RPDB key, or its own poster service, draws the posters.
    private func usePosters(rpdbKey: String?, settings: JSON.Object?) {
        let art = browsing.options.art, wanted = art.wanted.compactMap { $0 }.first
        let language = wanted ?? settings?["tmdbLanguage"]?.string?.split(separator: "-").first.map { $0.lowercased() } ?? settings?["uiLanguage"]?.string ?? ""
        guard let service = PosterService(key: rpdbKey, base: settings?["posterBaseUrl"]?.string, language: language) else { return }
        localArt = LocalArt(browsing, local: browsing.tmdb.hasKey && art.differs, service: service) { [weak self] t in await self?.resolved(t).id }
    }
    var isKid: Bool { browsing.viewer.isKid }

    /// What stands around a list's rows, kept so that coming back finds it there.
    func around(_ filter: TitleFilter, _ kind: String) -> AroundModel {
        let key = "\(kind)|\(filter)"
        if let a = arounds[key] { return a }
        let a = AroundModel(self, filter, kind)
        arounds[key] = a
        return a
    }

    @ObservationIgnored unowned let app: AppModel
    /// How much was learnt when Discover was last drawn, its rows by name, and what its big picture is chosen from.
    @ObservationIgnored private var drawn: (turn: Int, keys: [String]) = (0, [])
    @ObservationIgnored private var picture = FeaturedPool()

    /// Every title watched or begun, by id and by name.
    var seen: SeenTitles {
        let going = app.home.continueWatching.map(\.title), history = library.history.map(\.item)
        let played = going.map(\.id) + history.map(\.id)
        return SeenTitles(ids: watchedIds.union(played).union(played.compactMap(ids.tmdb)), names: going.map(\.name) + history.map(\.name))
    }

    private func drawDiscover() -> RowsLoader {
        let taste = app.extras.taste, liked = taste.taste
        picture = FeaturedPool()
        drawn = (taste.turn, browsing.dailyKeys(store: store, profile: profile.syncId, taste: liked))
        return browsing.discover(store: store, profile: profile.syncId, taste: liked, seen: seen, picture: picture)
    }

    /// Another place is gone to. Discover, unseen or about to be shown, is drawn again where what was
    /// learnt since gives it other rows, and else at least has its big picture chosen anew.
    func turns(to place: Place) {
        guard let f = feeds[.discover], hasKey, !isKid else { return }
        let taste = app.extras.taste
        if taste.turn != drawn.turn {
            drawn.turn = taste.turn
            if browsing.dailyKeys(store: store, profile: profile.syncId, taste: taste.taste) != drawn.keys {
                feeds[.discover] = nil
                feed(.discover).start()
                return
            }
        }
        if place == .discover { f.rechoose(keeping: false); sawMore() }
    }

    /// Something was watched: it leaves Discover's big picture, its queue and the critics' pick.
    func sawMore() {
        guard let f = feeds[.discover] else { return }
        f.rechoose(keeping: true)
        let seen = seen
        extras.drop(seen.has, queueOpen: app.pages.contains { $0.page == .queue })
    }

    init(profile: Profile, profiles: [Profile], settings: JSON.Object?, descriptors: [JSON.Object], tmdbKey: String?, watched: Set<String>,
         model: AppModel, service: String, http: HTTPClient = DevTmdb.http, keys others: Keys = Keys()) {
        app = model
        self.profile = profile
        self.settings = settings
        reads = Self.reads(settings)
        self.descriptors = descriptors
        var keys = others
        keys.tmdb = tmdbKey
        self.keys = keys
        self.watched = watched
        store = model.store
        local = model.local
        self.http = http
        browsing = Browsing(profile: profile, settings: settings, tmdbKey: keys.tmdb, http: http)
        tmdb = Tmdb(http: http)
        people = browsing.people(service: service, saved: FileStore("people"))
        let points = WatchedPoints(settings: settings)
        titles = TitleLibrary(profile: profile, profiles: profiles, settings: settings, vault: model.vault, stremio: model.stremio,
                              gate: browsing.gate, point: { points.of(anime: animeId($0)) })
        #if os(iOS)
        collections = MyCollections(model.store, profile: profile.syncId, pictures: AppPaths.collectionPictures)
        #else
        collections = MyCollections(model.store, profile: profile.syncId)
        #endif
        collectionRows = CollectionRows(model.store)
        trackers = model.trackers
        sites = model.extras.sites
        outside = model.outside
        self.service = service
        tvdb = Tvdb(http: outside, key: keys.tvdb, service: service, kept: FileStore("tvdb"))
        fanart = Fanart(http: outside, key: keys.fanart)
        episodes = EpisodeBook(tmdb: browsing.tmdb, http: model.outside, service: service, clock: browsing.clock)
        ids = IdBook()
        fillers = AnimeFillers(http: outside, kept: FileStore("fillers"))
        wikidata = WikidataAwards(http: outside, kept: FileStore("awards"))
        backgrounds = TitleBackgrounds(http: outside, kept: FileStore("adaptations"), version: AppModel.version)
        ai = AiDesk(app: model, catalogue: http)
        tiles = TileArt(browsing)
        localArt = browsing.tmdb.hasKey && browsing.options.art.differs ? LocalArt(browsing) : nil
        librarySort = LibraryView(settings: settings).sort
        libraryKept = LibraryKept(model.store)
        for t in [LibraryTab.saved, .history] {
            var v = LibraryView()
            libraryKept.fill(&v, history: t == .history)
            libraryViews[t] = v
        }
        watchedIds = watched
        mine = profile.kid ? [] : collections.all
        usePosters(rpdbKey: keys.rpdb, settings: settings)
    }

    // MARK: Pages of rows

    func feed(_ place: Place) -> FeedModel {
        _ = feedTurn
        if let f = feeds[place] { return f }
        let f = made(place)
        feeds[place] = f
        return f
    }

    /// The page's rows, not asked for yet.
    func made(_ place: Place) -> FeedModel {
        let seen = seen
        let pinned = PinnedCatalogues(store)
        let loader: RowsLoader = switch place {
        case .movies: browsing.movies(lead: pinned.rows(.movies, browsing) + browsing.rows(.movies, collectionRows, collections), seen: seen)
        case .shows: browsing.shows(lead: pinned.rows(.shows, browsing) + browsing.rows(.shows, collectionRows, collections))
        case .anime: browsing.anime(addons: AddonCatalogue.of(descriptors), own: pinned.rows(.anime, browsing) + browsing.rows(.anime, collectionRows, collections), seen: seen)
        case .kids: browsing.kids()
        default: drawDiscover()
        }
        let f = FeedModel(loader, tells: true) { [weak self] t in await self?.resolved(t) ?? t }
        if place == .discover { f.again = { [weak self, picture] in self.map { picture.choose($0.app.extras.taste.taste, $0.seen, .max) } ?? [] } }
        if place == .anime {
            shelves(into: f)
            f.made = .init(row: BrowseRow(key: "awards", title: trKey("Award Winning Anime"), items: []), after: "anilistT") { [awards = extras.history] loader in
                await awards.winners(among: loader.held { !$0.hasPrefix("anilist") && !$0.hasPrefix("addon:") })
            }
        }
        if place == .movies || place == .discover {
            app.aside { [sites] in
                let rows = await sites.rows()
                if !rows.isEmpty { f.lead(rows.map { BrowseRow(key: $0.id, title: $0.name, addon: "Letterboxd", items: $0.items) }) }
            }
        }
        if place == .discover { extras.load() }
        return f
    }

    /// The profile's MyAnimeList and AniList, over Anime's own rows, where it is signed in there.
    private func shelves(into feed: FeedModel) {
        let id = profile.syncId
        app.aside { [browsing, trackers] in
            async let mal = trackers.live(id, .mal)
            async let aniList = trackers.live(id, .aniList)
            let (m, a) = await (mal, aniList)
            guard m != nil || a != nil, let rows = try? await browsing.animeShelves(mal: m, aniList: a) else { return }
            feed.lead(rows)
        }
    }

    /// The pages most likely opened next, asked for once Home stands, so they open with their rows there.
    func warm() async {
        if isKid { feed(.kids).start(); return }
        for place in [Place.movies, .shows, .discover] {
            guard (try? await Task.sleep(for: .milliseconds(900))) != nil else { return }
            feed(place).start()
        }
    }

    // MARK: The library

    /// `read`: the login's library, where it was just read, and `asOf` the model's `libraryChanges` when it was asked for.
    func loadLibrary(_ read: [LibItem]? = nil, asOf: Int? = nil) async {
        await readLibrary(read, asOf: asOf ?? app.libraryChanges)
        await learnIds()
    }

    /// A list asked for before a title was put in or taken out would undo that here: it is asked for again.
    private func readLibrary(_ read: [LibItem]?, asOf: Int) async {
        if libraryState == .failed { libraryState = .loading }
        var read = read, asOf = asOf
        do {
            while true {
                if asOf != app.libraryChanges { read = nil; asOf = app.libraryChanges }
                let next = try await ownLibrary().load(read)
                guard asOf == app.libraryChanges else { continue }
                take(next)
                libraryState = .ready
                return
            }
        } catch is CancellationError {
        } catch { if libraryState != .ready { libraryState = .failed } }
    }

    /// The library, among those who are on its login now. `changing`: whose a title is is only known once the account was
    /// read, and until then nothing is put in or taken out; throws where the profile was left before.
    func ownLibrary(changing: Bool = false) async throws -> TitleLibrary {
        while changing, app.homeAwaited {
            guard app.isStillIn(profile.syncId) else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(50))
        }
        if app.profiles.contains(where: { $0.syncId == profile.syncId }) { await titles.use(app.profiles) }
        return titles
    }

    /// What was kept of the library stands there until it is read, or for as long as it can't be.
    func stand(in kept: ProfileLibrary) { if libraryState != .ready, library == ProfileLibrary() { take(kept) } }

    private func take(_ next: ProfileLibrary) {
        library = next
        refreshIds()
    }

    private func refreshIds() {
        var saved = Set<String>(), seen = watched
        for e in library.saved { for id in e.ids { saved.insert(id); if let t = ids.tmdb(id) { saved.insert(t) } } }
        for t in lists.elsewhere { saved.formUnion(t.ids); if let i = t.imdb, let n = ids.tmdb(i) { saved.insert(n) } }
        for id in watched { if let t = ids.tmdb(id) { seen.insert(t) } }
        if saved != savedIds { savedIds = saved }
        if seen != watchedIds { watchedIds = seen; sawMore() }
    }

    /// What is saved on Trakt or planned on Simkl counts as saved here too (watchlist-sync.tsx).
    func readElsewhere(again: Bool = false) async {
        await lists.connect()
        if await lists.readSaved(again: again) { refreshIds() }
    }

    /// TMDB's rows know a title by TMDB's number, the library and what was watched by its IMDb id:
    /// both are looked up once and kept, so "Watched" and "in the library" show on either.
    private func learnIds() async {
        guard hasKey else { return }
        let kinds = Dictionary((library.saved + library.history).map { ($0.id, $0.item.type) }) { a, _ in a }
        let wanted = (library.saved.map(\.id) + Array(watched)).filter { $0.hasPrefix("tt") }.map { ($0, kinds[$0] ?? "movie") }
        guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
        if await ids.learn(wanted, from: browsing) { refreshIds() }
    }

    func isSaved(_ t: TitleRef) -> Bool { savedIds.contains(t.id) || (ids.imdb(t.id).map(savedIds.contains) ?? false) }

    func isWatched(_ t: TitleRef) -> Bool { t.isMovie && (watchedIds.contains(t.id) || (ids.imdb(t.id).map(watchedIds.contains) ?? false)) }

    /// What the profile has seen by now, wherever that was.
    func watchedElsewhere(_ all: Set<String>) {
        guard all != watched else { return }
        watched = all
        refreshIds()
    }

    func markedWatched(_ id: String, _ on: Bool) {
        if on { watched.insert(id) } else { watched.remove(id) }
        refreshIds()
    }

    /// Shows found watched as far as they are out.
    var showsSeen: [String: Bool] = [:]
    /// Shows a tracker has, which can be dropped there.
    var droppable: [String: TitleStanding] = [:]
    /// How far down each title's page was, for as long as Harbor runs.
    @ObservationIgnored var leftOff: [String: CGFloat] = [:]
    /// The season last looked at of each show, for as long as Harbor runs (season-view-pref.ts).
    @ObservationIgnored var viewedSeasons: [String: Int] = [:]
    @ObservationIgnored private var menuAsked: [String: ContinuousClock.Instant] = [:]

    /// Whether an open menu may ask about this now. It asks as it is drawn, and is drawn again with
    /// every answer, also after it has closed: what was asked a moment ago isn't asked again.
    func menuAsks(_ what: String) -> Bool {
        let now = ContinuousClock.now
        if let at = menuAsked[what], now - at < .seconds(15) { return false }
        menuAsked[what] = now
        return true
    }

    enum SaveAnswer { case done, locked, failed }

    /// Trakt's watchlist and Simkl's plan to watch go along with the library (watchlist.ts).
    private func tellTrackers(_ t: TitleRef, _ known: TitleRef, _ on: Bool) {
        guard !lists.connected.isDisjoint(with: [.trakt, .simkl]) else { return }
        let forms = [known.id, t.id] + [ids.tmdb(known.id)].compactMap { $0 }
        var it = ListedTitle(name: known.name, isMovie: known.isMovie, year: known.releaseInfo.flatMap { Int($0.prefix(4)) }, poster: known.poster, date: nowMs())
        for id in forms {
            if id.hasPrefix("tt") { it.imdb = it.imdb ?? id.split(separator: ":").first.map(String.init) } else if id.hasPrefix("tmdb:") { it.tmdb = it.tmdb ?? id.split(separator: ":").last.flatMap { Int($0) } }
            else if id.hasPrefix("mal:") { it.mal = Int(id.dropFirst(4)) } else if id.hasPrefix("kitsu:") { it.kitsu = Int(id.dropFirst(6)) }
        }
        if lists.changed(it, on) { refreshIds() }
        let made = it, lists = lists, browsing = browsing
        Task {
            var n = TrackedIds(imdb: made.imdb, tmdb: made.tmdb, mal: made.mal, kitsu: made.kitsu, isMovie: made.isMovie, isAnime: made.isAnime)
            // Simkl has an anime by MyAnimeList's number.
            if n.imdb == nil, n.tmdb == nil, n.mal == nil { n = await browsing.trackedIds(of: Meta(id: known.id, type: known.type, name: known.name), facts: nil) }
            await lists.lists.save(n, on)
        }
    }

    func save(_ t: TitleRef, _ on: Bool) async -> SaveAnswer {
        let known = await resolved(t)
        var meta = Meta(id: known.id, type: known.type, name: known.name, poster: known.poster)
        meta.imdbId = known.id.hasPrefix("tt") ? known.id : nil
        do {
            let own = try await ownLibrary(changing: true), asOf = app.libraryChanges
            let next = try await own.set(meta, on: on)
            // Another change that was through meanwhile may be missing in this answer.
            let whole = asOf == app.libraryChanges
            app.libraryChanged()
            // Its card goes from the library, or comes.
            if whole { withAnimation(Motion.open) { take(next) } }
            tellTrackers(t, known, on)
            if on { savedIds.insert(t.id) } else { savedIds.remove(t.id) }
            if !whole { await readLibrary(nil, asOf: app.libraryChanges) }
            // The pages were made anew while it waited.
            if let b = app.browse, b !== self, b.profile.syncId == profile.syncId { app.aside { await b.loadLibrary() } }
            return .done
        } catch is TitleLibrary.Locked { return .locked } catch { return .failed }
    }

    // MARK: What a child may open

    /// Titles found fit, under every id they go by.
    @ObservationIgnored private var approved: Set<String> = []

    /// Whether the Kids page itself shows it: its shelves are chosen for the child's age.
    func offered(_ t: TitleRef) -> Bool {
        guard isKid else { return true }
        if approved.contains(t.id) { return true }
        guard let f = feeds[.kids], f.hero.contains(where: { $0.id == t.id }) || f.rows.contains(where: { r in r.items.contains { $0.id == t.id } }) else { return false }
        approved.insert(t.id)
        return true
    }

    func fits(_ t: TitleRef) async -> Bool {
        if offered(t) { return true }
        guard await browsing.gate.allows(id: t.id, type: t.type) else { return false }
        approved.insert(t.id)
        return true
    }

    // MARK: Ids

    /// The title under the id addons know it by. The card's picture and name stay.
    func resolved(_ t: TitleRef) async -> TitleRef {
        guard !t.id.hasPrefix("tt"), !t.id.hasPrefix("kitsu:") else { return t }
        var out = t
        defer { if approved.contains(t.id) { approved.insert(out.id) } }
        if let known = ids.imdb(t.id) { out.id = known; return out }
        guard let found = await browsing.addonId(of: t.id) else { return t }
        ids.keep(t.id, found)
        out.id = found
        return out
    }

    /// The pointer or the keys rest on a card: what opening it needs is asked for now.
    func rested(on t: TitleRef) {
        Task { _ = await resolved(t) }
        // At the address the page asks for, or it is fetched twice.
        if let art = heroArt(t.backdrop, full: app.flag("heroFullQuality")) { ImageCache.shared.prefetch([art], pixels: ImageCache.bucket(TitleView.backdropWidth * 2)) }
    }

    func ratings(_ m: Meta) async -> TitleRatings? {
        let id = String((m.imdbId ?? m.id).prefix { $0 != ":" })
        async let own = Ratings.simkl(http, imdb: id, service: service)
        var r = await Ratings.fetch(http, imdb: id, movie: m.type == "movie", omdbKey: omdbKey, mdblistKey: mdblistKey)
        if let s = await own { r = r ?? TitleRatings(); r?.simkl = s }
        return r
    }

    func animeScores(_ m: Meta, facts: TitleFacts?) async -> AnimeScores {
        await browsing.animeScores(of: m, facts: facts, imdb: String((m.imdbId ?? m.id).prefix { $0 != ":" }), service: service)
    }

    /// Asked once for each title, for the lists that are narrowed by it.
    func listedScore(_ m: Meta) async -> Double? {
        if let had = listedScores[m.id] { return had }
        let found = await browsing.listedScore(m, omdbKey: omdbKey)
        if let found { listedScores[m.id] = found }
        return found
    }

    /// Who says what on a title's page.
    func sources(_ addons: [Addon]) -> MetaSources { MetaSources(settings, addons: addons, tmdb: hasKey, fanart: fanart != nil) }

    /// Who is in a title and who made it, where there is no TMDB key to ask with and the profile allows it.
    func freeCredits(_ m: Meta) async -> TitleExtras? {
        let id = String((m.imdbId ?? m.id).prefix { $0 != ":" })
        guard !hasKey, !isKid, app.flag("imdbApiFallback"), !app.flag("addonOnlyMetadata"), !m.id.hasPrefix("kitsu:"), id.hasPrefix("tt") else { return nil }
        return await ImdbFree.details(outside, imdb: id)
    }

    // MARK: Collections

    /// The pages whose rows a collection stands on are made again when next opened.
    func refresh(_ pages: Set<CollectionRows.Page>) {
        for p in pages { feeds[p == .movies ? .movies : p == .shows ? .shows : p == .anime ? .anime : .home] = nil }
    }

    /// The languages Home's titles were made in are found out, for the ones it is kept to. True when some were new.
    func learnLanguages(_ rows: [ShelfRow]) async -> Bool {
        guard hasKey else { return false }
        var seen = Set<String>()
        let unknown = rows.flatMap(\.items).filter { ids.language($0.id) == nil && ($0.id.hasPrefix("tt") || $0.id.hasPrefix("tmdb:")) && seen.insert($0.id).inserted }
        let learnt = await browsing.languages(of: unknown.map { ($0.id, $0.type) })
        ids.keepLanguages(learnt)
        return !learnt.isEmpty
    }

    func language(_ id: String) -> String? { ids.language(id).flatMap { $0.isEmpty ? nil : $0 } }

    /// The language a title was made in, asked for where it isn't known yet; empty where nobody says.
    func madeIn(_ t: TitleRef) async -> String? {
        if let l = language(t.id) { return l }
        let l = await browsing.originalLanguage(id: t.id, type: t.type, imdb: ids.imdb(t.id))
        if let l, !l.isEmpty { ids.keepLanguages([t.id: l]) }
        return l
    }

    /// Anime under the names the settings want, as far as they are known.
    func named(_ items: [ContinueItem]) -> [ContinueItem] {
        items.map { i in
            var i = i
            if let n = animeNames.string(nameKey(i.title.id)) { i.title.name = n }
            return i
        }
    }

    /// Those of `list` not known yet, asked of Kitsu once and kept.
    func learnAnimeNames(_ list: [String]) async {
        let unknown = Set(list).filter { $0.hasPrefix("kitsu:") && animeNames.string(nameKey($0)) == nil }
        for (id, name) in await browsing.animeNames(of: Array(unknown)) { animeNames.set(name, for: nameKey(id)) }
    }

    private func nameKey(_ id: String) -> String { "\(id):\(browsing.options.animeNaming.rawValue)" }
    @ObservationIgnored private let animeNames = FileStore("anime-names")

    func reloadCollections() { mine = isKid ? [] : collections.all }
}

/// Which IMDb id each TMDB number is, and the year of each title: found once and kept on disk.
@MainActor
final class IdBook {
    private struct Entry: Codable { var tmdb: String?; var year: Int?; var lang: String? }
    private nonisolated static let file = "ids"
    private let store = FileStore("ids")
    private var byImdb: [String: Entry] = [:]
    private var byOther: [String: String] = [:]

    init() {
        guard let text = store.string(Self.file), let kept = try? JSONDecoder().decode([String: Entry].self, from: Data(text.utf8)) else { return }
        byImdb = kept
        for (id, e) in kept { if let t = e.tmdb { byOther[t] = id } }
    }

    func tmdb(_ imdb: String) -> String? { byImdb[imdb]?.tmdb }
    func imdb(_ other: String) -> String? { byOther[other] }
    /// The language a title was made in; empty where TMDB doesn't say.
    func language(_ id: String) -> String? { byImdb[id]?.lang }
    func keepLanguages(_ found: [String: String]) {
        for (id, l) in found { byImdb[id, default: Entry()].lang = l }
        if !found.isEmpty { save() }
    }
    func year(_ id: String) -> Int? { byImdb[id]?.year }
    func keep(_ other: String, _ id: String) {
        byOther[other] = id
        if id.hasPrefix("tt") { byImdb[id, default: Entry()].tmdb = other; save() }
    }
    func keepYears(_ years: [String: Int]) {
        for (id, y) in years { byImdb[id, default: Entry()].year = y }
        if !years.isEmpty { save() }
    }

    private func save() {
        let copy = byImdb, store = store
        Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(copy) { store.set(String(decoding: d, as: UTF8.self), for: Self.file) } }
    }

    /// Asks TMDB about the ids not known yet, a few at a time. True when something was learnt.
    func learn(_ wanted: [(id: String, type: String)], from browsing: Browsing) async -> Bool {
        let missing = wanted.filter { byImdb[$0.id]?.tmdb == nil }
        var learnt = false
        for start in stride(from: 0, to: missing.count, by: 4) {
            if Task.isCancelled { break }
            let found = await withTaskGroup(of: (String, BrowseTitle?).self) { group in
                for w in missing[start..<min(start + 4, missing.count)] { group.addTask { (w.id, try? await browsing.title(imdb: w.id, type: w.type)) } }
                var out: [(String, BrowseTitle?)] = []
                for await f in group { out.append(f) }
                return out
            }
            for case let (id, title?) in found {
                byImdb[id] = Entry(tmdb: title.meta.id, year: title.meta.releaseInfo.flatMap { Int($0.prefix(4)) } ?? byImdb[id]?.year, lang: title.language ?? byImdb[id]?.lang)
                byOther[title.meta.id] = id
                learnt = true
            }
        }
        if learnt { save() }
        return learnt
    }
}
