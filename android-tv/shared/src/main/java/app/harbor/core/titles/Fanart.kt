package app.harbor.core.titles

import app.harbor.tv.Meta
import app.harbor.tv.Net
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** What fanart.tv has of a title (fanart.ts). */
data class FanartPictures(
    val logo: String? = null,
    val poster: String? = null,
    val backdrops: List<String> = emptyList(),
    val seasonPosters: Map<Int, String> = emptyMap(),
) {
    val backdrop: String? get() = backdrops.firstOrNull()
    val isEmpty: Boolean get() = logo == null && poster == null && backdrops.isEmpty() && seasonPosters.isEmpty()

    companion object {
        fun from(o: JsonObject, movie: Boolean): FanartPictures {
            fun first(vararg keys: String) = keys.firstNotNullOfOrNull { ranked(o[it]).firstOrNull()?.first }
            val seasons = mutableMapOf<Int, String>()
            for ((url, season) in ranked(o["seasonposter"])) if (season != null) seasons.putIfAbsent(season, url)
            return FanartPictures(
                if (movie) first("hdmovielogo", "movielogo") else first("hdtvlogo", "clearlogo"),
                first(if (movie) "movieposter" else "tvposter"),
                ranked(o[if (movie) "moviebackground" else "showbackground"]).map { it.first },
                seasons,
            )
        }

        /** English first, then those without words, the best liked of each before the rest. */
        private fun ranked(v: JsonElement?): List<Pair<String, Int?>> = v.list.mapNotNull { it.obj }
            .filter { it["url"].content != null }
            .sortedWith(compareByDescending<JsonObject> { when (it["lang"].content) { "en" -> 2; "00" -> 1; else -> 0 } }.thenByDescending { it["likes"].int ?: 0 })
            .map { it["url"].content!!.replace("http://", "https://") to it["season"].int?.takeIf { n -> n >= 0 } }
    }
}

/** fanart.tv, asked with the profile's own key. An answer is kept for six hours. */
class Fanart(
    private val key: String,
    private val send: Send = netSend,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    private val kept = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, FanartPictures>>()

    /** A film goes by TMDB's number or IMDb's, a show by TheTVDB's. */
    suspend fun pictures(movie: Boolean, id: String): FanartPictures? {
        if (key.isBlank()) return null
        val path = "${if (movie) "movies" else "tv"}/$id"
        kept[path]?.let { if (clock() - it.first < 6 * 3_600_000) return it.second }
        val r = withTimeoutOrNull(8_000) { send(HttpAsk("GET", "https://webservice.fanart.tv/v3/$path?api_key=${encoded(key.trim())}")) }
        // It has nothing of many titles, and says so with a 404: that is an answer too.
        if (r == null || !(r.ok || r.status == 404)) return null
        val art = r.takeIf { it.ok }?.json.obj?.let { FanartPictures.from(it, movie) } ?: FanartPictures()
        if (kept.size > 200) kept.clear()
        kept[path] = clock() to art
        return art
    }
}

/** What fanart.tv has of `m`, whose number at TMDB is `known` where it was found already. */
suspend fun fanartOf(m: Meta, known: String?, fanart: Fanart, tmdb: TmdbAsk, fetch: suspend (String) -> String = Net::get): FanartPictures? {
    val own = m.imdb_id ?: m.id
    val imdb = own.takeIf { it.startsWith("tt") }?.substringBefore(':')
    val movie = m.type == "movie"
    val number = (known?.let(::tmdbId) ?: tmdbId(m.id))?.takeIf { it.first == if (movie) "movie" else "tv" }?.second
    if (movie) return fanart.pictures(true, number ?: imdb ?: return null)
    // A show's number at TheTVDB: an anime's from the list that joins them, else what TMDB says.
    val kind = listOf("kitsu", "mal", "anilist").firstOrNull { m.id.startsWith("$it:") }
    val tvdb = if (kind != null) {
        val n = m.id.drop(kind.length + 1).takeWhile { it.isDigit() }
        getJson(fetch, "https://api.ani.zip/mappings?${kind}_id=$n")["mappings"]["thetvdb_id"].int
    } else {
        var n = number
        if (n == null && imdb != null) n = tmdb.get("find/$imdb", mapOf("external_source" to "imdb_id")).objects("tv_results").firstOrNull()?.get("id").int?.toString()
        n?.let { tmdb.get("tv/$it/external_ids")?.get("tvdb_id").int }
    }
    return tvdb?.takeIf { it > 0 }?.let { fanart.pictures(false, it.toString()) }
}
