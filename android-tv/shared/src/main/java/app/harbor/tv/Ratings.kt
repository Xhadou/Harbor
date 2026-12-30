package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** The title page's other ratings (the Mac's hero-ratings.tsx). Each is null when unknown. */
data class TitleRatings(
    val rtCritics: Int? = null,
    val rtAudience: Int? = null,
    val letterboxd: Double? = null,
    val metacritic: Int? = null,
    val trakt: Int? = null,
    /** MDBList's own, out of 100. */
    val mdblist: Double? = null,
    /** IMDb's score as OMDb has it: the one shown, when there is a key. */
    val imdb: String? = null,
) {
    val isEmpty get() = rtCritics == null && rtAudience == null && letterboxd == null && metacritic == null && trakt == null && mdblist == null && imdb == null
}

/** An anime's own two numbers: MyAnimeList's score, and IMDb's (OMDb's, else the backup's). */
data class AnimeScores(val mal: String?, val imdb: String?)

/** The scores on a title's first line, in the Mac's order. */
data class HeadScores(val mal: String?, val imdb: String?, val rt: Int?)

/**
 * OMDb's IMDb score comes first. Without one, `listed`, the number the page's catalog gave,
 * stands where it is IMDb's (Cinemeta's); the anime catalog's (a `kitsu:` page) is not, so
 * that page takes the backup's instead.
 */
fun headScores(id: String, listed: String?, anime: AnimeScores?, omdbImdb: String?, rt: Int?): HeadScores {
    val other = if (id.startsWith("kitsu:")) anime?.imdb else listed?.takeIf { it.isNotBlank() }
    return HeadScores(anime?.mal, omdbImdb ?: other, rt)
}

/**
 * OMDb and MDBList, with the keys the owner typed into Settings on their Mac (sealed in the
 * vault, as the TMDB key is). Rotten Tomatoes' critics come from OMDb; its audience score,
 * Letterboxd and Trakt from MDBList; Metacritic from MDBList, else OMDb, as on the Mac.
 * Errors never carry the URL out, since it holds the key.
 */
object Ratings {
    private val cache = java.util.concurrent.ConcurrentHashMap<String, TitleRatings>()

    suspend fun fetch(omdbKey: String?, mdblistKey: String?, imdb: String, type: String): TitleRatings {
        cache[imdb]?.let { return it }
        val omdb = omdbKey?.let { key -> runCatching { json("https://www.omdbapi.com/?i=$imdb&apikey=$key") }.getOrNull() }
            ?.takeIf { it["Response"]?.jsonPrimitive?.contentOrNull != "False" }
        val kind = if (type == "movie") "movie" else "show"
        val mdb = mdblistKey?.let { key -> runCatching { json("https://api.mdblist.com/imdb/$kind/$imdb?apikey=$key") }.getOrNull() }
        val got = parse(omdb, mdb)
        // Only what answered is kept, so a failed request is asked again next time.
        if (omdb != null || mdb != null) cache[imdb] = got
        return got
    }

    /** The ratings in an OMDb and an MDBList answer, either of which may be missing. */
    internal fun parse(omdb: JsonObject?, mdb: JsonObject?): TitleRatings {
        // The first of `sources` MDBList has a positive value for, in that order (mdblist.ts val()).
        fun mdbScore(vararg sources: String): Double? = sources.firstNotNullOfOrNull { src ->
            mdb?.get("ratings")?.jsonArray?.firstNotNullOfOrNull { e ->
                val o = e as? JsonObject ?: return@firstNotNullOfOrNull null
                if (o["source"]?.jsonPrimitive?.contentOrNull != src) null else o["value"]?.jsonPrimitive?.doubleOrNull?.takeIf { it > 0 }
            }
        }
        val rt = omdb?.get("Ratings")?.jsonArray?.firstNotNullOfOrNull { e ->
            val o = e as? JsonObject ?: return@firstNotNullOfOrNull null
            if (o["Source"]?.jsonPrimitive?.contentOrNull != "Rotten Tomatoes") null
            else o["Value"]?.jsonPrimitive?.contentOrNull?.removeSuffix("%")?.toIntOrNull()
        }
        val metascore = omdb?.get("Metascore")?.jsonPrimitive?.contentOrNull?.toIntOrNull()
        return TitleRatings(
            rtCritics = rt,
            rtAudience = mdbScore("tomatoesaudience", "audience", "popcorn")?.let { Math.round(it).toInt() },
            letterboxd = mdbScore("letterboxd"),
            metacritic = mdbScore("metacritic")?.let { Math.round(it).toInt() } ?: metascore,
            trakt = mdbScore("trakt")?.let { Math.round(it).toInt() },
            mdblist = listOf("score_average", "scoreaverage", "score").firstNotNullOfOrNull { k -> (mdb?.get(k) as? JsonPrimitive)?.doubleOrNull?.takeIf { it > 0 } },
            imdb = omdb?.get("imdbRating")?.jsonPrimitive?.contentOrNull?.takeIf { it.toDoubleOrNull() != null },
        )
    }

    /**
     * The backup for IMDb's score, for an anime page OMDb gave none for. This is the TV's one
     * read of Harbor's IMDb service.
     */
    suspend fun backupImdb(tt: String): String? {
        val got = json("$HARBOR_SERVICE/api/imdb/title/$tt")["rating"]?.jsonPrimitive?.doubleOrNull
        return got?.takeIf { it > 0 }?.let { "%.1f".format(java.util.Locale.US, it) }
    }

    private suspend fun json(url: String): JsonObject = Parser.parseToJsonElement(Net.get(url)).jsonObject
}
