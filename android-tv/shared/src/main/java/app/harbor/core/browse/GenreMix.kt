package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * A genre as the search page opens it: films and shows together, one kind of them, or what one
 * streaming service has. Without a TMDB key it is Cinemeta's lists. `allowed` is what of them the
 * profile's settings show.
 */
class GenreMix(
    private val tmdb: TmdbBrowse,
    private val cinemeta: CinemetaBrowse,
    private val genre: String,
    part: Part,
    private val allowed: (List<Meta>) -> List<Meta> = { it },
) {
    sealed class Part {
        data object All : Part()
        data object Films : Part()
        data object Shows : Part()
        data class Service(val key: String) : Part()
    }

    data class Shown(val items: List<Meta> = emptyList(), val done: Boolean = false, val failure: BrowseFailure? = null)

    private val service = (part as? Part.Service)?.let { p -> StreamingService.all.firstOrNull { it.key == p.key } }
    private val film = Genres.movieId(genre)
    private val show = Genres.tvId(genre)
    private var filmsDone = part == Part.Shows || (tmdb.hasKey && film == null)
    private var showsDone = part == Part.Films || (tmdb.hasKey && show == null)
    private var page = 0
    private var shown = Shown()
    private val seen = HashSet<String>()
    private val one = Mutex()

    /** Everything so far with another page of each, a film and a show in turn. A page that fails is asked again the next time. */
    suspend fun more(): Shown = one.withLock {
        if (shown.done) return@withLock shown
        val n = page + 1
        val (films, shows) = coroutineScope {
            val f = async { if (filmsDone) null else ask("movie", film, n) }
            val s = async { if (showsDone) null else ask("tv", show, n) }
            f.await() to s.await()
        }
        val failed = listOfNotNull(films, shows).mapNotNull { it.exceptionOrNull() }.lastOrNull()
        shown = shown.copy(failure = failed?.let(BrowseFailure::of))
        if (failed != null) return@withLock shown
        page = n
        val a = films?.getOrNull().orEmpty()
        val b = shows?.getOrNull().orEmpty()
        val items = shown.items.toMutableList()
        for (i in 0 until maxOf(a.size, b.size)) {
            for (m in listOfNotNull(a.getOrNull(i), b.getOrNull(i))) if (m.poster != null && seen.add(m.id)) items.add(m)
        }
        if (a.isEmpty()) filmsDone = true
        if (b.isEmpty()) showsDone = true
        shown = Shown(items, filmsDone && showsDone || page >= MOST_PAGES)
        shown
    }

    private suspend fun ask(kind: String, id: Int?, n: Int): Result<List<Meta>> = try {
        Result.success(
            if (!tmdb.hasKey) allowed(cinemeta.top(if (kind == "movie") "movie" else "series", genre, (n - 1) * 100))
            else {
                val p = mutableMapOf("with_genres" to (id ?: 0).toString(), "sort_by" to "popularity.desc", "vote_count.gte" to if (kind == "movie") "200" else "100")
                service?.let {
                    p["with_watch_providers"] = it.ids
                    p["watch_region"] = tmdb.options.region.ifEmpty { "US" }
                    p["with_watch_monetization_types"] = "flatrate|free|ads"
                }
                tmdb.discover(kind, p, n).cards()
            },
        )
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Result.failure(e)
    }

    private companion object {
        const val MOST_PAGES = 25
    }
}
