package app.harbor.core.browse

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.tv.Meta

/* What the page of one genre, studio or network is made of, what a filter narrows a list to, and what a
 * PIN's locks leave of them. */

/** What a list is narrowed to, whatever else it is a list of: the phone's filter. */
data class TitleWish(
    /** "movie" and "tv". */
    val kinds: List<String> = listOf("movie", "tv"),
    /** By its English name; a kind TMDB has no such genre for is left out. */
    val genre: String? = null,
    /** Its first year. */
    val decade: Int? = null,
    /** What it has in the profile's country. */
    val service: StreamingService? = null,
    val sort: TitleSort = TitleSort.POPULAR,
    val anime: Boolean = false,
) {
    /** As TMDB's discover takes it, for films or for shows; null where there can be none. */
    fun params(kind: String, of: TitleFilter?, region: String): Map<String, String>? {
        val date = if (kind == "movie") "primary_release_date" else "first_air_date"
        val p = (of?.params(kind).orEmpty() + sort.params(kind)).toMutableMap()
        val genres = listOfNotNull(p["with_genres"], if (anime) "16" else null).toMutableList()
        if (genre != null) genres.add(((if (kind == "movie") Genres.movieId(genre) else Genres.tvId(genre)) ?: return null).toString())
        if (genres.isNotEmpty()) p["with_genres"] = genres.joinToString(",")
        if (anime) p["with_original_language"] = "ja"
        if (decade != null) {
            p["$date.gte"] = "$decade-01-01"
            p["$date.lte"] = "${decade + 9}-12-31"
        }
        if (service != null) {
            p["with_watch_providers"] = service.ids
            p["watch_region"] = region.ifEmpty { "US" }
            p["with_watch_monetization_types"] = "flatrate|free|ads"
        }
        return p
    }
}

/**
 * All that fits the wish, of a studio or of everything there is; films and shows by turns where both are
 * wanted. Without a key a genre alone can be asked for, from Cinemeta.
 */
fun Browsing.grid(wish: TitleWish, of: TitleFilter? = null): TitleGrid {
    if (isKid) return TitleGrid { _, _ -> emptyList() }
    if (!tmdb.hasKey) {
        val kind = wish.kinds.firstOrNull()
        val genre = wish.genre
        if (kind == null || genre == null) return TitleGrid { _, _ -> throw BrowseFailure.NoKey }
        return TitleGrid(fullPage = 100, most = 600) { _, before -> shown(cinemeta.top(if (kind == "movie") "movie" else "series", genre, before)) }
    }
    val asked = wish.kinds.mapNotNull { k -> wish.params(k, of, options.region)?.let { k to it } }
    return TitleGrid { page, _ ->
        val lists = asked.map { (kind, p) -> tmdb.discover(kind, p, page).cards() }
        (0 until (lists.maxOfOrNull { it.size } ?: 0)).flatMap { i -> lists.mapNotNull { it.getOrNull(i) } }
    }
}

/** A genre's rows of what the people it is known for did in it, six of them, others each day. */
fun Browsing.peopleRows(genre: String, id: Int): List<RowSpec> {
    val lists = AroundLists(tmdb, isKid)
    return GenrePerson.daily(genre, clock).map { p ->
        RowSpec(GenrePerson.ROW + p.name, "${p.name}'s ${p.what}", kicker = "Spotlight", pages = false) { _ ->
            val number = Awards.person(tmdb, p.query, p.craft)?.int("id")
            if (number == null) emptyList() else lists.titlesOf(p, id, number)
        }
    }
}

/** Subjects within the genre: "Spaghetti Westerns", by TMDB's keywords. */
fun Browsing.topicRows(genre: String, kind: String): List<RowSpec> {
    val lists = AroundLists(tmdb, isKid)
    return GenreBook.topics[genre].orEmpty().map { t -> RowSpec("topic-${t.id}", t.title, kicker = t.kicker) { lists.topic(t, kind, it) } }
}

/**
 * The page of a genre, a studio, a network: its rows. `kind` is "movie" or "tv". Without a TMDB key only
 * a genre has something to show, from Cinemeta.
 */
fun Browsing.titlesBy(f: TitleFilter, kind: String): RowsLoader {
    if (isKid) return kids()
    val rows = if (tmdb.hasKey) filterRows(f, kind, tmdb, this::peopleRows, this::topicRows) else emptyList()
    var fallback = if (f is TitleFilter.Genre) {
        listOf(cinemetaRow("cinemeta-genre", "Top ${f.name}", if (kind == "movie") "movie" else "series", f.name))
    } else emptyList()
    if (!tmdb.hasKey && fallback.isEmpty()) fallback = listOf(RowSpec("none", "") { throw BrowseFailure.NoKey })
    return RowsLoader(rows, RowRules(least = 1, most = Int.MAX_VALUE, fullPage = 1, mostPages = 30, fill = 12), fallback)
}

/** Shows have genres of their own, by other numbers. */
fun TitleFilter.asked(kind: String): TitleFilter {
    if (this !is TitleFilter.Genre) return this
    val id = if (kind == "movie") Genres.movieId(name) else Genres.tvId(name)
    return if (id != null) TitleFilter.Genre(id, name) else this
}

/** A genre both kinds have is asked of both; a network is its shows. */
val TitleFilter.kinds: List<String>
    get() = when (this) {
        is TitleFilter.Genre -> listOfNotNull("movie".takeIf { Genres.movieId(name) != null }, "tv".takeIf { Genres.tvId(name) != null })
        is TitleFilter.Runtime -> listOf("movie")
        is TitleFilter.Network -> listOf("tv")
        else -> listOf("movie", "tv")
    }

/** Whether a place a PIN holds ("movies", "shows", "anime") is where this title belongs. */
fun Meta.heldBy(held: Set<String>): Boolean =
    "anime" in held && (looksAnime || type == "anime") || (if (type == "movie") "movies" else "shows") in held

/** Of "movie" and "tv", what isn't held. */
fun Set<String>.leaves(kinds: List<String>): List<String> = kinds.filter { (if (it == "movie") "movies" else "shows") !in this }

/** What a page's list says of itself, under its name. */
fun listLine(f: TitleFilter, kind: String, name: String): String {
    val media = if (kind == "movie") tr("Movies") else tr("Shows")
    // A word within a sentence: small, save in German, where a noun never is.
    fun inside(w: String) = if (Words.language == "de") w else w.lowercase(java.util.Locale.forLanguageTag(Words.language))
    val produced = { tr("{media} produced by {name}, ranked from biggest hits to overlooked gems.", "media" to media, "name" to name) }
    return when (f) {
        is TitleFilter.Year -> tr("Everything from {year}, sorted across trending, top rated, and hidden gems.", "year" to f.year.toString())
        is TitleFilter.Runtime -> TitleFilter.runtimes(f.minutes).let { tr("{media} between {lo}-{hi} minutes. Pick a length, not a wall of options.", "media" to media, "lo" to it.first, "hi" to it.second) }
        is TitleFilter.Studio -> produced()
        is TitleFilter.Country -> tr("{media} from {name}: popular, acclaimed, and hidden alike.", "media" to media, "name" to name)
        is TitleFilter.Language -> tr("Everything originally in {name}: movies and series across every genre, era, and hidden gems.", "name" to name)
        is TitleFilter.Network -> if (kind == "movie") produced() else tr("Series from {name}: current hits, classics, and the deep cuts.", "name" to name)
        is TitleFilter.Genre -> tr("The best {genre} {media}, layered by mood. Browse trending, dive into a director's run, sort by decade, find quiet gems.", "genre" to inside(name), "media" to inside(media))
    }
}
