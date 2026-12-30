package app.harbor.core.home

import app.harbor.core.browse.Browsing
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.HeroFeed
import app.harbor.core.browse.get
import app.harbor.tv.Meta
import app.harbor.tv.metaOf
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/* What fills Home's big picture, and what is said there of a title. */

/** The first title of each list that `may` stand there, then each list's next, until there are enough. */
fun <T> heroTurns(lists: List<List<T>>, most: Int = 4, id: (T) -> String, may: (T) -> Boolean = { true }): List<T> {
    val seen = HashSet<String>()
    val left = lists.map { ArrayDeque(it) }
    val out = mutableListOf<T>()
    while (out.size < most && left.any { it.isNotEmpty() }) {
        for (list in left) {
            if (out.size >= most) break
            while (list.isNotEmpty()) {
                val t = list.removeFirst()
                if (may(t) && seen.add(id(t))) { out.add(t); break }
            }
        }
    }
    return out
}

/** When, how long and what kind, in that order. */
fun heroFacts(whenOut: String?, length: String?, genres: List<String>): List<String> {
    val kinds = genres.map { it.trim() }.filter { it.isNotEmpty() }.take(2).joinToString(", ")
    return listOfNotNull(whenOut?.trim(), length?.trim(), kinds).filter { it.isNotEmpty() }
}

/** A list of what is watched most, and a title's place in it. */
data class HeroPlace(val list: List_, val number: Int) {
    enum class List_(val label: String) { TMDB("TMDB"), TRAKT("Trakt"), SIMKL("Simkl"), CINEMETA("Cinemeta") }
}

/** Today's lists, best first, by the ids each gives its titles. */
data class HeroPlaces(
    val films: Map<HeroPlace.List_, List<String>> = emptyMap(),
    val shows: Map<HeroPlace.List_, List<String>> = emptyMap(),
) {
    /** Where a title stands, known by any of `ids`. */
    fun of(ids: Set<String>, movie: Boolean): List<HeroPlace> = HeroPlace.List_.entries.mapNotNull { l ->
        val at = (if (movie) films else shows)[l]?.indexOfFirst { it in ids } ?: -1
        if (at < 0) null else HeroPlace(l, at + 1)
    }

    companion object {
        /** The place said over the title: the chosen source's own, else the first list that has it, to the twentieth. */
        fun first(places: List<HeroPlace>, feed: HeroFeed): HeroPlace? {
            val own = when (feed) {
                HeroFeed.TRAKT -> HeroPlace.List_.TRAKT
                HeroFeed.SIMKL -> HeroPlace.List_.SIMKL
                else -> HeroPlace.List_.TMDB
            }
            return (listOfNotNull(places.firstOrNull { it.list == own }) + places).firstOrNull { it.number <= 20 }
        }
    }
}

/** `ask` is a signed-in Trakt request by its path; `outside` reaches Simkl's public list. */
class HeroLists(
    private val browsing: Browsing,
    private val ask: suspend (path: String) -> JsonElement?,
    private val outside: Fetch,
    private val simklClientId: String,
) {
    /** The lists a feed's titles are taken from by turns; empty leaves Home's own rows. */
    suspend fun of(feed: HeroFeed): List<List<Meta>> = coroutineScope {
        val tmdb = browsing.tmdb
        when (feed) {
            HeroFeed.CLASSIC -> emptyList()
            HeroFeed.TRENDING -> if (!tmdb.hasKey) {
                listOf("movie" to null, "series" to null, "movie" to "Drama", "movie" to "Comedy")
                    .map { (type, genre) -> async { browsing.shown(quietly { browsing.cinemeta.top(type, genre) }.orEmpty()) } }.awaitAll()
            } else {
                (0..3).map { i ->
                    async {
                        val found = quietly {
                            when (i) {
                                0 -> tmdb.trending("movie")
                                1 -> tmdb.trending("tv")
                                2 -> tmdb.movies("now_playing")
                                else -> tmdb.shows("on_the_air")
                            }
                        }.orEmpty()
                        val only = browsing.options.homeLanguages
                        found.filter { t -> !t.adult && t.meta.background != null && (only.isEmpty() || t.language?.let { it in only } != false) }
                            .map { it.meta }
                    }
                }.awaitAll()
            }
            HeroFeed.TRAKT -> tracked(HeroPlace.List_.TRAKT).let { listOf(it.first, it.second) }
            HeroFeed.SIMKL -> tracked(HeroPlace.List_.SIMKL).let { listOf(it.first, it.second) }
        }
    }

    private suspend fun tracked(list: HeroPlace.List_): Pair<List<Meta>, List<Meta>> = coroutineScope {
        if (list == HeroPlace.List_.TRAKT) {
            val films = async { trakt(quietly { ask("/movies/trending?extended=full&limit=20") }, "movie") }
            val shows = async { trakt(quietly { ask("/shows/trending?extended=full&limit=20") }, "show") }
            films.await() to shows.await()
        } else {
            val url = "https://data.simkl.in/discover/trending/today_100.json?client_id=$simklClientId&app-name=harbor&app-version=1"
            val o = quietly { outside.get(url, mapOf("User-Agent" to "Harbor")) }?.takeIf { it.ok }?.json as? JsonObject
            simkl(o?.get("movies"), "movie") to simkl(o?.get("tv"), "series")
        }
    }

    private fun JsonElement?.text() = (this as? JsonPrimitive)?.content?.takeIf { it.isNotBlank() && it != "null" }

    private fun title(id: String, type: String, name: String, year: String?) = metaOf(
        JsonObject(
            listOfNotNull("id" to id, "type" to type, "name" to name, year?.let { "releaseInfo" to it })
                .associate { it.first to JsonPrimitive(it.second) },
        ),
    )

    private fun trakt(answer: JsonElement?, kind: String): List<Meta> = (answer as? JsonArray).orEmpty().mapNotNull { e ->
        val t = (e as? JsonObject)?.get(kind) as? JsonObject ?: return@mapNotNull null
        val name = t["title"].text() ?: return@mapNotNull null
        val ids = t["ids"] as? JsonObject
        val id = ids?.get("imdb").text()?.takeIf { it.startsWith("tt") }
            ?: ids?.get("tmdb").text()?.let { "tmdb:${if (kind == "movie") "movie" else "tv"}:$it" } ?: return@mapNotNull null
        title(id, if (kind == "movie") "movie" else "series", name, t["year"].text())
    }

    private fun simkl(list: JsonElement?, type: String): List<Meta> = (list as? JsonArray).orEmpty().take(20).mapNotNull { e ->
        val t = e as? JsonObject ?: return@mapNotNull null
        val name = t["title"].text() ?: return@mapNotNull null
        val ids = t["ids"] as? JsonObject
        val id = ids?.get("imdb").text()?.takeIf { it.startsWith("tt") }
            ?: ids?.get("tmdb").text()?.let { "tmdb:${if (type == "movie") "movie" else "tv"}:$it" } ?: return@mapNotNull null
        title(id, type, name, t["release_date"].text()?.takeLast(4))
    }

    /** Today's lists of what is watched most, from every source that answers. */
    suspend fun places(): HeroPlaces = coroutineScope {
        val tmdb = browsing.tmdb
        val films = async { if (tmdb.hasKey) quietly { tmdb.trending("movie", today = true) }.orEmpty().map { it.meta.id } else emptyList() }
        val shows = async { if (tmdb.hasKey) quietly { tmdb.trending("tv", today = true) }.orEmpty().map { it.meta.id } else emptyList() }
        val trakt = async { tracked(HeroPlace.List_.TRAKT) }
        val simkl = async { tracked(HeroPlace.List_.SIMKL) }
        val topFilms = async { quietly { browsing.cinemeta.top("movie") }.orEmpty().map { it.id } }
        val topShows = async { quietly { browsing.cinemeta.top("series") }.orEmpty().map { it.id } }
        HeroPlaces(
            mapOf(HeroPlace.List_.TMDB to films.await(), HeroPlace.List_.TRAKT to trakt.await().first.map { it.id }, HeroPlace.List_.SIMKL to simkl.await().first.map { it.id }, HeroPlace.List_.CINEMETA to topFilms.await()),
            mapOf(HeroPlace.List_.TMDB to shows.await(), HeroPlace.List_.TRAKT to trakt.await().second.map { it.id }, HeroPlace.List_.SIMKL to simkl.await().second.map { it.id }, HeroPlace.List_.CINEMETA to topShows.await()),
        )
    }
}
