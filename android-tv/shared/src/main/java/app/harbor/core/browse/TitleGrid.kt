package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlin.math.floor

/**
 * One list shown as a grid, page after page: a row's "See all", an addon's catalogue, a studio's
 * titles. Each title shows once. `fetch` gets the page, from 1, and how many titles came before it
 * (an addon's `skip`). A page shorter than `fullPage` is the last.
 */
class TitleGrid(
    private val fullPage: Int = 1,
    private val most: Int = Int.MAX_VALUE,
    private val fetch: suspend (page: Int, before: Int) -> List<Meta>,
) {
    data class Shown(
        val items: List<Meta> = emptyList(),
        val loading: Boolean = false,
        /** The end of the list was reached. */
        val done: Boolean = false,
        /** The last page asked for didn't come; `more()` asks for it again. */
        val failure: BrowseFailure? = null,
    )

    @Volatile var shown = Shown()
        private set
    private var page = 0
    private var raw = 0
    private var idle = 0

    /** The next page, or the first. One call at a time does the work; the others return what is there. */
    suspend fun more(): Shown {
        synchronized(this) {
            if (shown.loading || shown.done) return shown
            shown = shown.copy(loading = true)
        }
        try {
            val got = fetch(page + 1, raw)
            page += 1
            raw += got.size
            val ids = shown.items.mapTo(HashSet()) { it.id }
            val fresh = got.filter { it.poster != null && ids.add(it.id) }
            val items = (shown.items + fresh).take(most)
            // An addon that ignores `skip` sends its first page for ever.
            idle = if (fresh.isEmpty()) idle + 1 else 0
            shown = Shown(items, loading = true, done = got.size < fullPage || items.size >= most || idle >= 2)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            shown = shown.copy(failure = BrowseFailure.of(e))
        } finally {
            shown = shown.copy(loading = false)
        }
        return shown
    }
}

/** What a title's page leads to: everything of a genre, a year, a studio. */
sealed class TitleFilter {
    data class Genre(val id: Int, val name: String) : TitleFilter()
    data class Year(val year: Int) : TitleFilter()
    /** About so many minutes. */
    data class Runtime(val minutes: Int) : TitleFilter()
    data class Studio(val id: Int, val name: String) : TitleFilter()
    data class Network(val id: Int, val name: String) : TitleFilter()
    data class Country(val iso: String, val name: String) : TitleFilter()
    data class Language(val iso: String, val name: String) : TitleFilter()

    /** The filter as TMDB's discover takes it. */
    fun params(kind: String): Map<String, String> = when (this) {
        is Genre -> mapOf("with_genres" to id.toString())
        is Year -> mapOf((if (kind == "movie") "primary_release_year" else "first_air_date_year") to year.toString())
        is Runtime -> runtimes(minutes).let { mapOf("with_runtime.gte" to it.first.toString(), "with_runtime.lte" to it.second.toString()) }
        is Studio -> mapOf("with_companies" to id.toString())
        is Network -> mapOf("with_networks" to id.toString())
        is Country -> mapOf("with_origin_country" to iso)
        is Language -> mapOf("with_original_language" to iso)
    }

    companion object {
        /** The lengths that count as about so many minutes. */
        fun runtimes(minutes: Int): Pair<Int, Int> =
            if (minutes <= 80) 60 to 90 else if (minutes <= 110) 80 to 120 else if (minutes <= 140) 110 to 150
            else if (minutes <= 180) 140 to 200 else 180 to 360
    }
}

enum class TitleSort {
    POPULAR, RATED, NEWEST, OLDEST;

    val label: String get() = when (this) { POPULAR -> "Popular"; RATED -> "Top rated"; NEWEST -> "Newest"; OLDEST -> "Oldest" }

    /** The order, and the votes a title needs to be in it. */
    fun params(kind: String): Map<String, String> {
        val date = if (kind == "movie") "primary_release_date" else "first_air_date"
        val (sort, votes) = when (this) {
            POPULAR -> "popularity.desc" to "20"
            RATED -> "vote_average.desc" to "200"
            NEWEST -> "$date.desc" to "5"
            OLDEST -> "$date.asc" to "5"
        }
        return mapOf("sort_by" to sort, "vote_count.gte" to votes)
    }
}

/**
 * Everything the filter covers, one grid, sorted, and narrowed to a genre or a decade (1990). A
 * kid's profile gets none of it: the caller's to see to. `allowed` is what of Cinemeta's the
 * profile's settings show.
 */
fun titleGrid(
    filter: TitleFilter, kind: String, tmdb: TmdbBrowse, cinemeta: CinemetaBrowse, sort: TitleSort = TitleSort.POPULAR,
    genre: Int? = null, decade: Int? = null, allowed: (List<Meta>) -> List<Meta> = { it },
): TitleGrid {
    if (!tmdb.hasKey) {
        if (filter !is TitleFilter.Genre) return TitleGrid { _, _ -> throw BrowseFailure.NoKey }
        return TitleGrid(fullPage = 100, most = 600) { _, before ->
            allowed(cinemeta.top(if (kind == "movie") "movie" else "series", filter.name, before))
        }
    }
    val date = if (kind == "movie") "primary_release_date" else "first_air_date"
    val p = (filter.params(kind) + sort.params(kind)).toMutableMap()
    if (genre != null) p["with_genres"] = listOfNotNull(p["with_genres"], genre.toString()).joinToString(",")
    if (decade != null) {
        p["$date.gte"] = "$decade-01-01"
        p["$date.lte"] = "${decade + 9}-12-31"
    }
    // A page is full by what TMDB sent, so what is left out of one doesn't end the list.
    return TitleGrid { page, _ -> tmdb.discover(kind, p, page).cards() }
}

/** A row's titles as a grid of its own ("See all"). */
fun gridOf(row: RowSpec): TitleGrid = TitleGrid { page, _ -> if (page == 1 || row.pages) row.fetch(page) else emptyList() }

/**
 * The rows of a genre's, a year's, a studio's page. `people` and `topics` are the genre page's rows
 * of people and subjects.
 */
fun filterRows(
    f: TitleFilter, kind: String, tmdb: TmdbBrowse,
    people: (name: String, id: Int) -> List<RowSpec> = { _, _ -> emptyList() },
    topics: (name: String, kind: String) -> List<RowSpec> = { _, _ -> emptyList() },
): List<RowSpec> {
    val base = f.params(kind)
    fun dates(k: String) = if (k == "movie") "primary_release_date" else "first_air_date"
    fun add(
        key: String, title: String, kicker: String, votes: Int?, by: String = "popularity.desc", more: Map<String, String> = emptyMap(),
        other: String? = null, repeats: Boolean = false,
    ): RowSpec {
        val p = (base + more).toMutableMap()
        p["sort_by"] = by
        if (votes != null) p["vote_count.gte"] = votes.toString() else p.remove("vote_count.gte")
        val k = other ?: kind
        return RowSpec(key, title, kicker = kicker, repeats = repeats) { tmdb.discover(k, p, it).cards() }
    }
    val best = "vote_average.desc"
    fun gems(kicker: String, votes: Int) = add("gems", "Hidden gems", kicker, votes, best, mapOf("vote_count.lte" to "1500", "vote_average.gte" to "7"))
    val since2020 = mapOf(dates(kind) + ".gte" to "2020-01-01")
    return when (f) {
        is TitleFilter.Year -> listOf(
            add("trending", "Most popular", "What people watched most", 50), add("top", "Highest rated", "Critics + audiences", 300, best),
            gems("Loved, just not loud about it", 60),
        )
        is TitleFilter.Runtime -> listOf(
            add("popular", "Popular", "What people are watching", 200), add("rated", "Highest rated", "Time well spent", 500, best),
            add("recent", "Recent picks", "Last few years", 200, more = since2020),
        )
        is TitleFilter.Studio -> listOf(
            add("popular", "Most popular", "Biggest hits from ${f.name}", 100), add("rated", "Highest rated", "Critic and audience favorites", 500, best),
            add("recent", "Recent releases", "Fresh from the studio", 30, more = since2020), gems("Loved, just quieter", 80),
        )
        is TitleFilter.Country -> listOf(
            add("popular", "Most popular", "From ${f.name}", 100), add("rated", "Highest rated", "Acclaimed across critics and audiences", 500, best),
            gems("Smaller releases worth surfacing", 60),
        )
        is TitleFilter.Network -> listOf(
            add("popular", "Most popular", "On ${f.name}", 50), add("rated", "Highest rated", "Network's best", 200, best),
            add("classics", "All-time classics", "The shows that made the network", 300, best, mapOf("first_air_date.lte" to "2012-12-31")),
            add("recent", "Currently airing", "What's new on the network", 10, more = mapOf("first_air_date.gte" to tmdb.clock.utcDate(-365))),
        )
        is TitleFilter.Language -> {
            val name = f.name
            val films = listOf("Action" to 28, "Comedy" to 35, "Drama" to 18, "Thriller" to 53, "Romance" to 10749, "Horror" to 27, "Crime" to 80, "Sci-Fi" to 878, "Adventure" to 12, "Mystery" to 9648, "Fantasy" to 14, "Animation" to 16, "Family" to 10751, "Documentary" to 99, "History" to 36, "Music" to 10402, "War" to 10752)
            val series = listOf("Drama" to 18, "Comedy" to 35, "Crime" to 80, "Action & Adventure" to 10759, "Mystery" to 9648, "Sci-Fi & Fantasy" to 10765, "Animation" to 16, "Documentary" to 99, "Family" to 10751, "Reality" to 10764)
            val decades = listOf("2020s" to 2020, "2010s" to 2010, "2000s" to 2000, "The 90s" to 1990, "The 80s" to 1980)
            val lately = tmdb.clock.utcDate(-730)
            listOf(
                add("pop-movies", "Popular $name Movies", "Most watched right now", 40, other = "movie"),
                add("pop-series", "Popular $name Series", "Trending shows", 25, other = "tv"),
                add("top-movies", "Top Rated $name Movies", "Critic and audience favorites", 120, best, other = "movie"),
                add("top-series", "Top Rated $name Series", "Acclaimed shows", 80, best, other = "tv"),
                add("new-movies", "New $name Movies", "Fresh releases", 10, more = mapOf("primary_release_date.gte" to lately), other = "movie"),
                add("new-series", "New $name Series", "Just premiered", 8, more = mapOf("first_air_date.gte" to lately), other = "tv"),
            ) +
                films.map { (l, id) -> add("mg-$id", "$name $l", "Movies", 20, more = mapOf("with_genres" to "$id"), other = "movie", repeats = true) } +
                series.map { (l, id) -> add("tg-$id", "$name $l", "Series", 12, more = mapOf("with_genres" to "$id"), other = "tv", repeats = true) } +
                decades.map { (label, from) ->
                    add("dec-$from", "$name Movies: $label", "By the decade", 20, best, mapOf("primary_release_date.gte" to "$from-01-01", "primary_release_date.lte" to "${from + 9}-12-31"), "movie", true)
                } +
                add("gems", "Hidden $name Gems", "Loved, lesser known", 30, best, mapOf("vote_count.lte" to "1500", "vote_average.gte" to "6.5"), "movie", true)
        }
        is TitleFilter.Genre -> {
            val id = f.id
            val name = f.name
            // Documentaries get a fifth of the votes other films do.
            fun votes(n: Int) = if (id == 99) maxOf(10, floor(n * 0.2 + 0.5).toInt()) else n
            val lately = tmdb.clock.utcDate(-5 * 365)
            val rows = mutableListOf(
                add("trending", "Trending in $name", "What's hot right now", votes(50)), add("top", "Top Rated $name", "All-time bests", votes(400), best),
            )
            rows += people(name, id)
            rows += add("recent", "Recent $name", "Last 5 years", votes(150), more = mapOf(dates(kind) + ".gte" to lately))
            val tvToMovie = mapOf(10759 to 28, 10765 to 878, 10768 to 10752)
            val other = if (kind == "movie") "tv" else "movie"
            val twin = if (kind == "movie") Genres.movieToTv[id] else tvToMovie[id] ?: id.takeIf { Genres.movieToTv[id] == id }
            if (twin != null) {
                val word = if (other == "tv") "Series" else "Movies"
                val g = mapOf("with_genres" to "$twin")
                rows += add("companion-trending", "Trending $name $word", "What's hot right now", votes(40), more = g, other = other)
                rows += add("companion-top", "Top Rated $name $word", "Critics + audiences", votes(200), best, g, other)
                rows += add("companion-recent", "Recent $name $word", "Last 5 years", votes(80), more = g + (dates(other) + ".gte" to lately), other = other)
            }
            if (kind == "movie" && id != 99) rows += add("documentaries", "$name Documentaries", "True stories", 10, best, mapOf("with_genres" to "$id,99"))
            rows += topics(name, kind)
            fun decade(key: String, title: String, kicker: String, from: String?, to: String, n: Int) {
                val p = mutableMapOf(dates(kind) + ".lte" to to)
                if (from != null) p[dates(kind) + ".gte"] = from
                rows += add(key, title, kicker, votes(n), best, p)
            }
            decade("decade-2010s", "The 2010s in $name", "Defining moments", "2010-01-01", "2019-12-31", 300)
            decade("decade-2000s", "2000s $name", "Millennium picks", "2000-01-01", "2009-12-31", 250)
            decade("decade-90s", "90s $name", "VHS-era classics", "1990-01-01", "1999-12-31", 200)
            decade("decade-80s", "80s $name", "Golden-era cuts", "1980-01-01", "1989-12-31", 150)
            decade("decade-70s", "70s $name", "New Hollywood", "1970-01-01", "1979-12-31", 100)
            decade("decade-60s", "60s $name", "Golden Years", "1960-01-01", "1969-12-31", 50)
            decade("decade-50s", "Best of the 50s $name", "Classic Hollywood", "1950-01-01", "1959-12-31", 30)
            decade("decade-pre50", "Pre-1950 $name", "The originals", null, "1949-12-31", 20)
            rows += add("gems", "Hidden $name Gems", "Quiet favorites", votes(40), best, mapOf("vote_count.lte" to "2500", "vote_average.gte" to "6.5"), repeats = true)
            rows += add("international", "International $name", "Beyond Hollywood", 30, best, mapOf("with_original_language" to "fr|ja|ko|es|it|de|zh|ru|hi|pt|sv|da|no|fi|pl|tr"), repeats = true)
            rows += add("japanese", "Japanese $name", "From Japan", null, more = mapOf("with_original_language" to "ja"), repeats = true)
            rows += add("korean", "Korean $name", "From Korea", null, more = mapOf("with_original_language" to "ko"), repeats = true)
            rows
        }
    }
}
