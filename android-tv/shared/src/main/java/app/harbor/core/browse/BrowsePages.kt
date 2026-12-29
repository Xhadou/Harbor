package app.harbor.core.browse

import app.harbor.tv.Meta
import app.harbor.tv.kidCinemeta
import app.harbor.tv.kidHeroLists
import app.harbor.tv.kidRows
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/* Movies, Shows and Kids as the Mac has them: the rows, the big picture and what stands in for them
 * without a TMDB key. */

/** Cinemeta's genres the Mac makes rows of when TMDB can't be asked. */
private val cinemetaGenres = listOf(
    "Action", "Drama", "Comedy", "Sci-Fi", "Thriller", "Horror", "Romance", "Animation", "Adventure", "Crime", "Mystery", "Fantasy", "Documentary",
)

private const val POPULAR = "popularity.desc"
private const val RATED = "vote_average.desc"
private const val VOTED = "vote_count.desc"

/** The age the Mac gives a child's profile that says none. */
const val DEFAULT_KID_AGE = 7

private fun floor(score: String?, votes: Int?, by: String, more: Map<String, String> = emptyMap()): Map<String, String> {
    val p = more.toMutableMap()
    if (score != null) p["vote_average.gte"] = score
    if (votes != null) p["vote_count.gte"] = votes.toString()
    p["sort_by"] = by
    return p
}

/** The Movies page. `lead` are the profile's own rows, first on the page. */
fun Browsing.movies(lead: List<RowSpec> = emptyList(), seen: SeenTitles = SeenTitles()): RowsLoader {
    if (isKid) return kids("movie")
    fun decade(from: Int) = mapOf("primary_release_date.gte" to "$from-01-01", "primary_release_date.lte" to "${from + 9}-12-31")
    fun language(code: String) = mapOf("with_original_language" to code)
    // The films ship with the app, so this row is there without a network too.
    val blackAndWhite = RowSpec("black-and-white", "In Black and White") { BlackAndWhite.films.page(it) }
    val rows = listOf(
        row("trending", "Trending This Week") { tmdb.trending("movie", it) },
        row("in-theaters", "In Theaters Now") { tmdb.movies("now_playing", page = it) },
    ) + Mood.rows(clock).map { row(it.id, it.title, "movie", it.params) } + listOf(
        row("critics-acclaim", "Critics' Picks", "movie", floor("7.6", 2500, RATED, mapOf("primary_release_date.gte" to "2015-01-01"))),
        row("all-time-greats", "All-Time Greats") { tmdb.movies("top_rated", page = it) },
        row("hidden-gems", "Hidden Gems", "movie", floor("7.6", 200, RATED, mapOf("vote_count.lte" to "1500"))),
        row("under-90", "Quick Watches Under 90", "movie", floor("7.0", 300, RATED, mapOf("with_runtime.lte" to "90", "with_runtime.gte" to "70"))),
        row("coming-soon", "Coming to Theaters") { tmdb.movies("upcoming", page = it) },
        row("decade-2010", "Defining the 2010s", "movie", floor("7.6", 2000, VOTED, decade(2010))),
        row("decade-90", "Essential 90s", "movie", floor("7.6", 1000, POPULAR, decade(1990))),
        row("decade-80", "80s Classics", "movie", floor("7.4", 500, POPULAR, decade(1980))),
        row("decade-70", "70s Auteurs", "movie", floor("7.4", 300, RATED, decade(1970))),
        blackAndWhite,
        row("lang-jp", "Japanese Cinema", "movie", floor("7.5", 200, RATED, language("ja"))),
        row("lang-kr", "Korean Cinema", "movie", floor("7.5", 200, RATED, language("ko"))),
        row("lang-fr", "French Cinema", "movie", floor("7.3", 200, RATED, language("fr"))),
        row("doc", "Documentary Spotlight", "movie", floor("7.5", 200, RATED, mapOf("with_genres" to "99"))),
    )
    val own = held(lead)
    return RowsLoader(
        own + if (tmdb.hasKey) rows else emptyList(), RowRules(topTen = "Top 10 Movies Today"),
        fallback = own + cinemetaRows("movie", "Top Movies") + blackAndWhite,
        hero = { if (tmdb.hasKey) movieHero(seen) else emptyList() },
        fallbackHero = { daily(shown(cinemeta.top("movie")).filter { it.background != null }, 5, seen) },
    )
}

private fun Browsing.cinemetaRows(type: String, top: String): List<RowSpec> =
    listOf(cinemetaRow("cinemeta-top", top, type)) + cinemetaGenres.map {
        cinemetaRow("cinemeta-genre-" + it.lowercase().filter(Char::isLetter), "Top $it", type, it)
    }

/** The first pages of these lists in order; one that fails is left out. */
suspend fun firstPages(asks: List<suspend () -> List<BrowseTitle>>): List<List<Meta>> = coroutineScope {
    asks.map { ask ->
        async {
            try {
                ask().cards().filter { it.background != null }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                emptyList()
            }
        }
    }.awaitAll()
}

private suspend fun Browsing.movieHero(seen: SeenTitles): List<Meta> {
    val prestige = floor("8.0", 4000, RATED)
    val lists = firstPages(
        listOf(
            suspend { tmdb.discover("movie", prestige) },
            suspend { tmdb.movies("top_rated", "US") },
            suspend { tmdb.discover("movie", floor("7.8", 2500, RATED, mapOf("primary_release_date.gte" to "2016-01-01"))) },
            suspend { tmdb.discover("movie", prestige, 2) },
            suspend { tmdb.movies("top_rated", "US", 2) },
        ),
    )
    return daily(lists.flatten().distinctTitles(), 5, seen)
}

/** movie-specs.ts `rotateDaily`: other titles each day, unwatched ones while there are enough. */
fun Browsing.daily(pool: List<Meta>, n: Int, seen: SeenTitles): List<Meta> {
    val fresh = pool.filter { !seen.has(it) && it.id !in seen.refused }
    val base = if (fresh.size >= n) fresh else pool
    val used = HashSet<Int>()
    val out = mutableListOf<Meta>()
    while (out.size < minOf(n, base.size)) {
        var j = (clock.dayIndex * 13 + out.size * 17) % base.size
        while (!used.add(j)) j = (j + 1) % base.size
        out.add(base[j])
    }
    return out
}

/** The Shows page. The screen puts Continue Watching over the rows, series alone. */
fun Browsing.shows(lead: List<RowSpec> = emptyList()): RowsLoader {
    if (isKid) return kids("tv")
    fun network(id: Int) = mapOf("with_networks" to id.toString())
    fun genre(id: Int) = mapOf("with_genres" to id.toString())
    val rows = listOf(
        row("trending", "Trending This Week") { tmdb.trending("tv", it) },
        row("on-the-air", "On Tonight") { tmdb.shows("on_the_air", it) },
        row("fresh", "Premiered This Month", "tv", floor(null, 20, POPULAR, mapOf("first_air_date.gte" to clock.utcDate(-45), "first_air_date.lte" to clock.utcDate()))),
        row("net-hbo", "From HBO", "tv", floor(null, 200, POPULAR, network(49))),
        row("net-netflix", "Netflix Originals", "tv", floor(null, 300, POPULAR, network(213))),
        row("net-apple", "Apple TV+", "tv", floor(null, 100, POPULAR, network(2552))),
        row("net-amc", "AMC", "tv", floor(null, 200, POPULAR, network(174))),
        row("net-fx", "FX", "tv", floor(null, 200, POPULAR, network(88))),
        row("net-disney", "Disney+ Originals", "tv", floor(null, 100, POPULAR, network(2739))),
        row("net-amazon", "Prime Video", "tv", floor(null, 200, POPULAR, network(1024))),
        row("limited", "Limited Series & Miniseries", "tv", floor("7.5", 300, VOTED, mapOf("with_type" to "2"))),
        row("prestige-drama", "Prestige Drama", "tv", floor("8.0", 1000, RATED, genre(18))),
        row("comedy", "Comedy Series", "tv", floor("7.6", 500, POPULAR, genre(35))),
        row("crime", "Crime & Mystery", "tv", floor("7.5", 500, RATED, genre(80))),
        row("scifi", "Sci-Fi & Fantasy", "tv", floor("7.5", 500, POPULAR, genre(10765))),
        row("doc-series", "Documentary Series", "tv", floor("7.5", 100, RATED, genre(99))),
        row("all-time", "All-Time Great Series") { tmdb.shows("top_rated", it) },
        row("long-runners", "Iconic Long-Runners", "tv", floor("7.8", 500, VOTED, mapOf("first_air_date.lte" to "2010-12-31"))),
        row("kdrama", "K-Drama", "tv", floor("7.5", 100, POPULAR, mapOf("with_origin_country" to "KR"))),
        row("british", "British Television", "tv", floor("7.5", 300, RATED, mapOf("with_origin_country" to "GB"))),
    )
    val own = held(lead)
    return RowsLoader(
        own + if (tmdb.hasKey) rows else emptyList(), RowRules(repeats = RowRules.Repeats.NotHero, topTen = "Top 10 Series Today"),
        fallback = own + cinemetaRows("series", "Top Series"),
        hero = { if (tmdb.hasKey) showHero() else emptyList() },
        fallbackHero = { shown(cinemeta.top("series")).filter { it.background != null }.take(6) },
    )
}

/** hero-curation.ts: six of the titles these lists share out, others each part of the day. */
private suspend fun Browsing.showHero(): List<Meta> {
    val lists: List<suspend () -> List<BrowseTitle>> = listOf(
        suspend { tmdb.trending("tv") }, suspend { tmdb.shows("popular") }, suspend { tmdb.shows("on_the_air") }, suspend { tmdb.shows("top_rated") },
    )
    val asks = lists + listOf(
        floor("8.6", 2000, RATED),
        floor("8.2", 1000, POPULAR, mapOf("with_genres" to "18", "first_air_date.gte" to "2018-01-01")),
        floor("8.0", 700, RATED, mapOf("with_genres" to "35")),
        floor("8.0", 600, VOTED, mapOf("with_genres" to "80")),
        floor("8.0", 600, VOTED, mapOf("with_genres" to "10765")),
        floor("8.0", 150, RATED, mapOf("with_genres" to "99")),
        floor("7.8", 300, VOTED, mapOf("with_type" to "2")),
        floor("7.4", 60, POPULAR, mapOf("first_air_date.gte" to clock.utcDate(-90))),
        floor("8.0", 300, RATED, mapOf("with_origin_country" to "GB")),
        floor("7.8", 120, POPULAR, mapOf("with_origin_country" to "KR")),
        floor(null, 250, RATED, mapOf("with_networks" to "49")),
        floor("7.8", 400, RATED, mapOf("with_networks" to "213")),
        floor("7.8", 500, VOTED, mapOf("first_air_date.lte" to "2010-12-31")),
    ).map { p -> suspend { tmdb.discover("tv", p) } }
    val pool = firstPages(asks).interleaved(24).take(240)
    val hour = clock.wall().hour
    val part = when (hour) { in 5..11 -> 0; in 12..16 -> 1; in 17..21 -> 2; else -> 3 }
    return Chance.Numbers((clock.dayOfYear * 4 + part).toUInt()).shuffled(pool).take(6)
}

/**
 * The Kids page: the only shelves a kid profile has, whichever page it asks for. The child's own
 * Continue Watching goes over it, through the gate.
 */
fun Browsing.kids(only: String? = null): RowsLoader {
    val age = kidAge ?: DEFAULT_KID_AGE

    suspend fun kidTitles(kind: String, query: String, page: Int): List<BrowseTitle> {
        val today = clock.utcDate()
        val params = query.split('&').filter { it.isNotEmpty() }.associate { it.substringBefore('=') to it.substringAfter('=', "") }
        return tmdb.discover(kind, params, page).filter { t -> !t.adult && (t.releaseDate?.let { it.take(10) <= today } ?: true) }
    }
    suspend fun kidTop(genre: String) =
        kidCinemeta(cinemeta.top("movie", genre), clock.wall().year).filter { it.poster != null }

    val rows = kidRows(age).filter { only == null || it.kind == only }.map { r ->
        RowSpec("kids-" + r.title.lowercase().split(' ').filter { it.isNotEmpty() }.joinToString("-"), r.title) { kidTitles(r.kind, r.query, it).cards() }
    }
    val fallback = listOf(
        Triple("cinemeta-animation", "Animated Movies", "Animation"), Triple("cinemeta-family", "Family Movies", "Family"),
    ).map { (key, title, genre) -> RowSpec(key, title, pages = false) { kidTop(genre) } }
    val noShows = only == "tv"
    return RowsLoader(
        if (tmdb.hasKey) rows else emptyList(), RowRules(most = 120),
        fallback = if (noShows) emptyList() else fallback,
        hero = {
            if (!tmdb.hasKey || noShows) emptyList()
            else daily(firstPages(kidHeroLists(age).map { q -> suspend { kidTitles("movie", q, 1) } }).flatten().distinctTitles(), 10, SeenTitles())
        },
        // Nothing here says what a title is rated, so the big picture keeps to ones people know.
        fallbackHero = {
            if (noShows) emptyList()
            else kidTop("Animation").filter { it.background != null && (it.imdbRating?.toDoubleOrNull() ?: 0.0) >= 6 }.take(5)
        },
    )
}
