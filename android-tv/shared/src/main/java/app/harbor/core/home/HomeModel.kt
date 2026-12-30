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
    val isOwn: Boolean get() = isFolders || isTracked || id.startsWith("collection-") || addon == tr("Pinned") || LaterHome.isLater(id)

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
                rows.filter { !it.isFolders }.map { r ->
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
            fun titles(e: JsonElement?) = (e as? JsonArray).orEmpty().mapNotNull(::metaOf)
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
    val language: (String) -> String? = { null },
)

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
    private var all: List<ShelfRow> = emptyList()
    private var pool: List<List<Meta>> = emptyList()
    private var load: Job? = null
    private var specs: Map<String, RowSpec> = emptyMap()

    val arrangement: HomeArrangement get() = HomeArrangement.from(inputs?.home)

    fun load(next: HomeInputs) {
        load?.cancel()
        if (inputs?.profile != next.profile) {
            all = emptyList()
            pool = emptyList()
            shown.value = State(HomeContent.read(store.string(HomeContent.key(next.profile))) ?: HomeContent())
        }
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
        val wanted = look.ordered(choices.map { it.key }).filter { it !in look.hidden }.take(MOST_ROWS).toSet()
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
        val folders = look.sources.map { s ->
            ShelfRow(s.key, s.title, type = ShelfRow.FOLDERS, folders = s.folders)
        }
        val tracked = quietly { trackerRows() }.orEmpty()
        val mine = MyList(store.string(MyList.key(i.profile))).titles
        val watchlist = if (mine.isEmpty()) emptyList() else listOf(ShelfRow(MyList.ROW, tr("My Watchlist"), items = mine, whole = true))

        all = folders + watchlist + tracked + got + had.values.filter { it.id in slow && it.id in wanted }
        pool = picked.await()
        val failed = lists.isNotEmpty() && lists.all { it.second == null }
        publish(
            choices = (folders + watchlist + tracked).map { HomeChoice(it.id, it.title) } + choices.map { HomeChoice(it.key, it.name, it.addon) },
            failed = failed && all.all { it.items.isEmpty() && !it.isFolders },
            keep = !failed,
        )
        for (a in choices.filter { it.key in wanted && it.key in slow }) {
            val row = shelf(a, quietly { a.spec.fetch(1) }) ?: continue
            all = if (all.any { it.id == a.key }) all.map { if (it.id == a.key) row else it } else all + row
            publish()
        }
    }

    /** A row's "View all"; null where there is nothing more than the row itself. */
    fun grid(row: String): TitleGrid? = specs[row]?.let(::gridOf)

    private fun heroFeed(settings: JsonObject?): HeroFeed =
        HeroFeed.entries.firstOrNull { it.name.equals(settings?.get("heroFeed").string(), true) } ?: HeroFeed.TRENDING

    private fun publish(choices: List<HomeChoice> = shown.value.choices, failed: Boolean = false, keep: Boolean = true) {
        val i = inputs ?: return
        val rows = arranged(i)
        val content = HomeContent(hero(i, rows), rows)
        shown.value = State(content, loading = false, settled = true, failed = failed, choices = choices)
        if (keep && !content.isEmpty) store.set(HomeContent.key(i.profile), content.text())
    }

    private fun fits(i: HomeInputs): (Meta) -> Boolean {
        val languages = i.browsing.options.homeLanguages
        val released = i.settings.flag("hideUnreleased")
        val now = i.browsing.clock.now()
        val seen = if (i.settings.flag("hideWatchedInCatalogs")) filters.seen else emptySet()
        return { t ->
            !(t.id in seen || released && comesLater(t.released, t.releaseInfo, now)) &&
                (languages.isEmpty() || filters.language(t.id)?.let { it in languages } != false)
        }
    }

    /** The rows as the profile arranged them, without what it has seen when it asked for that. */
    private fun arranged(i: HomeInputs): List<ShelfRow> {
        val look = HomeArrangement.from(i.home)
        val fits = fits(i)
        val byKey = all.associateBy { it.id }
        val rows = look.ordered(all.map { it.id }).filter { it !in look.hidden }.mapNotNull { key ->
            var row = byKey[key] ?: return@mapNotNull null
            look.renamed[key]?.let { row = row.copy(title = it) }
            if (!look.addonNames && row.addon != tr("Pinned")) row = row.copy(addon = null)
            if (row.isFolders) return@mapNotNull row
            val items = row.items.filter(fits)
            if (items.isEmpty()) null else row.copy(items = items, ranked = key in look.numerals && items.size >= 10)
        }
        return finished(i, rows, look)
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
        val seen = if (i.settings.flag("hideWatchedInHero")) filters.seen else emptySet()
        val released = i.settings.flag("hideUnreleased")
        val now = i.browsing.clock.now()
        fun pick(lists: List<List<Meta>>) = heroTurns(lists, id = { it.id }) { m ->
            (m.background != null || m.id.startsWith("tt")) && m.id !in seen && !(released && comesLater(m.released, m.releaseInfo, now))
        }
        // A row picked on Home itself, before what Settings say.
        val own = look.heroSource?.let { key -> all.firstOrNull { it.id == key } }?.let { pick(listOf(it.items)) }
        if (!own.isNullOrEmpty()) return own
        val picked = pick(pool)
        if (picked.size >= 4) return picked
        val first = rows.firstOrNull { !it.isOwn } ?: rows.firstOrNull { !it.isFolders }
        return pick(listOf(first?.items.orEmpty())).ifEmpty { shown.value.content.hero }
    }

    /** A change to the arrangement or to what was seen shows at once; a row not asked for before is fetched. */
    fun arrange(home: JsonObject?, filters: HomeFilters = this.filters) {
        val i = inputs ?: return
        val next = i.copy(home = home)
        inputs = next
        this.filters = filters
        if (next.browsing.isKid || shown.value.loading) return
        val look = HomeArrangement.from(home)
        val have = all.mapTo(HashSet()) { it.id }
        val missing = look.ordered(shown.value.choices.map { it.key }).filter { it !in look.hidden }.take(MOST_ROWS).any { it !in have }
        val sources = look.sources.map { it.key } != all.filter { it.isFolders }.map { it.id }
        if (missing || sources) load(next) else publish()
    }

    private companion object {
        const val MOST_ROWS = 40
    }
}
