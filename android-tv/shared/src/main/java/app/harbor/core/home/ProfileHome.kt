package app.harbor.core.home

import app.harbor.core.base.readJson
import app.harbor.core.base.tr
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.KeyStore
import app.harbor.core.browse.ListedTitle
import app.harbor.core.browse.NetFetch
import app.harbor.core.browse.SimklItem
import app.harbor.core.browse.SimklShelves
import app.harbor.core.browse.SimklToday
import app.harbor.core.browse.TrackerShelf
import app.harbor.core.browse.TrackerShelves
import app.harbor.core.browse.get
import app.harbor.core.library.OtherIds
import app.harbor.core.library.People
import app.harbor.core.library.PeopleOptions
import app.harbor.core.library.PeopleStore
import app.harbor.core.library.SimklCache
import app.harbor.core.library.TrackerAccess
import app.harbor.core.library.TrackerLists
import app.harbor.tv.HARBOR_SERVICE
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.SIMKL_CLIENT_ID
import app.harbor.tv.Stremio
import app.harbor.tv.Tracker
import app.harbor.tv.Trackers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/* What Home of one profile needs from its sign-ins, and the ids its cards' titles go by elsewhere. */

/** Trakt and Simkl signed in as the profile is, to read from. */
class ProfileTrackers(private val trackers: Trackers, private val profile: String) : TrackerAccess {
    override suspend fun ask(t: Tracker, method: String, path: String, json: JsonObject?, form: List<Pair<String, String>>?): JsonElement? {
        check((t == Tracker.Trakt || t == Tracker.Simkl) && json == null && form == null && trackers.session(profile, t) != null) { "not signed in" }
        return readJson(checkNotNull(trackers.ask(profile, t, method, path)) { "unreachable" })
    }

    override fun username(t: Tracker): String? = trackers.session(profile, t)?.let { it.username.orEmpty() }
    override fun aniListUser(): Int? = null
}

/** The lists Home's big picture is taken from. Trakt's are asked with the profile's sign-in, and there are none without one. */
fun heroLists(browsing: Browsing, access: TrackerAccess, outside: Fetch = NetFetch) =
    HeroLists(browsing, { if (access.username(Tracker.Trakt) == null) null else access.ask(Tracker.Trakt, "GET", it) }, outside, SIMKL_CLIENT_ID)

/** The week's best known people, as the profile's language names them. */
fun peopleOf(browsing: Browsing, tmdbKey: String?, saved: PeopleStore) =
    People(PeopleOptions(tmdbKey, browsing.options.language.ifEmpty { "en" }, browsing.options.hideAdult, browsing.isKid), HARBOR_SERVICE, saved)

/** A page of one of Trakt's lists by its path, with its pictures. */
suspend fun traktTitles(path: String, access: TrackerAccess, browsing: Browsing): List<Meta> {
    if (access.username(Tracker.Trakt) == null) return emptyList()
    val rows = (access.ask(Tracker.Trakt, "GET", path) as? kotlinx.serialization.json.JsonArray).orEmpty().mapNotNull { it as? JsonObject }
    val listed = rows.mapNotNull { r ->
        // A list's line names the title inside it; trending and the like do too, "popular" is the title itself.
        val film = r["movie"] as? JsonObject
        val show = r["show"] as? JsonObject
        ListedTitle.trakt(film ?: show ?: r, film != null || show == null && "/movies" in path)
    }
    return browsing.allowed(browsing.shown(dressed(ListedTitle.once(listed), browsing)))
}

private suspend fun dressed(list: List<ListedTitle>, browsing: Browsing): List<Meta> =
    TrackerShelves.dressed(list, browsing.tmdb) { type, id -> Stremio.meta(emptyList(), type, id, "") }

/**
 * Trakt's and Simkl's rows on Home (TrackerRows.swift). Home opens with the ones it last had; they are asked for
 * once it stands, and at most every half hour.
 */
class TrackerRows(
    private val profile: String,
    private val access: TrackerAccess,
    private val store: KeyStore,
    private val lists: TrackerLists,
    private val outside: Fetch = NetFetch,
    private val now: () -> Long = System::currentTimeMillis,
) {
    private class Kept(val name: String, val rows: List<ShelfRow>)

    private var made: Pair<List<Any?>, Long>? = null
    private val today = SimklToday(now) { path ->
        val url = "https://data.simkl.in$path?client_id=$SIMKL_CLIENT_ID&app-name=harbor&app-version=1"
        quietly { outside.get(url, mapOf("User-Agent" to "Harbor")) }?.takeIf { it.ok }?.json
    }

    private fun kept(): Map<String, Kept> {
        val o = store.string("rows.$profile")?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() } as? JsonObject ?: return emptyMap()
        return o.mapNotNull { (k, v) ->
            val t = v as? JsonObject ?: return@mapNotNull null
            k to Kept(t["name"].string() ?: return@mapNotNull null, HomeContent.read(t["rows"].string())?.rows.orEmpty())
        }.toMap()
    }

    private fun keep(all: Map<String, Kept>) = store.set(
        "rows.$profile",
        JsonObject(all.mapValues { (_, k) -> JsonObject(mapOf("name" to JsonPrimitive(k.name), "rows" to JsonPrimitive(HomeContent(rows = k.rows).text()))) }).toString(),
    )

    /** As last read, where the sign-in is still the one they came with. */
    fun shelves(settings: JsonObject?): List<ShelfRow> {
        val simkl = SimklShelves.of(settings)
        val all = kept()
        return listOf(Tracker.Trakt, Tracker.Simkl).filter { it == Tracker.Trakt || simkl.on }.flatMap { t ->
            val k = all[t.key]?.takeIf { it.name == access.username(t) } ?: return@flatMap emptyList()
            k.rows.filter { t == Tracker.Trakt || simkl.shows(it.id) }.map { it.copy(title = tr(it.title), whole = true) }
        }
    }

    /** Asks again after half an hour, or for another sign-in, key or choice. True where something came. */
    suspend fun refresh(browsing: Browsing, settings: JsonObject?): Boolean = coroutineScope {
        if (browsing.isKid) return@coroutineScope false
        val want = SimklShelves.of(settings)
        val trakt = access.username(Tracker.Trakt)
        val simkl = if (want.on) access.username(Tracker.Simkl) else null
        if (trakt == null && simkl == null) return@coroutineScope false
        val of = listOf(trakt, simkl, want, browsing.tmdb.hasKey, browsing.options)
        if (made?.let { it.first == of && now() - it.second < HALF_HOUR } == true) return@coroutineScope false
        made = of to now()
        suspend fun dress(list: List<ListedTitle>) = dressed(list, browsing)
        val one = async {
            if (trakt == null) return@async emptyList()
            val ask: suspend (String) -> JsonElement? = { access.ask(Tracker.Trakt, "GET", it) }
            val watchlist = TrackerShelves.traktWatchlist(quietly { ask("/sync/watchlist?sort_by=added&sort_how=desc") })
            quietly { TrackerShelves.trakt(watchlist, browsing.clock, ask, ::dress) }.orEmpty()
        }
        val two = async {
            if (simkl == null) return@async null
            quietly {
                val items = lists.simklItems().items
                fun anime(status: String) = SimklCache.franchises(items.values.filter { it.isAnime && it.status == status }).map { it.meta }
                TrackerShelves.simkl(items.mapValues { it.value.item }, want, today, browsing.clock, ::anime, ::dress)
            }
        }
        val a = one.await()
        val z = two.await()
        val next = kept().toMutableMap()
        // Nothing at all is what it looks like when Trakt couldn't be asked.
        if (trakt != null && a.isNotEmpty()) next[Tracker.Trakt.key] = Kept(trakt, a.map(::row))
        if (simkl != null && z != null) next[Tracker.Simkl.key] = Kept(simkl, z.map(::row))
        if (a.isEmpty() && z == null) made = null
        else keep(next)
        a.isNotEmpty() || z != null
    }

    private fun row(s: TrackerShelf) = ShelfRow(s.key, s.name, type = if (s.isMovies) "movie" else "series", items = s.items, whole = true)

    private val SimklCache.Item.item: SimklItem get() = SimklItem(kind, title, status, year, added, poster, imdb, tmdb, mal, kitsu)

    private companion object { const val HALF_HOUR = 30 * 60_000L }
}

private fun SimklShelves.shows(key: String): Boolean = when (key) {
    "simkl-watching-shows" -> showsWatching
    "simkl-watching-anime" -> animeWatching
    "simkl-plantowatch-movies" -> moviesPlanned
    "simkl-plantowatch-shows" -> showsPlanned
    "simkl-plantowatch-anime" -> animePlanned
    "simkl-upcoming" -> upNext
    "simkl-trending" -> trending
    else -> true
}

/** The addons' id of a title a row names by TMDB's or an anime site's, kept once it is known: what is saved and watched goes by that. */
class KnownIds(private val store: KeyStore, private val ids: OtherIds) {
    private val known: MutableMap<String, String> = LinkedHashMap(
        (store.string(KEY)?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() } as? JsonObject).orEmpty()
            .mapNotNull { (k, v) -> v.string()?.let { k to it } }.toMap(),
    )

    /** Without asking anybody. */
    fun of(id: String): String? = synchronized(known) { known[id] }

    /** The other names known of these: a row may have a title by TMDB's number that was watched under IMDb's. */
    fun others(ids: Set<String>): Set<String> = synchronized(known) { known.entries.filter { it.value in ids }.mapTo(HashSet()) { it.key } }

    fun learn(id: String, other: String?) {
        if (other == null || other == id || !needs(id)) return
        val text = synchronized(known) {
            if (known.put(id, other) == other) return
            while (known.size > MOST) known.remove(known.keys.first())
            JsonObject(known.mapValues { JsonPrimitive(it.value) }).toString()
        }
        store.set(KEY, text)
    }

    /** The title as the addons know it, or as it came where that can't be found out. */
    suspend fun resolved(m: Meta): Meta {
        if (!needs(m.id)) return m
        val id = m.imdb_id?.takeIf { it.startsWith("tt") } ?: of(m.id) ?: ids.addonId(m.id) ?: return m
        learn(m.id, id)
        return if (id.startsWith("tt")) m.copy(id = id, imdb_id = id) else m.copy(id = id)
    }

    private companion object {
        const val KEY = "ids.known"
        const val MOST = 3_000
        fun needs(id: String) = listOf("tmdb:", "mal:", "anilist:").any { id.startsWith(it) }
    }
}
