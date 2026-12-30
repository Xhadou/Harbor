package app.harbor.core.browse

import app.harbor.core.base.trKey
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/* What Trakt and Simkl have for Home. */

/** A title as a tracker names it. */
data class ListedTitle(
    val name: String,
    val isMovie: Boolean,
    val year: Int? = null,
    val imdb: String? = null,
    val tmdb: Int? = null,
    val mal: Int? = null,
    val kitsu: Int? = null,
    val poster: String? = null,
    /** When it was put there. */
    val date: Long? = null,
) {
    val tmdbId: String? get() = tmdb?.let { "tmdb:${if (isMovie) "movie" else "tv"}:$it" }
    /** Every id it is known by here. */
    val ids: List<String> get() = listOfNotNull(imdb, tmdbId, mal?.let { "mal:$it" }, kitsu?.let { "kitsu:$it" })
    val id: String? get() = ids.firstOrNull()
    val isAnime: Boolean get() = mal != null || kitsu != null

    /** As it stands, without asking anyone; null when nothing could be opened with it. */
    val meta: Meta?
        get() = id?.let {
            Meta(
                id = it, type = if (isMovie) "movie" else "series", name = name,
                poster = poster ?: imdb?.let { i -> "https://images.metahub.space/poster/small/$i/img" }, releaseInfo = year?.toString(), imdb_id = imdb,
            )
        }

    companion object {
        /** Trakt's own shape: its name, year and numbers. */
        fun trakt(o: JsonObject?, isMovie: Boolean, date: String? = null): ListedTitle? {
            val name = o?.content("title") ?: return null
            val ids = o.obj("ids")
            return ListedTitle(name, isMovie, o.int("year"), imdbId(ids?.content("imdb")), ids?.int("tmdb"), date = date?.let(::dateMs))
        }

        fun imdbId(s: String?): String? = s?.takeIf { Regex("tt\\d+").matches(it) }

        fun once(all: List<ListedTitle>): List<ListedTitle> {
            val seen = HashSet<String>()
            return all.filter { t -> t.id?.let(seen::add) == true }
        }
    }
}

/** A row for Home. Its name is in English. */
data class TrackerShelf(val key: String, val name: String, val isMovies: Boolean, val items: List<Meta>)

/** Which of Simkl's rows Settings ask for. */
data class SimklShelves(
    val on: Boolean, val upNext: Boolean, val trending: Boolean, val moviesPlanned: Boolean, val showsWatching: Boolean,
    val showsPlanned: Boolean, val animeWatching: Boolean, val animePlanned: Boolean,
) {
    companion object {
        val fields = setOf("simklHomeRailsEnabled", "simklUpNextRailEnabled", "simklTrendingRailEnabled", "simklGranularFilters")

        fun of(settings: JsonObject?): SimklShelves {
            fun flag(k: String) = settings?.bool(k) ?: false
            val lists = settings?.obj("simklGranularFilters")
            fun wants(kind: String, list: String) = lists?.obj(kind)?.bool(list) ?: true
            return SimklShelves(
                flag("simklHomeRailsEnabled"), flag("simklUpNextRailEnabled"), flag("simklTrendingRailEnabled"), wants("movies", "plantowatch"),
                wants("shows", "watching"), wants("shows", "plantowatch"), wants("anime", "watching"), wants("anime", "plantowatch"),
            )
        }
    }
}

/** One title of the profile's Simkl list. */
data class SimklItem(
    val kind: String, val title: String, val status: String, val year: Int? = null, val added: String? = null, val poster: String? = null,
    val imdb: String? = null, val tmdb: Int? = null, val mal: Int? = null, val kitsu: Int? = null,
) {
    val isMovie: Boolean get() = kind == "movie"
    /** A film with an anime site's number is an anime film. */
    val isAnime: Boolean get() = kind == "anime" || isMovie && (mal != null || kitsu != null)

    val listed: ListedTitle
        get() = ListedTitle(
            title, isMovie, year, imdb, tmdb, if (isAnime) mal else null, if (isAnime) kitsu else null,
            poster?.let(SimklRows::picture), added?.let(::dateMs),
        )
}

object SimklRows {
    fun picture(p: String) = "https://simkl.in/posters/${p}_m.jpg"

    /** The titles with this status that fit, the newest on the list first. */
    fun listed(items: Map<String, SimklItem>, status: String, fits: (SimklItem) -> Boolean): List<SimklItem> =
        items.toSortedMap().values.filter { it.status == status && fits(it) }.sortedByDescending { it.added.orEmpty() }

    fun films(items: Map<String, SimklItem>, status: String) = listed(items, status) { it.isMovie && !it.isAnime }.map { it.listed }
    fun shows(items: Map<String, SimklItem>, status: String) = listed(items, status) { it.kind == "show" }.map { it.listed }

    /** The shows on the list with an episode from today to a month ahead, the soonest first. */
    fun upNext(items: Map<String, SimklItem>, pages: List<JsonElement>, now: Long, today: Long): List<ListedTitle> {
        val sorted = items.toSortedMap().entries
        fun book(id: (SimklItem) -> String?): Map<String, String> {
            val out = HashMap<String, String>()
            for ((k, i) in sorted) id(i)?.let { out.putIfAbsent(it, k) }
            return out
        }
        val imdb = book { it.imdb }
        val tmdb = book { if (it.isMovie) null else it.tmdb?.toString() }
        val mal = book { it.mal?.toString() }
        val kitsu = book { it.kitsu?.toString() }
        val airing = mutableListOf<Pair<Long, String>>()
        for (page in pages) {
            val shows = page.obj()?.obj("metadata")
            for (e in page.obj()?.arr("calendar").orEmpty()) {
                val o = e.obj() ?: continue
                val n = o.int("simkl_id")?.takeIf { it > 0 } ?: continue
                val number = n.toString()
                val show = shows?.obj(number) ?: continue
                val at = o.content("date")?.let(::dateMs) ?: continue
                if (at < today || at > now + 30 * DAY_MS) continue
                val ids = show.obj("ids")
                val mine = number.takeIf { it in items } ?: ids?.content("imdb")?.let { imdb[it] } ?: ids?.content("tmdb")?.let { tmdb[it] }
                    ?: ids?.content("mal")?.let { mal[it] } ?: ids?.content("kitsu")?.let { kitsu[it] }
                val i = mine?.let { items[it] } ?: continue
                if (i.isMovie || i.status != "watching" && i.status != "plantowatch") continue
                airing.add(at to mine.orEmpty())
            }
        }
        return airing.sortedBy { it.first }.distinctBy { it.second }.map { items.getValue(it.second).listed }
    }
}

/**
 * Simkl's day, open to all: what is trending, and what airs in the month ahead. Kept a while, as
 * neither changes by the minute. `open` reads one of Simkl's public paths, null when it can't.
 */
class SimklToday(private val now: () -> Long = System::currentTimeMillis, private val open: suspend (String) -> JsonElement?) {
    private val kept = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, JsonElement>>()

    fun clear() = kept.clear()

    private suspend fun page(path: String, minutes: Int): JsonElement? {
        val k = kept[path]
        if (k != null && now() - k.first < minutes * 60_000L) return k.second
        val p = open(path) ?: return k?.second
        kept[path] = now() to p
        return p
    }

    suspend fun trending(): List<ListedTitle> = trending(page("/discover/trending/today_100.json", 60))

    suspend fun airing(): List<JsonElement> = listOfNotNull(page("/calendar/v2/tv.json", 30), page("/calendar/v2/anime.json", 30))

    companion object {
        /** A show, a film and an anime in turn. */
        fun trending(page: JsonElement?): List<ListedTitle> {
            val lists = listOf("tv", "movies", "anime").map { it to page.obj()?.arr(it).orEmpty() }
            return (0 until lists.maxOf { it.second.size }).flatMap { i ->
                lists.mapNotNull { (kind, list) ->
                    val o = list.getOrNull(i)?.obj() ?: return@mapNotNull null
                    val name = o.content("title") ?: return@mapNotNull null
                    val ids = o.obj("ids")
                    val film = kind == "movies" || kind == "anime" && o.content("anime_type") == "movie"
                    ListedTitle(
                        name, film, o.content("release_date")?.split('/')?.lastOrNull()?.toIntOrNull(), ListedTitle.imdbId(ids?.content("imdb")),
                        ids?.int("tmdb"), if (kind == "anime") ids?.int("mal") else null, if (kind == "anime") ids?.int("kitsu") else null,
                        o.content("poster")?.let(SimklRows::picture),
                    )
                }
            }
        }
    }
}

object TrackerShelves {
    private const val PER_SHELF = 24

    /**
     * The titles with their pictures: TMDB's, or Cinemeta's without a key (`cinemeta` reads one
     * title there). An anime keeps the tracker's own. One without a poster is left out.
     */
    suspend fun dressed(list: List<ListedTitle>, tmdb: TmdbBrowse, cinemeta: suspend (type: String, imdb: String) -> Meta?): List<Meta> =
        list.chunked(8).flatMap { some -> coroutineScope { some.map { async { dress(it, tmdb, cinemeta) } }.awaitAll() } }
            .filterNotNull().filter { it.poster != null }

    private suspend fun dress(t: ListedTitle, tmdb: TmdbBrowse, cinemeta: suspend (String, String) -> Meta?): Meta? {
        val m = t.meta ?: return null
        if (t.isAnime && t.poster != null) return m
        val kind = if (t.isMovie) "movie" else "tv"
        if (tmdb.hasKey && t.tmdb != null) {
            val found = quietly { tmdb.get("$kind/${t.tmdb}") }?.let { titleMeta(it, kind) }
            if (found?.poster != null) return m.copy(
                poster = found.poster, background = found.background, description = found.description, imdbRating = found.imdbRating,
                releaseInfo = found.releaseInfo ?: m.releaseInfo,
            )
        }
        val full = t.imdb?.let { imdb -> quietly { cinemeta(m.type, imdb) } }
        return if (full?.poster != null) full else m
    }

    private suspend fun <T> quietly(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    /** The watchlist as Trakt answers it (`/sync/watchlist?sort_by=added&sort_how=desc`). */
    fun traktWatchlist(answer: JsonElement?): List<ListedTitle> = answer.arr().orEmpty().mapNotNull { e ->
        val r = e.obj() ?: return@mapNotNull null
        val type = r.content("type")
        if (type != "movie" && type != "show") return@mapNotNull null
        ListedTitle.trakt(r.obj(type), type == "movie", r.content("listed_at"))
    }

    /** Trakt's rows; one with fewer than four titles isn't worth its place. `ask` reads one of Trakt's paths signed in. */
    suspend fun trakt(
        watchlist: List<ListedTitle>, clock: BrowseClock, ask: suspend (path: String) -> JsonElement?,
        dress: suspend (List<ListedTitle>) -> List<Meta>,
    ): List<TrackerShelf> = coroutineScope {
        suspend fun plain(path: String, movie: Boolean, key: String? = null): List<ListedTitle> =
            quietly { ask(path) }.arr().orEmpty().mapNotNull { e -> ListedTitle.trakt(if (key == null) e.obj() else e.obj()?.obj(key), movie) }
        val upcoming = async { plain("/calendars/my/shows/${clock.utcDate()}/14", false, "show") }
        val films = async { plain("/recommendations/movies?limit=40&ignore_collected=true", true) }
        val shows = async { plain("/recommendations/shows?limit=40&ignore_collected=true", false) }
        listOf(
            Shelf("trakt-watchlist", trKey("Your Trakt Watchlist"), watchlist.firstOrNull()?.isMovie ?: true, watchlist),
            Shelf("trakt-upcoming", trKey("Up Next on Trakt"), false, ListedTitle.once(upcoming.await())),
            Shelf("trakt-recs-movies", trKey("Trakt Recommends: Movies"), true, films.await()),
            Shelf("trakt-recs-shows", trKey("Trakt Recommends: Series"), false, shows.await()),
        ).mapNotNull { s ->
            val items = dress(s.list.take(PER_SHELF))
            if (items.size >= 4) TrackerShelf(s.key, s.name, s.films, items) else null
        }
    }

    private class Shelf(val key: String, val name: String, val films: Boolean, val list: List<ListedTitle>)

    /**
     * Simkl's rows, as Settings ask for them. `anime` gives the anime of a status with their seasons
     * standing as one.
     */
    suspend fun simkl(
        items: Map<String, SimklItem>, want: SimklShelves, today: SimklToday, clock: BrowseClock,
        anime: (status: String) -> List<Meta>, dress: suspend (List<ListedTitle>) -> List<Meta>,
    ): List<TrackerShelf> {
        if (!want.on) return emptyList()
        val out = mutableListOf<TrackerShelf>()
        fun add(key: String, name: String, items: List<Meta>, films: Boolean = false, least: Int = 1) {
            if (items.size >= least) out.add(TrackerShelf(key, name, films, items))
        }
        suspend fun some(list: List<ListedTitle>) = dress(list.take(PER_SHELF))
        fun seen(list: List<Meta>) = list.filter { it.poster != null }.take(PER_SHELF)
        if (want.showsWatching) add("simkl-watching-shows", trKey("Watching TV Shows on Simkl"), some(SimklRows.shows(items, "watching")))
        if (want.animeWatching) add("simkl-watching-anime", trKey("Watching Anime on Simkl"), seen(anime("watching")))
        if (want.moviesPlanned) add("simkl-plantowatch-movies", trKey("Plan to Watch Movies on Simkl"), some(SimklRows.films(items, "plantowatch")), films = true)
        if (want.showsPlanned) add("simkl-plantowatch-shows", trKey("Plan to Watch TV Shows on Simkl"), some(SimklRows.shows(items, "plantowatch")))
        if (want.animePlanned) add("simkl-plantowatch-anime", trKey("Plan to Watch Anime on Simkl"), seen(anime("plantowatch")))
        if (want.upNext) {
            val wall = clock.wall()
            val next = SimklRows.upNext(items, today.airing(), clock.now(), clock.start(wall.year, wall.month, wall.day))
            add("simkl-upcoming", trKey("Up Next on Simkl"), some(next))
        }
        if (want.trending) {
            val list = today.trending()
            add("simkl-trending", trKey("Simkl Trending Today"), some(list), films = list.firstOrNull()?.isMovie ?: false, least = 4)
        }
        return out
    }
}

/** What of the profile's library can go to Trakt. */
class WatchlistMove(items: List<Pair<String, String>>) {
    val films = mutableListOf<JsonObject>()
    val shows = mutableListOf<JsonObject>()
    var anime = 0
        private set
    val count: Int get() = films.size + shows.size

    /** `items` are (id, type). */
    init {
        val seen = HashSet<String>()
        for ((id, type) in items) {
            if (id.isEmpty() || !seen.add(id)) continue
            if (Regex("(kitsu|mal|anilist|anidb):.*").matches(id)) {
                anime++
                continue
            }
            val parts = id.split(':')
            val ids = if (Regex("tt\\d+").matches(id)) JsonObject(mapOf("imdb" to JsonPrimitive(id)))
            else JsonObject(mapOf("tmdb" to JsonPrimitive(parts.takeIf { it[0] == "tmdb" && it.size > 2 }?.get(2)?.toIntOrNull() ?: continue)))
            if (type in listOf("series", "tv", "channel")) shows.add(ids) else films.add(ids)
        }
    }

    companion object {
        /** Why Trakt wouldn't, and the number the words may ask for. */
        fun words(e: Throwable): Pair<String, Int> {
            val status = (e as? BrowseFailure.Refused)?.status
                ?: return trKey("Couldn't reach Trakt. Check your connection and try again.") to 0
            return when {
                status == 401 -> trKey("Trakt sign-in expired. Reconnect Trakt in settings and try again.")
                status == 403 || status == 423 -> trKey("Trakt rejected the request (account locked or permission denied).")
                status == 420 -> trKey("Trakt account limit reached. Upgrade to Trakt VIP or trim your watchlist.")
                status == 429 -> trKey("Trakt is rate-limiting. Wait a minute and try again.")
                status >= 500 -> trKey("Trakt is having server trouble (HTTP {n}). Try again shortly.")
                else -> trKey("Trakt rejected the request (HTTP {n}).")
            } to status
        }
    }
}
