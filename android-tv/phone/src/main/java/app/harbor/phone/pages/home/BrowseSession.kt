package app.harbor.phone.pages.home

import app.harbor.core.home.ShelfRow
import app.harbor.core.home.Because
import app.harbor.core.browse.heldBy
import app.harbor.core.browse.cards
import app.harbor.core.browse.byImdb
import app.harbor.core.base.tr
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.trKey
import app.harbor.core.browse.*
import app.harbor.core.browse.BrowseClock
import app.harbor.core.data.BundledLists
import app.harbor.core.home.*
import app.harbor.core.library.*
import app.harbor.core.tracking.LetterboxdRow
import app.harbor.phone.base.Feed
import app.harbor.phone.base.PersonRef
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.PlayShown
import app.harbor.phone.pages.discover.BrowseDesk
import app.harbor.tv.HttpError
import app.harbor.tv.Meta
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** What Home and Discover of a profile are made from, as it stands at one moment. */
data class BrowseInputs(
    val profile: String,
    /** Null for a grown-up. */
    val kidAge: Int? = null,
    val tmdbKey: String? = null,
    val settings: JsonObject? = null,
    /** Null until they were asked for. */
    val addons: List<JsonObject>? = null,
    /** The `home` document. */
    val home: JsonObject? = null,
    /** Who it is at Trakt and Simkl. */
    val signins: List<String?> = emptyList(),
    /** What Letterboxd's rows hang on; null without any. */
    val films: Any? = null,
    /** Who it is at MyAnimeList and AniList. */
    val anime: List<String?> = emptyList(),
    val seen: SeenTitles = SeenTitles(),
) {
    /** Other titles in every list, or other names for them: the pages begin anew. */
    val pages: List<Any?> = listOf(profile, kidAge, tmdbKey, BrowseOptions.from(settings), settings?.get("uiLanguage"))
    /** Other lists on Home. */
    val lists: List<Any?> = listOf(addons, settings?.get("homeMode"), settings?.get("heroFeed"), settings?.get("homeShowAllAddonRows"))
    /** The same lists, shown otherwise. */
    val look: List<Any?> = listOf(home, seen, settings?.get("hideUnreleased"), settings?.get("hideWatchedInCatalogs"), settings?.get("hideWatchedInHero"))
    val trackers: List<Any?> = listOf(signins, SimklShelves.of(settings), films)
}

/** What the session needs of the app and can't be given as a value. Read on the main thread. */
interface BrowseHost {
    val settings: JsonObject?
    val lists: BundledLists?
    val access: TrackerAccess
    val taste: TasteDesk
    val ids: KnownIds
    val collections: MyCollections
    val collectionRows: CollectionRows
    val held: Set<String>
    fun watched(m: Meta): Boolean
    fun change(key: String, value: JsonElement)
    fun arrangeHome(edit: (JsonObject) -> JsonObject)
    /** Reads the addons again and gives all as it stands then; null once another profile is on. */
    suspend fun again(): BrowseInputs?
    suspend fun filmRows(): List<LetterboxdRow> = emptyList()
    /** The sign-in at MyAnimeList or AniList, good to ask with. */
    suspend fun animeSession(t: Tracker): TrackerSession? = null
    fun going(feed: Feed?): List<PlayShown> = emptyList()
    /** What was seen to its end, the newest first, with its name. */
    fun finished(): List<Meta> = emptyList()
    /** What was watched or begun, the newest first. */
    fun history(): List<Meta> = emptyList()
    fun newEpisodes(): List<PlayShown> = emptyList()
    fun resume(item: PlayShown) {}
    fun menu(item: PlayShown): List<MenuItem> = emptyList()
}

/**
 * Home, Discover and what is behind them for one profile, as long as nothing they hang on changes (`BrowseSession`
 * on the iPhone). Another session is another desk, so a page that is open begins anew with it; whatever this one had
 * asked for ends with it.
 */
class BrowseSession(
    private var inputs: BrowseInputs, parent: CoroutineScope, private val host: BrowseHost, private val store: KeyStore, people: PeopleStore,
    private val fetch: Fetch = NetFetch, private val clock: BrowseClock = BrowseClock(),
) : BrowseDesk() {
    override val scope = CoroutineScope(parent.coroutineContext + SupervisorJob(parent.coroutineContext[Job]))
    private val profile = inputs.profile
    val gate = KidsGate(inputs.tmdbKey, inputs.kidAge?.let(Viewer::Kid) ?: Viewer.Everyone, app.harbor.core.library.BrowseClock()) { url ->
        fetch.get(url).let { if (it.ok) it.body else throw HttpError(it.status) }
    }
    override val browsing = Browsing.of(inputs.settings, inputs.tmdbKey, inputs.kidAge, fetch, clock, gate::allowed)
    override val client = CatalogueClient(fetch)
    private val options get() = browsing.options
    private val catalogs = AnimeCatalogs(options.hideAdult, options.animeNaming, clock, fetch)
    private val aniList = AniListBrowse(options.animeNaming, clock, fetch)
    private val animePage = AnimePage(options, catalogs, aniList, fetch)
    private val rows = TrackerRows(profile, host.access, store, TrackerLists(host.access, profile, people, options.animeNaming::pick), fetch, clock.now)
    private val everyone by lazy { peopleOf(browsing, inputs.tmdbKey, people) }
    private val sagas = Sagas(browsing.tmdb, browsing.isKid, gate::allowed)

    override val home = HomeModel(
        scope, store, catalogs, client, { heroLists(it, host.access, fetch) }, trackerRows = { rows.shelves(inputs.settings) + films.map { ShelfRow(it.id, it.name, "Letterboxd", items = it.items, whole = true) } }, collections = ::shelves, because = { because },
    )

    /** Goes up with a change to what is kept on this phone, so that a page showing it is drawn anew. */
    private var turn by mutableIntStateOf(0)
    private var known by mutableStateOf(inputs.addons.orEmpty())
    override val addons: List<JsonObject> get() = known

    // ------------------------------------------------------------ keeping up

    /** Everything as it was kept, then what can be asked for. Until the addons are read nothing is: Home would be asked for twice. */
    fun start() {
        // A child's Home is the Kids page. What was kept before the profile was one isn't for it.
        if (!kid) { home.stand(profile); home.filter(filters()) }
        if (inputs.addons != null) load()
    }

    /** Something changed that this session can live with. */
    fun take(next: BrowseInputs) {
        val was = inputs
        inputs = next
        if (next.addons == null) return
        known = next.addons
        if (was.addons == null || next.lists != was.lists) load() else {
            if (next.look != was.look) home.arrange(next.home, filters(), next.settings)
            if (next.trackers != was.trackers) {
                tracking?.cancel()
                // A few of Letterboxd's switches in a row are one reading.
                tracking = scope.launch { if (next.films != was.films) delay(700); trackers() }
            }
        }
        if (next.look != was.look) readBecause()
        if (next.anime != was.anime) feeds[Feed.Anime]?.let(::leadAnime)
        if (AnimeTuning.from(next.settings) != AnimeTuning.from(was.settings)) opened?.let { (visit, hero) -> loadPicks(visit, hero) }
        if (was.addons != null && next.addons != was.addons) feeds[Feed.Anime]?.let { f -> f.follow(loader(Feed.Anime)) }
    }

    override suspend fun reloadHome() {
        val next = host.again() ?: return
        inputs = next
        next.addons?.let { known = it }
        load()
        becauseFor = null
        readBecause()
    }

    // ------------------------------------------------------------ what was watched last

    private var because: ShelfRow? = null
    private var becauseAbout: Meta? = null
    /** What the row was read for; anything of it changing, it is read again. */
    private var becauseFor: List<Any>? = null
    private var reasoning: Job? = null

    /** What is like the title watched last, by TMDB. Without a key, for a child or on the classic Home there is none. */
    fun readBecause() {
        if (kid || !browsing.tmdb.hasKey || !home.curates) return
        val held = host.held
        val seeds = Because.seeds(host.history()) { it.heldBy(held) }
        // What a PIN holds leaves at once, not when the next answer is in.
        because?.let { row ->
            val items = row.items.filterNot { it.heldBy(held) }
            val next = row.copy(items = items).takeUnless { items.isEmpty() || becauseAbout?.heldBy(held) == true }
            if (next != row) { because = next; home.ownChanged() }
        }
        val asked = listOf(seeds.map { it.id }, held)
        if (asked == becauseFor) return
        becauseFor = asked
        reasoning?.cancel()
        reasoning = scope.launch {
            var answered = seeds.isEmpty()
            var row: ShelfRow? = null
            var about: Meta? = null
            for (seed in seeds) {
                val liked = quietly { likeThis(seed) } ?: continue
                answered = true
                val picks = Because.picks(liked, seed.id, { inputs.seen.has(it) }) { it.heldBy(held) }
                if (picks.isEmpty()) continue
                row = ShelfRow(Because.KEY, tr("Because you watched {title}", "title" to seed.name), type = picks.first().type, items = picks, whole = true)
                about = seed
                break
            }
            // Nobody could be asked: what stands is left, and it is asked for again at the next change.
            if (!answered) { becauseFor = null; return@launch }
            because = row
            becauseAbout = about
            home.ownChanged()
        }
    }

    /** TMDB's recommendations for a title; none for one it has no number for (an anime list's own). */
    private suspend fun likeThis(seed: Meta): List<Meta>? {
        val kind = if (seed.type == "movie") "movie" else "tv"
        val number = when {
            seed.id.startsWith("tmdb:") -> seed.id.substringAfterLast(':').toIntOrNull()
            seed.id.startsWith("tt") -> browsing.tmdb.byImdb(seed.id, seed.type)?.number
            else -> null
        } ?: return null
        return browsing.allowed(browsing.shown(browsing.tmdb.titles("$kind/$number/recommendations", kind).cards()))
    }

    private var following: Job? = null
    private var tracking: Job? = null
    /** Letterboxd's rows, as they were last read. */
    private var films = emptyList<LetterboxdRow>()

    private fun load() {
        home.filter(filters())
        home.load(HomeInputs(profile, browsing, known, inputs.home, inputs.settings))
        if (following != null) return
        following = scope.launch {
            home.state.first { it.settled }
            readBecause()
            launch { trackers() }
            launch { warm() }
            if (options.homeLanguages.isNotEmpty() && browsing.tmdb.hasKey) launch { learnLanguages() }
        }
    }

    /** They have a request each, so they come once Home stands; where they stay the same nothing moves. */
    private suspend fun trackers() {
        rows.refresh(browsing, inputs.settings)
        home.ownChanged()
        if (kid) return
        val found = quietly { host.filmRows() } ?: return
        if (found == films) return
        films = found
        home.ownChanged()
        listOfNotNull(feeds[Feed.Movies], ofTheDay).forEach(::leadFilms)
    }

    private fun leadFilms(f: FeedModel) = f.lead(films.map { BrowseRow(it.id, it.name, addon = "Letterboxd", items = it.items) })

    /** The profile's MyAnimeList and AniList, over Anime's own rows, where it is signed in there. */
    private fun leadAnime(f: FeedModel) {
        reading?.cancel()
        reading = scope.launch {
            val mal = quietly { host.animeSession(Tracker.Mal) }
            val theirs = quietly { host.animeSession(Tracker.AniList) }
            val found = if (mal == null && theirs == null) emptyList()
                else quietly { animePage.shelves(mal?.access, theirs?.access, theirs?.userId?.toInt()) } ?: return@launch
            f.lead(found.map { BrowseRow(it.key, it.title, items = it.items) })
        }
    }
    private var reading: Job? = null

    /** The pages most likely gone to next, one after another. */
    private suspend fun warm() {
        if (kid) { feed(Feed.Kids)?.start(); return }
        for (f in listOf(feed(Feed.Movies), feed(Feed.Shows), discover())) {
            delay(900)
            f?.start()
        }
    }

    private val languages = HashMap<String, String>()

    /** Home shows only titles made in the languages asked for; an addon's list doesn't say. */
    private suspend fun learnLanguages() = home.state.map { s -> s.content.rows.flatMap { r -> r.items.map { it.id to it.type } }.distinct() }.distinctUntilChanged().collectLatest { all ->
        val new = all.filter { it.first !in languages }
        if (new.isEmpty()) return@collectLatest
        languages += browsing.tmdb.languages(new) { id, type -> browsing.tmdb.byImdb(id, type) }
        home.arrange(inputs.home, filters())
    }

    private fun filters() = HomeFilters(inputs.seen.ids, host::watched) { languages[it]?.takeIf(String::isNotEmpty) }

    fun close() = scope.cancel()

    // ------------------------------------------------------------ the pages

    private val feeds = HashMap<Feed, FeedModel>()
    private var ofTheDay: FeedModel? = null

    override fun feed(feed: Feed): FeedModel? = feeds.getOrPut(feed) {
        FeedModel(loader(feed), scope, tells = true).also { f ->
            if (!kid && feed == Feed.Movies) leadFilms(f)
            if (!kid && feed == Feed.Anime) {
                extras?.history?.let { awards ->
                    f.made = FeedModel.Made(BrowseRow("awards", trKey("Award Winning Anime"), items = emptyList()), "anilistT") { l ->
                        awards.winners(l.held { !it.startsWith("anilist") && !it.startsWith("addon:") })
                    }
                }
                leadAnime(f)
            }
        }
    }
    override fun discover(): FeedModel = ofTheDay ?: FeedModel(loader(null), scope, tells = true).also { ofTheDay = it; if (!kid) leadFilms(it) }

    override fun loader(feed: Feed?): RowsLoader = when (feed) {
        Feed.Movies -> browsing.movies(own(PinnedCatalogues.Section.MOVIES, CollectionRows.Page.movies), inputs.seen)
        Feed.Shows -> browsing.shows(own(PinnedCatalogues.Section.SHOWS, CollectionRows.Page.shows))
        Feed.Anime -> browsing.anime(
            animePage, client, AddonCatalogue.of(known), own(PinnedCatalogues.Section.ANIME, CollectionRows.Page.anime), inputs.seen,
        )
        Feed.Kids -> browsing.kids()
        null -> browsing.discover(store, profile, host.taste.taste, inputs.seen)
    }

    /** What the profile put on a page itself: pinned catalogues, then collections. */
    private fun own(pins: PinnedCatalogues.Section, page: CollectionRows.Page): List<RowSpec> =
        browsing.held(PinnedCatalogues(store).rows(pins, client) + on(page).map { c -> RowSpec("collection-${c.id}", c.name, ranked = c.numbered, own = true, pages = false) { n -> if (n == 1) c.items.mapNotNull { it.meta } else emptyList() } })

    private fun on(page: CollectionRows.Page): List<TitleCollection> {
        val all = host.collections.all.associateBy { it.id }
        return host.collectionRows.ids(page, all.keys.toList()).mapNotNull { all[it] }.filter { it.items.isNotEmpty() }
    }

    private fun shelves(): List<ShelfRow> = on(CollectionRows.Page.home).mapNotNull { c ->
        val items = c.items.mapNotNull { it.meta }
        items.firstOrNull()?.let { ShelfRow("collection-${c.id}", c.name, type = it.type, items = items, ranked = c.numbered, whole = true) }
    }

    /** A collection or a pinned catalogue is another: the pages with rows of them follow. */
    fun ownChanged() {
        turn++
        if (kid) return
        readBecause()
        home.ownChanged()
        // Made anew when it is next gone to: a row that was taken off isn't in it then.
        feeds.keys.removeAll { it != Feed.Kids }
    }

    override fun continueWatching(): List<PlayShown> = host.going(null)
    override fun continueWatching(feed: Feed): List<PlayShown> = host.going(feed)
    override fun newEpisodes(): List<PlayShown> = if (kid) emptyList() else host.newEpisodes()
    override fun resume(item: PlayShown) = host.resume(item)
    override fun menu(item: PlayShown): List<MenuItem> = host.menu(item)

    override val lists: BundledLists? get() = host.lists
    override val extras: DiscoverModel? = host.lists?.takeUnless { browsing.isKid }?.let { DiscoverModel(it, scope) }

    /** Notices what is pinned, which is kept here and not in the settings. */
    private val noticed = object : KeyStore {
        override fun string(key: String): String? = store.string(key)
        override fun set(key: String, value: String?) {
            store.set(key, value)
            if (key == PinnedCatalogues.STORE_KEY) { ownChanged(); if (inputs.addons != null) load() }
        }
    }
    override val catalogues = CatalogueDesk(
        noticed, settings = { k -> (host.settings?.get(k) as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content } },
        write = { k, list -> host.change(k, JsonArray(list.map(::JsonPrimitive))) },
    )

    override fun pageRows(page: String): PageRows {
        turn
        return if (page == "anime") PageRows.from(host.settings?.get("animeRows")) else PageLooks(store).load(page, profile)
    }

    override val services: List<StreamingService> get() = StreamingService.shown(browsing.tmdb, kid)
    override val held: Set<String> get() = host.held
    override fun arrangeHome(edit: (JsonObject) -> JsonObject) = host.arrangeHome(edit)

    override suspend fun topPeople(): List<PersonRef> {
        if (kid || !browsing.tmdb.hasKey) return emptyList()
        return quietly { everyone.list(PeopleSource.trending).people }.orEmpty().take(PEOPLE)
            .map { p -> PersonRef(p.id.toLong(), p.name, p.photo, p.knownFor.firstOrNull()?.name) }
    }

    override suspend fun traktPage(path: String): List<Meta> = traktTitles(path, host.access, browsing)

    private val pictures = HashMap<Any, String?>()
    override suspend fun sagaPictures(id: Long): List<String> {
        val s = quietly { sagas.saga(id.toInt(), null) } ?: return emptyList()
        return (listOfNotNull(s.backdrop) + s.parts.mapNotNull { it.background }).distinct().take(3)
    }

    override suspend fun sagaPicture(id: Long, name: String?): String? {
        val key: Any = if (id > 0) id else name ?: return null
        pictures[key]?.let { return it }
        val s = quietly { sagas.saga(id.toInt(), name) } ?: return null
        return (s.backdrop ?: s.parts.firstNotNullOfOrNull { it.background }).also { pictures[key] = it }
    }

    private val chosen by lazy { AnimePicksModel(AnimePicker(options, catalogs, aniList, clock, fetch), store, profile, scope, clock.now, host::watched) }
    override val picks: StateFlow<List<Meta>>? get() = if (kid) null else chosen.items
    private var opened: Pair<String, List<Meta>>? = null
    override fun loadPicks(visit: String, hero: List<Meta>) {
        if (kid) return
        opened = visit to hero
        val seen = inputs.seen
        chosen.load(AnimeTuning.from(inputs.settings), visit, host.going(Feed.Anime).map { it.title }, host.finished(), hero) { seen.has(it) }
    }

    private suspend fun <T> quietly(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    private companion object { const val PEOPLE = 20 }
}

/**
 * The session of the profile that is on, and what to do when something it hangs on changes. Nothing is asked for
 * twice: the same inputs again do nothing.
 */
class BrowseKeeper(private val make: (BrowseInputs) -> BrowseSession) {
    var session by mutableStateOf<BrowseSession?>(null)
        private set
    private var last: BrowseInputs? = null

    fun take(next: BrowseInputs) {
        val was = last
        last = next
        val now = session
        if (now == null || was == null || next.pages != was.pages) {
            now?.close()
            session = make(next).also { it.start() }
        } else if (next != was) now.take(next)
    }

    /** For Home asked for anew, which then loads by itself. False where the pages began anew instead. */
    fun had(next: BrowseInputs): Boolean {
        if (next.pages != last?.pages) { take(next); return false }
        last = next
        return true
    }
}

/**
 * The profile's `home` document with the changes made here. A change shows at once and is written after the ones
 * before it, into the document as the account has it by then: what this app doesn't know of stays. One that
 * couldn't be saved is taken back, and said.
 */
class HomeDoc(private val scope: CoroutineScope, private val read: () -> JsonObject?, private val write: suspend ((JsonObject) -> JsonObject) -> Boolean, private val failed: () -> Unit) {
    private class Edit(val go: (JsonObject) -> JsonObject)

    private var waiting by mutableStateOf<List<Edit>>(emptyList())
    private val turns = Mutex()

    val now: JsonObject?
        get() {
            val doc = read()
            return if (waiting.isEmpty()) doc else waiting.fold(doc ?: JsonObject(emptyMap())) { d, e -> e.go(d) }
        }

    fun change(edit: (JsonObject) -> JsonObject) {
        val mine = Edit(edit)
        waiting = waiting + mine
        scope.launch {
            val saved = try {
                turns.withLock { write(edit) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                false
            }
            waiting = waiting - mine
            if (!saved) failed()
        }
    }
}
