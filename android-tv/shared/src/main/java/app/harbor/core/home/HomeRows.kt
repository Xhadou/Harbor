package app.harbor.core.home

import app.harbor.core.base.trKey
import app.harbor.core.browse.AnimeCatalogs
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.RowSpec
import app.harbor.core.browse.cards
import app.harbor.core.browse.franchiseName
import app.harbor.core.browse.BrowseTitle
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import java.time.LocalDate
import java.time.ZoneOffset

/* Home's own rows: TMDB's lists with a key, Cinemeta's without one; anime and a language's cinema. */

internal suspend fun <T> quietly(block: suspend () -> T): T? = try {
    block()
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    null
}

/** By the released app's row keys, so an arrangement made there holds here. */
fun Browsing.homeRows(): List<RowSpec> {
    if (!tmdb.hasKey) {
        val top = listOf(
            Triple("cinemeta-top-movies", trKey("Popular Movies"), "movie"),
            Triple("cinemeta-top-series", trKey("Popular Series"), "series"),
        ).map { (key, name, type) -> RowSpec(key, name, pages = false) { if (it == 1) shown(cinemeta.top(type)) else emptyList() } }
        return top + listOf(
            "Drama" to trKey("Top Drama"), "Comedy" to trKey("Top Comedy"), "Action" to trKey("Top Action"),
            "Sci-Fi" to trKey("Top Sci-Fi"), "Thriller" to trKey("Top Thriller"), "Animation" to trKey("Top Animation"),
        ).map { (genre, name) ->
            RowSpec("cinemeta-genre-movie-" + genre.lowercase().filter { it.isLetter() }, name, pages = false) {
                if (it == 1) shown(cinemeta.top("movie", genre)) else emptyList()
            }
        }
    }
    return listOf(
        row("tmdb-trending-movies", trKey("Trending This Week")) { tmdb.trending("movie", it) },
        row("tmdb-now-playing", trKey("In Theaters Now")) { tmdb.movies("now_playing", page = it) },
        row("tmdb-popular-movies", trKey("Popular Movies")) { tmdb.movies("popular", page = it) },
        row("tmdb-trending-tv", trKey("Trending Series")) { tmdb.trending("tv", it) },
        row("tmdb-on-the-air", trKey("On The Air")) { tmdb.shows("on_the_air", it) },
        row("tmdb-popular-tv", trKey("Popular Series")) { tmdb.shows("popular", it) },
        row("tmdb-top-rated-tv", trKey("Top Rated Series")) { tmdb.shows("top_rated", it) },
        row("tmdb-top-rated-movies", trKey("Top Rated Movies")) { tmdb.movies("top_rated", page = it) },
    )
}

/** Each row's first titles, in the rows' order; one that couldn't be had is null. */
suspend fun firstTitles(rows: List<RowSpec>): List<List<Meta>?> = coroutineScope {
    rows.map { r -> async { quietly { r.fetch(1) } } }.awaitAll()
}

/** What MyAnimeList has on now, newest, best liked and to come; none where anime is hidden. */
fun Browsing.homeAnime(catalogs: AnimeCatalogs): List<RowSpec> {
    if (options.hideAnime || isKid) return emptyList()
    return listOf(
        Triple("anime-airing", trKey("Trending Anime"), "/top/anime?filter=airing"),
        Triple("anime-new", trKey("New Anime Releases"), "/anime?order_by=start_date&sort=desc&status=airing&min_score=6"),
        Triple("anime-popular", trKey("Popular Anime"), "/top/anime?filter=bypopularity"),
        Triple("anime-upcoming", trKey("Upcoming Anime"), "/seasons/upcoming"),
    ).map { (key, title, path) ->
        RowSpec(key, title, own = true, pages = false) {
            val seen = HashSet<String>()
            val out = mutableListOf<Meta>()
            for (page in 1..3) {
                for (m in quietly { catalogs.list(path, page) }.orEmpty()) if (seen.add(m.id)) out.add(m.copy(name = franchiseName(m.name)))
            }
            if (out.size < 6) emptyList() else out.take(60)
        }
    }
}

/** `language` is the one the app speaks. */
fun Browsing.homeLanguageRows(language: String): List<RowSpec> {
    if (!tmdb.hasKey || isKid) return emptyList()
    return when (language) {
        "ar" -> arabicRows()
        "ru" -> russianRows()
        else -> emptyList()
    }
}

private fun Browsing.own(key: String, title: String, kind: String, tag: String, language: String, more: Map<String, String>) =
    RowSpec(key, title, own = true) { page ->
        val p = mutableMapOf("with_original_language" to language, "sort_by" to "popularity.desc")
        p.putAll(more)
        if (options.language.isEmpty()) p["language"] = tag
        tmdb.discover(kind, p, page).cards()
    }

/** A fixed canon, each looked up by its English name. */
private fun Browsing.canon(key: String, title: String, films: List<Pair<String, Int>>) =
    RowSpec(key, title, own = true, pages = false) { page ->
        if (page != 1) emptyList() else coroutineScope {
            films.map { (name, year) -> async { quietly { film(name, year) } } }.awaitAll().filterNotNull().distinctBy { it.id }
        }
    }

/** tmdb-catalogs.ts `tmdbSearchMovie`: the first film by that name and year. */
private suspend fun Browsing.film(name: String, year: Int): Meta? =
    tmdb.titles("search/movie", "movie", mapOf("query" to name, "include_adult" to "false", "year" to year.toString()))
        .map(BrowseTitle::meta).firstOrNull()

private fun Browsing.ago(years: Long = 0, months: Long = 0): String =
    java.time.Instant.ofEpochMilli(clock.now()).atZone(ZoneOffset.UTC).toLocalDate().minusYears(years).minusMonths(months).let(LocalDate::toString)

private fun Browsing.arabicRows(): List<RowSpec> {
    fun row(id: String, title: String, kind: String, more: Map<String, String> = emptyMap()) = own("arabic-$id", title, kind, "ar-SA", "ar", more)
    return listOf(
        row("ramadan", trKey("arabic.row.ramadan"), "tv", mapOf("first_air_date_year" to "2026")),
        row("drama", trKey("arabic.row.drama"), "tv", mapOf("with_genres" to "18")),
        row("movies", trKey("arabic.row.movies"), "movie"),
        canon(
            "arabic-classics", trKey("arabic.row.classics"),
            listOf(
                "Cairo Station" to 1958, "The Land" to 1969, "The Beginning and the End" to 1960, "The Night of Counting the Years" to 1969,
                "The Nightingale's Prayer" to 1959, "Struggle in the Valley" to 1954, "Cairo 30" to 1966, "The Sin" to 1965,
                "The Yacoubian Building" to 2006, "The Blue Elephant" to 2014,
            ),
        ),
        row("khaleeji", trKey("arabic.row.khaleeji"), "tv", mapOf("with_origin_country" to "SA|AE|KW|QA|BH|OM")),
        row("comedy", trKey("arabic.row.comedy"), "movie", mapOf("with_genres" to "35")),
        row("trending", trKey("arabic.row.trending"), "movie", mapOf("vote_count.gte" to "50", "primary_release_date.gte" to ago(months = 18))),
    )
}

private fun Browsing.russianRows(): List<RowSpec> {
    fun row(id: String, title: String, kind: String, more: Map<String, String> = emptyMap()) = own("russian-$id", title, kind, "ru-RU", "ru", more)
    val rows = listOf(
        row("modern-series", trKey("Modern Russian Series"), "tv", mapOf("first_air_date.gte" to ago(years = 8))),
        row("movies", trKey("Russian Movies"), "movie"),
        row("soviet", trKey("Soviet Classics"), "movie", mapOf("primary_release_date.lte" to "1991-12-31", "vote_count.gte" to "40", "sort_by" to "vote_average.desc")),
        row("drama", trKey("Russian Drama"), "tv", mapOf("with_genres" to "18")),
        row("animation", trKey("Russian Animation"), "movie", mapOf("with_genres" to "16")),
        row("trending", trKey("Trending in Russian"), "movie", mapOf("vote_count.gte" to "50", "primary_release_date.gte" to ago(months = 18))),
    )
    // What Russian television shows over the holidays, from mid-December to Old New Year.
    val now = clock.wall()
    if (!(now.month == 12 && now.day >= 10 || now.month == 1 && now.day <= 14)) return rows
    return listOf(
        canon(
            "russian-new-year", trKey("New Year Classics"),
            listOf(
                "The Irony of Fate" to 1975, "Carnival Night" to 1956, "Gentlemen of Fortune" to 1971, "Ivan Vasilievich Changes Profession" to 1973,
                "Charodei" to 1982, "Morozko" to 1964, "The Diamond Arm" to 1969, "Office Romance" to 1977, "Moscow Does Not Believe in Tears" to 1980,
            ),
        ),
    ) + rows
}
