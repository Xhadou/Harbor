package app.harbor.core.titles

import app.harbor.tv.Net
import app.harbor.tv.TitleRatings
import kotlinx.serialization.json.JsonObject
import kotlin.math.roundToInt

/** One of the scores on a title's first line (hero-ratings.tsx). */
data class TitleScore(val source: Source, val text: String, val number: Double, val opens: String? = null) {
    /** In the order they stand. */
    enum class Source(private val stem: String) {
        mal("Mal"), imdb("Imdb"), tmdb("Tmdb"), rt("Rt"), audience("Popcorn"), letterboxd("Letterboxd"),
        metacritic("Metacritic"), trakt("Trakt"), simkl("Simkl"), mdblist("Mdblist");

        /** The settings that have it on cards, and on title pages. */
        val cardField: String get() = "show${stem}Badge"
        val pageField: String get() = if (this == audience) "showRtAudienceDetail" else "show${stem}Detail"

        /** The key its score on cards is asked for with. */
        val needs: String?
            get() = when (this) {
                imdb, tmdb -> "tmdbKey"
                rt -> "omdbKey"
                audience, metacritic, letterboxd, mdblist, trakt -> "mdblistKey"
                simkl, mal -> null
            }
    }

    enum class Band { good, fair, poor }

    val id: String get() = source.name
    /** Sixty of a hundred is where Rotten Tomatoes calls it fresh. */
    val isFresh: Boolean get() = number >= 60
    val band: Band get() = if (number >= 61) Band.good else if (number >= 40) Band.fair else Band.poor

    companion object {
        fun order(movie: Boolean, anime: Boolean): List<Source> {
            val s = Source.entries.associateBy { it.name }
            val names = when {
                anime -> "mal imdb rt simkl trakt audience metacritic letterboxd tmdb mdblist"
                movie -> "imdb rt letterboxd metacritic tmdb trakt audience simkl mdblist mal"
                else -> "imdb rt tmdb trakt metacritic audience simkl letterboxd mdblist mal"
            }
            return names.split(" ").map { s.getValue(it) }
        }

        /** The first two a title has of those the profile shows on title pages; three for an anime. */
        fun line(
            mal: String?, imdbScore: String?, rt: Int?, ratings: TitleRatings?, simkl: Double? = null, mdblist: Double? = null,
            tmdb: Double? = null, imdb: String?, movie: Boolean, anime: Boolean, settings: JsonObject?,
        ): List<TitleScore> {
            if (settings?.get("showDetailRatings").bool == false) return emptyList()
            val tt = imdb?.takeIf { it.startsWith("tt") }
            return order(movie, anime).asSequence().mapNotNull { s ->
                if (settings?.get(s.pageField).bool == false) return@mapNotNull null
                fun score(text: String, number: Double, opens: String? = null) = TitleScore(s, text, number, opens)
                when (s) {
                    Source.mal -> if (anime) mal?.let { score(it, it.toDoubleOrNull() ?: 0.0) } else null
                    Source.imdb -> imdbScore?.let { score(it, it.toDoubleOrNull() ?: 0.0, tt?.let { t -> "https://www.imdb.com/title/$t/" }) }
                    Source.tmdb -> if (anime) null else tmdb?.takeIf { it > 0 }?.let { score(oneDecimal(it), it) }
                    Source.rt -> rt?.let { score("$it%", it.toDouble()) }
                    Source.audience -> ratings?.rtAudience?.let { score("$it%", it.toDouble()) }
                    Source.letterboxd -> ratings?.letterboxd?.let { score(oneDecimal(it), it, tt?.let { t -> "https://letterboxd.com/imdb/$t/" }) }
                    Source.metacritic -> ratings?.metacritic?.let { score(it.toString(), it.toDouble()) }
                    Source.trakt -> ratings?.trakt?.let { score("$it%", it.toDouble(), tt?.let { t -> "https://trakt.tv/search/imdb/$t" }) }
                    Source.simkl -> simkl?.let { score(oneDecimal(it), it, tt?.let { t -> "https://api.simkl.com/redirect?to=simkl&imdb=$t" }) }
                    Source.mdblist -> mdblist?.let { score(it.roundToInt().toString(), it, tt?.let { t -> "https://mdblist.com/${if (movie) "movie" else "show"}/$t" }) }
                }
            }.take(if (anime) 3 else 2).toList()
        }
    }
}

/** Simkl's own, which Harbor's service knows (simkl/ratings.ts). */
suspend fun simklRating(imdb: String, service: String, fetch: suspend (String) -> String = Net::get): Double? {
    if (!Regex("tt\\d+").matches(imdb)) return null
    return getJson(fetch, "$service/api/simkl/ratings?ids=imdb%3A$imdb")["ratings"]["imdb:$imdb"]["rating"].num?.takeIf { it > 0 }
}
