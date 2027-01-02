package app.harbor.core.home

import app.harbor.core.browse.BrowseClock
import app.harbor.core.browse.BrowseTitle
import app.harbor.core.browse.Browsing
import app.harbor.tv.Meta
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/*
 * What is good enough to stand large on Home: something well thought of, that can be watched at
 * home in a proper copy today. A film still in cinemas has only recordings of the screen.
 * HeroBar.swift on the Mac.
 */

/** TV genres that are never featured: news, reality, soap and talk; and Cinemeta's names for them. */
private val NEVER = setOf(10763, 10764, 10766, 10767)
private val NEVER_NAMED = setOf("News", "Reality-TV", "Talk-Show")
private const val SCORE = 6.5
private const val VOTES = 100
private const val SHOW_VOTES = 50
private const val NEW_VOTES = 20

/** A series this young has not been voted on much yet. */
private const val NEW_DAYS = 90

/** A film this long out is at home, whether or not TMDB says when it got there. */
private const val LONG_OUT = 180

/** How far down a list a title is looked for, and how many of those are asked about. */
private const val DEEP = 20
private const val ASKED = 10

private fun Browsing.wellThoughtOf(t: BrowseTitle): Boolean {
    val date = t.releaseDate ?: return false
    if (date > clock.utcDate() || t.genreIds.any { it in NEVER } || t.score < SCORE) return false
    if (t.kind == "movie") return t.votes >= VOTES
    return t.votes >= if (date >= clock.utcDate(-NEW_DAYS)) NEW_VOTES else SHOW_VOTES
}

/** A list that starts somewhere else each day. */
private fun <T> Browsing.todays(list: List<T>): List<T> {
    if (list.isEmpty()) return list
    val at = clock.dayIndex % list.size
    return list.drop(at) + list.take(at)
}

private suspend fun <T> kept(list: List<T>, may: suspend (T) -> Boolean): List<T> = coroutineScope {
    val passes = list.map { async { may(it) } }.awaitAll()
    list.filterIndexed { i, _ -> passes[i] }
}

/** The titles of a TMDB list that may stand large, in today's order. */
suspend fun Browsing.heroWorthy(list: List<BrowseTitle>): List<Meta> =
    kept(todays(list.filter { wellThoughtOf(it) }.take(DEEP)).take(ASKED)) { t ->
        t.kind != "movie" || (t.releaseDate ?: "") <= clock.utcDate(-LONG_OUT) || atHome(t.number.toString())
    }.map { it.meta }

/** Whether a film's own day, or only its year, says it has been out long enough to be at home. */
fun longOut(m: Meta, clock: BrowseClock = BrowseClock()): Boolean {
    if (m.type != "movie") return true
    val day = m.released?.take(10)
    if (day != null) return day <= clock.utcDate(-LONG_OUT)
    val year = m.releaseInfo?.take(4)?.toIntOrNull()
    return year != null && year < clock.wall().year
}

/** The same bar for a list that says neither votes nor, always, a day (Trakt, Simkl, Loaf's own top lists). */
suspend fun Browsing.heroWatchable(list: List<Meta>): List<Meta> = kept(list.take(DEEP)) { m ->
    val score = m.imdbRating?.toDoubleOrNull()
    when {
        score != null && score < SCORE -> false
        m.genres.any { it in NEVER_NAMED } -> false
        longOut(m, clock) -> true
        !tmdb.hasKey -> false
        else -> tmdbFilm(m.id)?.let { atHome(it) } ?: false
    }
}

private fun JsonObject.word(key: String) = (this[key] as? JsonPrimitive)?.content?.takeIf { it.isNotBlank() && it != "null" }

/** TMDB's number for a film by its `tmdb:` or IMDb id. */
private suspend fun Browsing.tmdbFilm(id: String): String? {
    if (id.startsWith("tmdb:")) return id.substringAfterLast(':')
    if (!id.startsWith("tt")) return null
    val found = quietly { tmdb.get("find/$id", mapOf("external_source" to "imdb_id")) }?.get("movie_results") as? JsonArray
    return (found?.firstOrNull() as? JsonObject)?.word("id")
}

/** Out on a disc or online by today, anywhere. No answer counts as no. */
private suspend fun Browsing.atHome(number: String): Boolean {
    val o = quietly { tmdb.get("movie/$number", mapOf("append_to_response" to "release_dates")) } ?: return false
    if (o.word("release_date")?.let { it <= clock.utcDate(-LONG_OUT) } == true) return true
    val today = clock.utcDate()
    val countries = (o["release_dates"] as? JsonObject)?.get("results") as? JsonArray
    return countries.orEmpty().any { country ->
        ((country as? JsonObject)?.get("release_dates") as? JsonArray).orEmpty().any { r ->
            val release = r as? JsonObject ?: return@any false
            val at = release.word("release_date") ?: return@any false
            release.word("type") in setOf("4", "5") && at.take(10) <= today
        }
    }
}
