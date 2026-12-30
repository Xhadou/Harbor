package app.harbor.core.browse

import app.harbor.tv.Meta

/** A kind of title to be shown by one of its own. */
sealed class TitleKind {
    data class Genre(val name: String) : TitleKind()
    /** In these languages, by TMDB's letters: "hi", or "ta|te". */
    data class Languages(val codes: String) : TitleKind()
    /** Its first year. */
    data class Decade(val year: Int) : TitleKind()
    data object Anime : TitleKind()
    data object BlackAndWhiteFilms : TitleKind()
}

/**
 * The best known titles of a kind, those it is foremost before those it is also. By votes, which
 * hardly change from one day to the next. None for a child, whose shelves have titles of their own.
 */
class KindFaces(
    private val tmdb: TmdbBrowse,
    private val isKid: Boolean,
    private val animeCatalogs: AnimeCatalogs,
    private val cinemeta: CinemetaBrowse = CinemetaBrowse(),
) {
    /** [type] is "movie" or "tv". */
    suspend fun known(kind: TitleKind, type: String = "movie"): List<Meta> {
        if (isKid) return emptyList()
        val movie = type == "movie"
        val date = if (movie) "primary_release_date" else "first_air_date"
        suspend fun most(type: String, p: Map<String, String>): List<Meta> =
            tmdb.discover(type, p + mapOf("sort_by" to "vote_count.desc", "vote_count.gte" to "20"))
                .filter { it.meta.poster != null && !it.adult }.map { it.meta }
        return when (kind) {
            TitleKind.BlackAndWhiteFilms -> if (movie) BlackAndWhite.films.films else emptyList()
            is TitleKind.Genre -> {
                val id = (if (movie) Genres.movieId(kind.name) else Genres.tvId(kind.name)) ?: return emptyList()
                val all = if (tmdb.hasKey) {
                    most(type, mapOf("with_genres" to id.toString()))
                } else {
                    val top = cinemeta.top(if (movie) "movie" else "series", genre = kind.name)
                    if (tmdb.options.hideAnime) top.filterNot { it.looksAnime() } else top
                }
                // Shows have some genres under other names.
                val own = Genres.names(listOf(id), type).firstOrNull() ?: kind.name
                all.sortedBy { if (it.genres.firstOrNull() == own) 0 else 1 }
            }
            is TitleKind.Languages -> if (tmdb.hasKey) most(type, mapOf("with_original_language" to kind.codes)) else emptyList()
            is TitleKind.Decade ->
                if (tmdb.hasKey) most(type, mapOf("$date.gte" to "${kind.year}-01-01", "$date.lte" to "${kind.year + 9}-12-31")) else emptyList()
            TitleKind.Anime ->
                if (tmdb.hasKey) most("tv", mapOf("with_genres" to "16", "with_original_language" to "ja"))
                else animeCatalogs.list("/top/anime?filter=bypopularity").filter { it.background != null }
        }
    }
}

private fun Meta.looksAnime(): Boolean =
    listOf("kitsu:", "mal:", "anilist:", "anidb:").any { id.startsWith(it) } || genres.any { it.equals("anime", ignoreCase = true) }
