package app.harbor.core.home

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.AddonCatalogue
import app.harbor.core.browse.AnimeCatalogs
import app.harbor.core.browse.BrowseFailure
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.CatalogueClient
import app.harbor.core.browse.HeroFeed
import app.harbor.core.browse.KeyStore
import app.harbor.core.browse.PinnedCatalogues
import app.harbor.core.browse.RowSpec
import app.harbor.core.browse.TitleGrid
import app.harbor.core.browse.gridOf
import app.harbor.core.browse.comesLater
import app.harbor.core.browse.row
import app.harbor.tv.Meta
import app.harbor.tv.metaOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/** A row of Home. A row of folders has `folders` and no titles. */
data class ShelfRow(
    val id: String,
    val title: String,
    /** The addon a row came from, shown beside its name where the name doesn't say it. */
    val addon: String? = null,
    val type: String = "movie",
    val items: List<Meta> = emptyList(),
    val ranked: Boolean = false,
    /** Shown whole, whatever other rows show. */
    val whole: Boolean = false,
    val folders: List<SourceFolder> = emptyList(),
) {
    val isFolders: Boolean get() = type == FOLDERS
    val isTracked: Boolean get() = id.startsWith("trakt-") || id.startsWith("simkl-")
    /** What the profile chose itself. */
    val isOwn: Boolean get() = isFolders || isTracked || id.startsWith("collection-") || id.startsWith("letterboxd-") || addon == tr("Pinned") || LaterHome.isLater(id)

    companion object { const val FOLDERS = "folders" }
}

/** A row Settings can arrange. */
data class HomeChoice(val key: String, val name: String, val addon: String? = null)

/** What Home shows; kept per profile so the next launch paints it before anything loads. */
data class HomeContent(
    val hero: List<Meta> = emptyList(),
    val rows: List<ShelfRow> = emptyList(),
) {
    val isEmpty: Boolean get() = rows.isEmpty()

    fun text(): String = JsonObject(
        mapOf(
            "hero" to JsonArray(hero.map(::json)),
            "rows" to JsonArray(
                // What was watched last is another by the next launch.
                rows.filter { !it.isFolders && it.id != Because.KEY }.map { r ->
                    JsonObject(
                        listOfNotNull(
                            "id" to JsonPrimitive(r.id), "title" to JsonPrimitive(r.title), r.addon?.let { "addon" to JsonPrimitive(it) },
                            "type" to JsonPrimitive(r.type), "items" to JsonArray(r.items.map(::json)),
                            "ranked" to JsonPrimitive(r.ranked), "whole" to JsonPrimitive(r.whole),
                        ).toMap(),
                    )
                },
            ),
        ),
    ).toString()

    companion object {
        fun key(profile: String) = "home.$profile"

        private fun json(m: Meta): JsonElement = JsonObject(
            listOfNotNull(
                "id" to m.id, "type" to m.type, "name" to m.name, m.poster?.let { "poster" to it }, m.background?.let { "background" to it },
                m.logo?.let { "logo" to it }, m.description?.let { "description" to it }, m.releaseInfo?.let { "releaseInfo" to it },
                m.imdbRating?.let { "imdbRating" to it }, m.released?.let { "released" to it },
            ).associate { it.first to JsonPrimitive(it.second) },
        )

        fun read(text: String?): HomeContent? {
            val o = text?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() } as? JsonObject ?: return null
            fun titles(e: JsonElement?) = (e as? JsonArray).orEmpty().mapNotNull(::metaOf).distinctBy { it.id }
            fun flag(r: JsonObject, k: String) = (r[k] as? JsonPrimitive)?.booleanOrNull ?: false
            return HomeContent(
                titles(o["hero"]),
                (o["rows"] as? JsonArray).orEmpty().mapNotNull { e ->
                    val r = e as? JsonObject ?: return@mapNotNull null
                    ShelfRow(
                        r["id"].string() ?: return@mapNotNull null, r["title"].string() ?: return@mapNotNull null, r["addon"].string(),
                        r["type"].string() ?: "movie", titles(r["items"]), flag(r, "ranked"), flag(r, "whole"),
                    )
                },
            )
        }
    }
}

/** What Home is made from, as it is at the moment of a load. */
data class HomeInputs(
    val profile: String,
    val browsing: Browsing,
    /** The addons' descriptors, switched-off ones left out. Without Stremio, the profile's own. */
    val addons: List<JsonObject> = emptyList(),
    /** The `home` document. */
    val home: JsonObject? = null,
    val settings: JsonObject? = null,
)

/** What changes what Home shows without loading it again. */
data class HomeFilters(
    /** Films seen and shows begun. */
    val seen: Set<String> = emptySet(),
    /** What only the title itself can be asked. */
    val watched: (Meta) -> Boolean = { false },
    val language: (String) -> String? = { null },
) {
    fun hides(t: Meta): Boolean = t.id in seen || t.imdb_id?.let { it in seen } == true || watched(t)
}

private fun JsonObject?.flag(k: String, or: Boolean = false): Boolean = (this?.get(k) as? JsonPrimitive)?.booleanOrNull ?: or

/**
 * Home's rows and big picture: what was kept shows first, then each load renews it. A row that
 * couldn't be had keeps what it showed. A child's Home has neither: it is the Kids page.
 */
class HomeModel(
    private val scope: CoroutineScope,
    private val store: KeyStore,
    private val anime: AnimeCatalogs? = null,
    private val client: CatalogueClient = CatalogueClient(),
    private val heroLists: ((Browsing) -> HeroLists)? = null,
    /** Trakt's and Simkl's rows as last read. */
    private val trackerRows: suspend () -> List<ShelfRow> = { emptyList() },
    /** The collections the profile put on Home, `collection-<id>` each. */
    private val collections: () -> List<ShelfRow> = { emptyList() },
    /** The row about what was watched last, as last read. */
    private val because: () -> ShelfRow? = { null },
) {
    data class State(
        val content: HomeContent = HomeContent(),
        val loading: Boolean = false,
        /** A load has finished. */
        val settled: Boolean = false,
        /** Nothing could be had and nothing was kept. */
        val failed: Boolean = false,
        val choices: List<HomeChoice> = emptyList(),
    )

    private val shown = MutableStateFlow(State())
    val state: StateFlow<State> = shown.asStateFlow()

    private var inputs: HomeInputs? = null
    private var filters = HomeFilters()
    private var who: String? = null
    /** The lists' rows; [mine] are the profile's own, which nobody has to be asked for. */
    private var all: List<ShelfRow> = emptyList()
    private var mine: List<ShelfRow> = emptyList()
    private var lists: List<HomeChoice> = emptyList()
    /** The rows the last load asked for: one that came back empty isn't asked for again by every change. */
    private var asked: Set<String> = emptySet()
    private var pool: List<List<Meta>> = emptyList()
    private var load: Job? = null
    private var specs: Map<String, RowSpec> = emptyMap()
    /** What came after a row's own titles, and where it goes on. */
    private var grown: Map<String, List<Meta>> = emptyMap()
    private val grows = HashMap<String, TitleGrid>()

    /** Loaf's own rows stand on it, not the addons' alone. */
    val curates: Boolean get() = inputs?.settings?.get("homeMode").string() != "classic"
    val arrangement: HomeArrangement get() = HomeArrangement.from(inputs?.home)

    /** What was kept of a profile, before anything can be asked for it. */
    fun stand(profile: String) {
        if (who == profile) return
        load?.cancel()
        who = profile
        inputs = null
        all = emptyList()
        mine = emptyList()
        lists = emptyList()
        asked = emptySet()
        pool = emptyList()
        grown = emptyMap()
        shown.value = State(HomeContent.read(store.string(HomeContent.key(profile))) ?: HomeContent())
    }

    /** What the next load or change leaves out. */
    fun filter(by: HomeFilters) { filters = by }

    fun load(next: HomeInputs) {
        load?.cancel()
        stand(next.profile)
        inputs = next
        if (next.browsing.isKid) {
            shown.value = State(settled = true)
            return
        }
        // What was kept stands in for a row that doesn't answer.
        if (all.isEmpty()) all = shown.value.content.rows
        shown.value = shown.value.copy(loading = true, failed = false)
        load = scope.launch { run(next) }
    }

    private class Asked(val key: String, val name: String, val addon: String?, val spec: RowSpec, val whole: Boolean)

    private suspend fun run(i: HomeInputs) = coroutineScope {
        val b = i.browsing
        val look = HomeArrangement.from(i.home)
        val curates = i.settings?.get("homeMode").string() != "classic"
        val had = all.associateBy { it.id }

        val curated = if (curates) b.homeRows().map { Asked(it.key, tr(it.title), null, it, it.key in CuratedHome.repeating) } else emptyList()
        val later = if (curates) b.homeLanguageRows(Words.current.language) else emptyList()
        val animeRows = if (curates && anime != null) b.homeAnime(anime) else emptyList()

        val catalogues = AddonCatalogue.of(i.addons).filter { it.key !in CuratedHome.leftOut && it.required.isEmpty() }
        val all2 = i.settings.flag("homeShowAllAddonRows")
        val fresh = if (all2 || !curates) catalogues.map { it.key }.toSet()
        else CuratedHome.fresh(
            catalogues.map { Triple(it.key, it.name, it.type) },
            curated.map { it.name to if (it.key.contains("-tv") || it.key.contains("series")) "series" else "movie" },
        )
        val pins = PinnedCatalogues(store)
        val pinned = catalogues.filter { PinnedCatalogues.Section.HOME in pins.sections(it.key) }
        val addon = (pinned + catalogues.filter { it.key in fresh && it !in pinned }).map { c ->
            Asked(c.key, c.name, if (c in pinned) tr("Pinned") else c.addon, c.row(client) { b.allowed(b.shown(it)) }, false)
        }
        val choices = (curated + later.map { Asked(it.key, tr(it.title), null, it, true) } +
            animeRows.map { Asked(it.key, tr(it.title), null, it, true) } + addon)
        val wanted = wanted(look, choices.map { it.key })
        asked = wanted
        specs = choices.associate { it.key to it.spec }
        // MyAnimeList answers a page at a time: its rows come once Home stands.
        val slow = animeRows.mapTo(HashSet()) { it.key }

        val feed = heroFeed(i.settings)
        val picked = async { heroLists?.let { h -> quietly { h(b).of(feed) } }.orEmpty() }
        fun shelf(a: Asked, items: List<Meta>?): ShelfRow? {
            val kept = items?.distinctBy { it.id }?.take(30)
            return when {
                kept == null -> had[a.key]
                kept.isEmpty() -> null
                else -> ShelfRow(a.key, a.name, a.addon, kept.first().type, kept, whole = a.whole || LaterHome.isLater(a.key))
            }
        }
        val lists = choices.filter { it.key in wanted && it.key !in slow }
            .map { a -> async { a to quietly { a.spec.fetch(1) } } }.awaitAll()
        val got = lists.mapNotNull { (a, items) -> shelf(a, items) }
        pool = picked.await()
        mine = own(i.profile)
        all = got + had.values.filter { it.id in slow && it.id in wanted }
        this@HomeModel.lists = choices.map { HomeChoice(it.key, it.name, it.addon) }
        grown = emptyMap()
        grows.clear()
        val failed = lists.isNotEmpty() && lists.all { it.second == null }
        publish(failed = failed && (mine + all).all { it.items.isEmpty() } && look.sources.isEmpty(), keep = !failed)
        // Arranged anew meanwhile, with a row nobody asked for.
        inputs?.takeIf { it !== i && misses(it) }?.let { load(it); return@coroutineScope }
        for (a in choices.filter { it.key in wanted && it.key in slow }) {
            val row = shelf(a, quietly { a.spec.fetch(1) }) ?: continue
            all = if (all.any { it.id == a.key }) all.map { if (it.id == a.key) row else it } else all + row
            publish()
        }
    }

    /** What the profile chose itself, besides its folders. */
    private suspend fun own(profile: String): List<ShelfRow> {
        val tracked = quietly { trackerRows() }.orEmpty()
        val list = MyList(store.string(MyList.key(profile))).titles
        val watchlist = if (list.isEmpty()) emptyList() else listOf(ShelfRow(MyList.ROW, tr("My Watchlist"), items = list, whole = true))
        return collections() + watchlist + tracked + listOfNotNull(because())
    }

    private fun folders(look: HomeArrangement) = look.sources.map { ShelfRow(it.key, it.title, type = ShelfRow.FOLDERS, folders = it.folders) }

    private fun wanted(look: HomeArrangement, keys: List<String>): Set<String> =
        look.ordered(keys).filter { it !in look.hidden && it !in NOT_ON_HOME }.take(MOST_ROWS).toSet()

    private fun misses(i: HomeInputs): Boolean = wanted(HomeArrangement.from(i.home), lists.map { it.key }).any { it !in asked }

    /** The profile's collections and its trackers' rows as they are now; nothing else is asked for. */
    fun ownChanged() {
        val i = inputs ?: return
        // A load reads them itself, as its last step.
        if (i.browsing.isKid || shown.value.loading) return
        scope.launch {
            val next = own(i.profile)
            if (inputs?.profile != i.profile || shown.value.loading || next == mine) return@launch
            mine = next
            publish()
        }
    }

    /** What comes after a row's own titles as its end comes near, to a hundred in all; the ten most watched stay ten. */
    fun more(row: String) {
        val now = shown.value.content.rows.firstOrNull { it.id == row } ?: return
        val spec = specs[row]?.takeIf { it.pages } ?: return
        if (now.ranked || now.items.size >= MOST_TITLES) return
        val grid = grows.getOrPut(row) { gridOf(spec) }
        if (grid.shown.loading || grid.shown.done) return
        scope.launch {
            val had = all.firstOrNull { it.id == row }?.items.orEmpty().mapTo(HashSet()) { it.id }
            do {
                val got = quietly { grid.more() } ?: return@launch
                if (grows[row] !== grid) return@launch
                val new = got.items.filter { it.id !in had }
                if (new.size > grown[row].orEmpty().size) {
                    grown = grown + (row to new)
                    return@launch publish(keep = false)
                }
            } while (!got.done && got.failure == null)
        }
    }

    /** A row's "View all"; null where there is nothing more than the row itself. */
    fun grid(row: String): TitleGrid? = specs[row]?.let(::gridOf)

    private fun heroFeed(settings: JsonObject?): HeroFeed =
        HeroFeed.entries.firstOrNull { it.name.equals(settings?.get("heroFeed").string(), true) } ?: HeroFeed.TRENDING

    private fun publish(failed: Boolean = false, keep: Boolean = true) {
        val i = inputs ?: return
        val choices = (folders(HomeArrangement.from(i.home)) + mine).map { HomeChoice(it.id, it.title) } + lists
        val rows = arranged(i)
        val content = HomeContent(hero(i, rows), rows)
        shown.value = State(content, loading = false, settled = true, failed = failed, choices = choices)
        // A whole Home is long to write out, and this is the thread that draws.
        if (keep && !content.isEmpty) store.setLater(HomeContent.key(i.profile)) { content.copy(rows = rows.map { it.copy(items = it.items.take(FIRST)) }).text() }
    }

    private fun fits(i: HomeInputs): (Meta) -> Boolean {
        val languages = i.browsing.options.homeLanguages
        val released = i.settings.flag("hideUnreleased")
        val now = i.browsing.clock.now()
        val hides = i.settings.flag("hideWatchedInCatalogs")
        return { t ->
            !(hides && filters.hides(t) || released && comesLater(t.released, t.releaseInfo, now)) &&
                (languages.isEmpty() || filters.language(t.id)?.let { it in languages } != false)
        }
    }

    /** The rows as the profile arranged them, without what it has seen when it asked for that. */
    private fun arranged(i: HomeInputs): List<ShelfRow> {
        val look = HomeArrangement.from(i.home)
        val fits = fits(i)
        val every = (folders(look) + mine + all).distinctBy { it.id }
        val byKey = every.associateBy { it.id }
        val rows = look.ordered(every.map { it.id }).filter { it !in look.hidden && it !in NOT_ON_HOME }.mapNotNull { key ->
            var row = byKey[key] ?: return@mapNotNull null
            look.renamed[key]?.let { row = row.copy(title = it) }
            if (!look.addonNames && row.addon != tr("Pinned")) row = row.copy(addon = null)
            if (row.isFolders) return@mapNotNull row
            // Trackers list a show once for each of its parts.
            val items = row.items.filter(fits).distinctBy { it.id }
            if (items.isEmpty()) null else row.copy(items = items, ranked = (key in look.numerals || row.ranked && key.startsWith("collection-")) && items.size >= 10)
        }
        return Because.place(finished(i, rows, look), look).map { r ->
            val after = grown[r.id].takeUnless { r.ranked } ?: return@map r
            r.copy(items = (r.items + after.filter(fits)).distinctBy { it.id }.take(MOST_TITLES))
        }
    }

    /** The curated Home: the first row leads as its Top 10, and no title stands in two rows. */
    private fun finished(i: HomeInputs, list: List<ShelfRow>, look: HomeArrangement): List<ShelfRow> {
        if (i.settings?.get("homeMode").string() == "classic") return list
        val rows = list.toMutableList()
        val at = rows.indexOfFirst { !it.isOwn }
        if (look.shows(HomeArrangement.Part.TOP_TEN) && at >= 0 && rows[at].items.size >= 10 && !rows[at].ranked) {
            val r = rows[at]
            val title = if (r.title.contains("top", true)) r.title else tr("Top 10 {name}", "name" to r.title)
            rows[at] = r.copy(title = title, items = r.items.take(10), ranked = true, whole = true)
        }
        val everyAddon = i.settings.flag("homeShowAllAddonRows")
        return CuratedHome.apart(
            rows, id = { r -> r.items.map { it.id } },
            whole = { it.isOwn || it.whole || it.ranked || everyAddon && !it.id.startsWith("tmdb-") && !it.id.startsWith("cinemeta-") },
        ) { r, seen -> r.copy(items = r.items.filter { it.id !in seen }) }
    }

    private fun hero(i: HomeInputs, rows: List<ShelfRow>): List<Meta> {
        val look = HomeArrangement.from(i.home)
        if (i.settings?.get("homeMode").string() == "classic" || !look.shows(HomeArrangement.Part.HERO)) return emptyList()
        val hides = i.settings.flag("hideWatchedInHero")
        val released = i.settings.flag("hideUnreleased")
        val now = i.browsing.clock.now()
        fun pick(lists: List<List<Meta>>) = heroTurns(lists, id = { it.id }) { m ->
            (m.background != null || m.id.startsWith("tt")) && !(hides && filters.hides(m)) && !(released && comesLater(m.released, m.releaseInfo, now))
        }
        // A row picked on Home itself, before what Settings say.
        val own = look.heroSource?.let { key -> (mine + all).firstOrNull { it.id == key } }?.let { pick(listOf(it.items)) }
        if (!own.isNullOrEmpty()) return own
        val picked = pick(pool)
        // Fewer slides rather than a row's titles, which nothing says can be watched yet.
        if (picked.isNotEmpty()) return picked
        val first = rows.firstOrNull { !it.isOwn } ?: rows.firstOrNull { !it.isFolders }
        return pick(listOf(first?.items.orEmpty())).ifEmpty { shown.value.content.hero }
    }

    /** A change to the arrangement or to what was seen shows at once; a row not asked for before is fetched. */
    fun arrange(home: JsonObject?, filters: HomeFilters = this.filters, settings: JsonObject? = inputs?.settings) {
        this.filters = filters
        val next = inputs?.copy(home = home, settings = settings) ?: return
        inputs = next
        if (next.browsing.isKid || shown.value.loading) return
        if (misses(next)) load(next) else publish()
    }

    companion object {
        /** MyAnimeList's newest and coming, and the cinemas': on the page they belong to, not on the phone's Home. */
        val NOT_ON_HOME = setOf("anime-new", "anime-upcoming", "tmdb-now-playing")
        private const val MOST_ROWS = 40
        private const val FIRST = 30
        private const val MOST_TITLES = 100
    }
}
