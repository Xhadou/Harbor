package app.harbor.core.browse

import app.harbor.core.base.trKey
import app.harbor.tv.Meta
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/** What a genre's list over the film can be narrowed to. */
data class GenreFilters(
    val from: Int? = null,
    val to: Int? = null,
    /** IMDb's score, at least. */
    val rating: Double? = null,
    val votes: Int? = null,
    val language: String? = null,
    val country: String? = null,
    val order: Order? = null,
) {
    enum class Order { POPULARITY, RATING, NEWEST;
        val label: String get() = when (this) { POPULARITY -> trKey("Most popular"); RATING -> trKey("Top rated"); NEWEST -> trKey("Newest") }
    }

    val active: Boolean get() = this != GenreFilters()

    /** As TMDB's discover takes it. `today` is "2026-12-23". */
    fun params(genre: Int, kind: String, today: String): Map<String, String> {
        val date = if (kind == "movie") "primary_release_date" else "first_air_date"
        val floor = rating?.let { asked[it] }
        val p = mutableMapOf(
            "with_genres" to genre.toString(),
            "sort_by" to when (order) { Order.RATING -> "vote_average.desc"; Order.NEWEST -> "$date.desc"; else -> "popularity.desc" },
            "vote_count.gte" to maxOf(votes ?: 0, floor?.second ?: 0, 40).toString(),
        )
        floor?.let { p["vote_average.gte"] = it.first }
        from?.let { p["$date.gte"] = "$it-01-01" }
        val last = to?.let { "$it-12-31" }
        (if (order == Order.NEWEST) minOf(last ?: today, today) else last)?.let { p["$date.lte"] = it }
        language?.let { p["with_original_language"] = it }
        country?.let { p["with_origin_country"] = it }
        return p
    }

    companion object {
        val ratings = listOf(6.0, 7.0, 7.5, 8.0, 8.5)
        val votes = listOf(100, 500, 1000, 5000, 10000)
        val languages: List<String> get() = Genres.languages.map { it.code }

        /** TMDB's scores run lower than IMDb's: what it is asked for so that little of what was meant is missing. */
        private val asked = mapOf(6.0 to ("5.0" to 100), 7.0 to ("6.0" to 200), 7.5 to ("6.4" to 300), 8.0 to ("6.8" to 400), 8.5 to ("7.2" to 600))
    }
}

/**
 * A genre's films or shows as `filters` narrow them. Unfiltered it starts on one of TMDB's first
 * three pages, so that it isn't the same list each time. `score` is a title's IMDb score where it
 * is known. Needs a TMDB key, and is not for a kid's profile.
 */
fun genreGrid(
    tmdb: TmdbBrowse, genre: Int, kind: String, filters: GenreFilters, first: Int? = null, score: suspend (Meta) -> Double?,
): TitleGrid {
    val params = filters.params(genre, kind, tmdb.clock.utcDate(0))
    var reached = (if (filters.active) 1 else first ?: (1..3).random()) - 1
    return TitleGrid { _, _ ->
        // On to the page that has something: one of only low scores isn't the end of the list.
        var out: List<Meta>
        while (true) {
            val page = reached + 1
            val got = if (page > 500) emptyList() else tmdb.discover(kind, params, page).cards()
            val good = kept(got, filters.rating, score)
            reached = page
            if (got.isEmpty() || good.isNotEmpty()) {
                out = good
                break
            }
        }
        out
    }
}

/** Without those known to score less. One nobody can say the score of stays: TMDB's own already passed. */
private suspend fun kept(titles: List<Meta>, least: Double?, score: suspend (Meta) -> Double?): List<Meta> {
    if (least == null) return titles
    return coroutineScope {
        titles.map { m -> async { m.takeUnless { (score(m) ?: least) < least } } }.awaitAll().filterNotNull()
    }
}
