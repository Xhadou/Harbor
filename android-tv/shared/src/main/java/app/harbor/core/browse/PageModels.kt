package app.harbor.core.browse

import app.harbor.core.data.Award
import app.harbor.core.data.Brand
import app.harbor.core.data.BundledLists
import app.harbor.core.data.CuratedList
import app.harbor.core.home.quietly
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/* The browsing pages as they stand on screen, for the phone's pages to draw. */

/**
 * A page of rows. The rows come in any order and take titles from each other as they do; what is
 * shown waits until the page is whole, and from then on nothing that is on screen moves: what
 * comes later goes below, or at the end of its row.
 */
class FeedModel(
    private var loader: RowsLoader,
    private val scope: CoroutineScope,
    /** Whether a row that failed keeps its place and says so. */
    private val tells: Boolean = false,
    /** How long the page waits to be whole before it shows what there is. */
    private val patience: Long = 3_500,
) {
    data class Row(val row: BrowseRow, val failed: Boolean = false, val retrying: Boolean = false) {
        val key: String get() = row.key
        /** Numbered one to ten, the see-all page having the rest. */
        val isTen: Boolean get() = row.ranked && row.items.size >= 10
        val shown: List<Meta> get() = if (isTen) row.items.take(10) else row.items
    }

    data class State(
        val state: BrowsePage.State = BrowsePage.State.Loading,
        val hero: List<Meta> = emptyList(),
        val rows: List<Row> = emptyList(),
        /** Rows that couldn't be had, though the page has others, where they don't say so themselves. */
        val missing: Int = 0,
        /** Everything that was asked has answered, or won't. */
        val settled: Boolean = false,
    )

    private val shown = MutableStateFlow(State())
    val state: StateFlow<State> = shown.asStateFlow()

    private var following: Job? = null
    private var loading: Job? = null
    private var patient = false
    private var leading = emptyList<Row>()

    /** Rows from elsewhere, over the page's own; those given before give way to them. */
    fun lead(rows: List<BrowseRow>) {
        val gone = leading.mapTo(HashSet()) { it.key }
        leading = rows.map(::Row)
        val s = shown.value
        if (s.state == BrowsePage.State.Loading) return
        val next = leading + s.rows.filter { it.key !in gone }
        shown.value = s.copy(state = if (next.isEmpty()) s.state else BrowsePage.State.Ready, rows = next)
    }

    /** A row made of what the page's others hold, after the last of those whose name begins with [after]. */
    class Made(val row: BrowseRow, val after: String, val from: suspend (RowsLoader) -> List<Meta>)

    var made: Made? = null
    private var madeOf = 0
    private var madeWhole = false

    /** Until the page is whole the row is made anew as others come; then new titles go to its end. */
    private suspend fun make(from: RowsLoader, page: BrowsePage) {
        val made = made ?: return
        val whole = page.state != BrowsePage.State.Loading
        val count = page.rows.sumOf { it.items.size }
        if (shown.value.state != BrowsePage.State.Ready || count == madeOf && (madeWhole || !whole)) return
        madeOf = count
        val found = made.from(from)
        if (found.isEmpty()) return
        val rows = shown.value.rows
        val old = rows.firstOrNull { it.key == made.row.key }
        if (old != null) {
            val had = old.row.items.mapTo(HashSet()) { it.id }
            val items = if (madeWhole) old.row.items + found.filter { it.id !in had } else found
            change(old.key) { it.copy(row = it.row.copy(items = items)) }
        } else {
            val at = rows.indexOfLast { it.key.startsWith(made.after) }.let { if (it >= 0) it + 1 else minOf(leading.size, rows.size) }
            shown.value = shown.value.copy(rows = rows.take(at) + Row(made.row.copy(items = found)) + rows.drop(at))
        }
        madeWhole = whole
    }

    fun start() {
        if (following != null) return
        patient = true
        val from = loader
        following = scope.launch { from.page.collect { take(it); make(from, it) } }
        loading = scope.launch { from.load() }
        scope.launch {
            delay(patience)
            patient = false
            take(from.page.value)
        }
    }

    /** The page asked for anew: what the new loader can't get stays as it was. */
    fun follow(next: RowsLoader) {
        next.follows(loader)
        following?.cancel()
        loading?.cancel()
        following = null
        loader = next
        start()
    }

    fun stop() {
        following?.cancel()
        loading?.cancel()
        following = null
    }

    /**
     * The page pulled down: `next` is loaded while what is there stays, and takes its place whole.
     * False where nothing of it came and the page had rows: those stay.
     */
    suspend fun renew(next: RowsLoader): Boolean {
        next.follows(loader)
        val page = next.load()
        if (page.state != BrowsePage.State.Ready && shown.value.state == BrowsePage.State.Ready) return false
        following?.cancel()
        loading?.cancel()
        loader = next
        patient = false
        madeOf = 0
        madeWhole = false
        shown.value = State()
        take(page)
        following = scope.launch { next.page.collect { take(it); make(next, it) } }
        return true
    }

    fun retry() {
        loading = scope.launch { loader.retry() }
    }

    /** One row alone, from its own place. */
    fun retry(key: String) {
        val row = shown.value.rows.firstOrNull { it.key == key } ?: return
        if (!row.failed || row.retrying) return
        change(key) { it.copy(retrying = true) }
        scope.launch { if (!loader.retry(key)) change(key) { it.copy(retrying = false) } }
    }

    fun more(key: String) {
        if (shown.value.rows.firstOrNull { it.key == key }?.row?.hasMore == true) scope.launch { loader.more(key) }
    }

    private fun change(key: String, edit: (Row) -> Row) {
        shown.value = shown.value.let { s -> s.copy(rows = s.rows.map { if (it.key == key) edit(it) else it }) }
    }

    private fun take(page: BrowsePage) {
        val now = shown.value
        val ready = now.state == BrowsePage.State.Ready
        val settled = page.state != BrowsePage.State.Loading
        if (!settled && now.state == BrowsePage.State.Loading && (patient || page.rows.size < 3)) return
        // With nothing else to show, the page says it once.
        val said = tells && page.rows.isNotEmpty()
        val failed = if (said) page.missing.toSet() else emptySet()
        var next = (if (said) page.whole else page.rows).map { Row(it, failed = it.key in failed && it.items.isEmpty()) }
        if (ready) {
            val here = next.associateBy { it.key }
            val had = now.rows.mapTo(HashSet()) { it.key }
            next = now.rows.mapNotNull { old ->
                val new = here[old.key] ?: return@mapNotNull old.takeUnless { it.failed }
                if (new.failed) return@mapNotNull old
                val ids = old.row.items.mapTo(HashSet()) { it.id }
                new.copy(row = new.row.copy(items = old.row.items + new.row.items.filter { it.id !in ids }))
            } + next.filter { it.key !in had }
        } else next = leading + next
        val to = when (page.state) {
            BrowsePage.State.Ready -> BrowsePage.State.Ready
            else -> if (next.isEmpty()) page.state else BrowsePage.State.Ready
        }
        shown.value = State(
            to, now.hero.ifEmpty { page.hero.take(PICTURES) }, next, if (said) 0 else page.missing.size, settled,
        )
    }

    private companion object {
        const val PICTURES = 8
    }
}

/** A grid's titles as they come, page after page. */
class GridModel(private val grid: TitleGrid, private val scope: CoroutineScope) {
    private val shown = MutableStateFlow(grid.shown)
    val state: StateFlow<TitleGrid.Shown> = shown.asStateFlow()
    private var job: Job? = null

    fun more() {
        if (job?.isActive == true || shown.value.done) return
        shown.value = shown.value.copy(loading = true)
        job = scope.launch {
            // A page can hold nothing new; the reader waits for one that does.
            do {
                val had = shown.value.items.size
                val got = grid.more()
                shown.value = got
            } while (!got.done && got.failure == null && got.items.size == had)
        }
    }
}

/** One category of a streaming service, page after page. */
class ServiceModel(private val titles: ServiceTitles, private val scope: CoroutineScope) {
    data class State(val shown: ServiceTitles.Shown = ServiceTitles.Shown(), val loading: Boolean = true)

    private val held = MutableStateFlow(State())
    val state: StateFlow<State> = held.asStateFlow()
    private var job: Job? = null

    fun more(films: Boolean = true, shows: Boolean = true) {
        val now = held.value.shown
        if (job?.isActive == true || !(films && !now.filmsDone || shows && !now.showsDone)) return
        job = scope.launch {
            do {
                val had = held.value.shown.together.size
                val got = titles.more(films, shows)
                held.value = State(got, loading = false)
            } while (got.failure == null && !got.done && got.together.size == had)
        }
    }
}

/**
 * What Discover has between its rows besides titles: the lists that come with the app. The Mac's
 * queue and critics' pick are not on the phone.
 */
class DiscoverModel(private val lists: BundledLists, private val scope: CoroutineScope) {
    data class State(
        val rows: List<CuratedList> = emptyList(),
        val shelf: List<CuratedList> = emptyList(),
        val awards: List<Award> = emptyList(),
        val studios: List<Brand> = emptyList(),
        val networks: List<Brand> = emptyList(),
    )

    private val shown = MutableStateFlow(State())
    val state: StateFlow<State> = shown.asStateFlow()
    val history = Awards(lists)

    /** The lists are read from the app itself, so they are there before the page's first titles. */
    fun load() {
        if (shown.value.awards.isNotEmpty()) return
        scope.launch {
            val all = lists.lists()
            shown.value = State(
                all.filter { it.isRow }, all.filter { !it.isRow }, lists.awards(),
                lists.brands(Brand.Kind.Studio).take(18), lists.brands(Brand.Kind.Network).take(18),
            )
        }
    }

    fun kept(id: String): CuratedList? = shown.value.let { s -> s.rows.firstOrNull { it.id == id } ?: s.shelf.firstOrNull { it.id == id } }
}

/**
 * "Top Picks for You" on Anime: others on each visit. What the next visit shows is made during this
 * one, so the row stands at once and doesn't change under who is looking at it.
 */
class AnimePicksModel(
    private val picker: AnimePicker,
    private val store: KeyStore,
    private val profile: String,
    private val scope: CoroutineScope,
) {
    private val shown = MutableStateFlow(emptyList<Meta>())
    val items: StateFlow<List<Meta>> = shown.asStateFlow()
    private var task: Job? = null
    private var visits = ShownPicks()

    fun load(
        tuning: AnimeTuning, watching: List<Meta>, finished: List<Meta>, hero: List<Meta>, seen: (Meta) -> Boolean,
    ) {
        if (task != null) return
        task = scope.launch {
            val taken = (hero + watching).mapTo(HashSet()) { it.id }
            val found = picker.picks(tuning, watching, finished, hero, seen = seen, shown = visits)
                .filter { it.id !in taken }
            if (found.isNotEmpty()) {
                shown.value = found
                visits = visits.show(found.map { it.name })
            }
        }
    }
}

/**
 * Notes what the profile does with titles, which its Discover is made from: each profile's apart,
 * kids' too, on this device alone.
 */
class TasteDesk(private val store: KeyStore, private val scope: CoroutineScope) {
    private var who: String? = null
    private var book = TasteBook(null)
    private var saving: Job? = null
    private val taught = HashSet<String>()

    fun enter(profile: String) {
        if (who == profile) return
        flush()
        who = profile
        book = TasteBook(store.string(TasteBook.key(profile)))
        taught.clear()
    }

    val taste: Taste get() = if (who == null) Taste() else book.taste()

    /** Without `makeup`, by the genres and the year its card says. */
    fun note(title: Meta, kind: TasteBook.Kind, makeup: TitleMakeup? = null, id: String = title.id) {
        if (who == null) return
        val genres = title.genres.ifEmpty { book.makeup(title.id)?.genres.orEmpty() }
        book.track(id, kind, makeup ?: TitleMakeup.ofCard(genres, title.releaseInfo))
        saving?.cancel()
        saving = scope.launch {
            delay(5_000)
            flush()
        }
    }

    /** Once for each title played, and once more when it was seen to its end. */
    fun played(title: Meta, done: Boolean) {
        val kind = if (done) TasteBook.Kind.WATCHED else TasteBook.Kind.PLAY
        if (who != null && taught.add("${title.id}|$kind")) note(title, kind)
    }

    /** Another film plays: what it teaches is counted anew. */
    fun began() = taught.clear()

    /** At once: the profile leaves, or the app does. */
    fun flush() {
        val who = who ?: return
        if (saving == null) return
        saving?.cancel()
        saving = null
        store.set(TasteBook.key(who), book.text())
    }
}

/** What the big picture says of its titles beyond what their lists did. */
class HeroDesk(
    /** A title's whole details. */
    private val meta: suspend (Meta) -> Meta?,
) {
    data class Facts(val length: String? = null, val genres: List<String> = emptyList(), val released: String? = null, val imdb: String? = null)

    private val shown = MutableStateFlow(emptyMap<String, Facts>())
    val facts: StateFlow<Map<String, Facts>> = shown.asStateFlow()

    /** A child sees no scores learnt for a grown-up: forgotten when the profile changes. */
    fun dropTheirs() { shown.value = emptyMap() }

    /** A child is shown no scores, as on a title's page. */
    suspend fun learn(title: Meta, isKid: Boolean) {
        if (title.id in shown.value) return
        val m = quietly { meta(title) } ?: return
        val score = m.imdbRating?.takeIf { !isKid && (it.toDoubleOrNull() ?: 0.0) > 0 }
        shown.value = shown.value + (title.id to Facts(m.runtime, m.genres, m.releaseInfo, score))
    }
}

/**
 * What the Catalogues page is narrowed to and what is pinned. `settings` reads a list the profile's
 * settings hold; `write` changes it.
 */
class CatalogueDesk(
    private val store: KeyStore,
    private val settings: (key: String) -> List<String>,
    private val write: (key: String, list: List<String>) -> Unit,
) {
    var pins = PinnedCatalogues(store)
        private set

    fun list(addons: List<kotlinx.serialization.json.JsonObject>, filter: CatalogueList.Filter): CatalogueList {
        val all = AddonCatalogue.of(addons)
        val pinned = settings(PINNED)
        val hidden = settings(HIDDEN).toSet()
        val list = CatalogueList(all, filter, pinned, hidden)
        // An addon that was filtered by has gone: everything again.
        val gone = filter.type != null && all.none { it.type == filter.type } || filter.addon != null && all.none { it.addon == filter.addon }
        return if (gone) CatalogueList(all, CatalogueList.Filter(filter.query), pinned, hidden) else list
    }

    fun pin(c: AddonCatalogue) = write(PINNED, flip(settings(PINNED), c.key))
    fun isHidden(c: AddonCatalogue): Boolean = c.key in settings(HIDDEN)
    fun hide(c: AddonCatalogue) = write(HIDDEN, flip(settings(HIDDEN), c.key))

    /** Past the next one there is to see: a pinned one of an addon that has gone keeps its place unseen. */
    fun move(c: AddonCatalogue, by: Int, seen: List<AddonCatalogue>) {
        val i = seen.indexOfFirst { it.key == c.key }
        val other = seen.getOrNull(i + by)?.key
        if (i < 0 || other == null) return
        var next = settings(PINNED)
        do {
            val before = next
            next = CatalogueList.move(next, c.key, by)
            val a = next.indexOf(c.key)
            val b = next.indexOf(other)
            val short = b >= 0 && if (by < 0) a > b else a < b
        } while (short && next != before)
        write(PINNED, next)
    }

    /** False when twelve are pinned already. */
    fun toggle(c: AddonCatalogue, section: PinnedCatalogues.Section): Boolean {
        pins = PinnedCatalogues(store)
        val now = pins.sections(c.key)
        val fits = pins.pin(c, if (section in now) now - section else now + section)
        if (fits) pins.save(store)
        return fits
    }

    private fun flip(list: List<String>, key: String) = if (key in list) list - key else list + key

    private companion object {
        const val PINNED = "catalogsPinned"
        const val HIDDEN = "catalogsHidden"
    }
}

/** Movies', Shows', Discover's and Anime's rows in the order the profile likes, kept on this device. */
class PageLooks(private val store: KeyStore) {
    fun load(page: String, profile: String): PageRows = PageRows.load(store, page, profile)
    fun save(rows: PageRows, page: String, profile: String) = rows.save(store, page, profile)
}
