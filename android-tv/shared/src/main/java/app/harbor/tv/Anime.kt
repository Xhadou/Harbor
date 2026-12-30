package app.harbor.tv

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.IOException

/**
 * Anime, as the Mac's Anime page has it (jikan.ts, anime-rows.tsx): MyAnimeList's lists from a
 * Jikan mirror, each title a `mal:N` card. Opened, the card becomes its Kitsu entry (ARM maps
 * the ids), whose page and episodes anime-kitsu serves and whose streams the addons find.
 */
object Anime {
    private const val BASE = "https://api.tenrai.org/v1"
    private const val FALLBACK = "https://jikanfortheweebs.midnightignite.me/v4"
    const val KITSU_META = "https://anime-kitsu.strem.fun"

    /** The Mac's rows, in its order. */
    val ROWS = listOf(
        "Airing now" to "/seasons/now",
        "Top airing on MAL" to "/top/anime?filter=airing",
        "Upcoming season" to "/seasons/upcoming",
        "Top series on MAL" to "/top/anime?type=tv",
        "Top movies on MAL" to "/top/anime?type=movie",
        "Most popular on MAL" to "/top/anime?filter=bypopularity",
        "Top rated on MAL" to "/top/anime",
    )

    private val SERIES_TYPES = setOf("TV", "OVA", "ONA", "Special")

    /** One list, 25 titles, adult ones left out; the mirror when the first source fails. */
    suspend fun row(path: String): List<Meta> {
        val query = (if ('?' in path) "&" else "?") + "limit=25&sfw=true"
        val body = runCatching { Net.get("$BASE$path$query") }.getOrNull() ?: Net.get("$FALLBACK$path$query")
        return parse(Parser.parseToJsonElement(body).jsonObject)
    }

    internal fun parse(page: JsonObject): List<Meta> {
        val items = page["data"]?.jsonArray.orEmpty().mapNotNull { it as? JsonObject }.filterNot(::adult)
        // A franchise shows once, as its first entry (the Mac's franchise anchor): "Season 2"
        // and "Part 2" fold into the show they continue.
        val groups = items.groupBy { franchiseKey(title(it)) }
        val seen = HashSet<String>()
        return items.mapNotNull { a ->
            val key = franchiseKey(title(a))
            if (!seen.add(key)) return@mapNotNull null
            val anchor = groups[key]!!.minWith(compareBy<JsonObject>({ age(it) }, { it.num("mal_id") ?: 0 }))
            meta(anchor)
        }.distinctBy { it.name.trim().lowercase() }
    }

    private fun meta(a: JsonObject): Meta? {
        val id = a.num("mal_id") ?: return null
        val images = a["images"] as? JsonObject
        fun img(kind: String, k: String) = (images?.get(kind) as? JsonObject)?.str(k)
        val poster = img("webp", "large_image_url") ?: img("jpg", "large_image_url") ?: img("webp", "image_url") ?: img("jpg", "image_url")
        val type = a.str("type")
        val score = a["score"]?.jsonPrimitive?.doubleOrNull
        return Meta(
            id = "mal:$id",
            type = if (type == null || type in SERIES_TYPES) "series" else "movie",
            name = title(a),
            poster = poster,
            description = a.str("synopsis"),
            releaseInfo = a["year"]?.jsonPrimitive?.intOrNull?.toString() ?: (a["aired"] as? JsonObject)?.str("from")?.take(4),
            imdbRating = score?.let { "%.1f".format(java.util.Locale.US, it) },
            genres = (a["genres"]?.jsonArray.orEmpty()).mapNotNull { (it as? JsonObject)?.str("name") },
        )
    }

    private fun title(a: JsonObject) = a.str("title_english") ?: a.str("title") ?: a.str("title_japanese") ?: "Unknown"
    private fun age(a: JsonObject) = a["year"]?.jsonPrimitive?.intOrNull ?: (a["aired"] as? JsonObject)?.str("from")?.take(4)?.toIntOrNull() ?: 9999

    private fun adult(a: JsonObject): Boolean =
        a.str("rating")?.startsWith("Rx") == true ||
            a["genres"]?.jsonArray.orEmpty().any { (it as? JsonObject)?.str("name") in setOf("Hentai", "Erotica") }

    private val STRIP = listOf(
        Regex("\\s*[-:(]?\\s*(?:1st|2nd|3rd|4th|5th|6th|7th|8th|9th|10th|11th|12th|First|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth|Final|Last)\\s+(?:Season|Cour|Part|Chapter)\\b.*$", RegexOption.IGNORE_CASE),
        Regex("\\s*[-:(]?\\s*Season\\s+\\d+\\b.*$", RegexOption.IGNORE_CASE),
        Regex("\\s*[-:(]?\\s*S\\d+(?:\\s|\\)|:|$).*", RegexOption.IGNORE_CASE),
        Regex("\\s*[-:(]?\\s*(?:Part|Cour|Chapter)\\s+\\d+\\b.*$", RegexOption.IGNORE_CASE),
        Regex("\\s*[-:(]?\\s*(?:II|III|IV|V|VI|VII|VIII|IX|X)\\b[)\\s:-]*$", RegexOption.IGNORE_CASE),
        Regex("\\s+[-:(]*\\s*(?:19|20)\\d{2}[)\\s:]*$"),
    )

    internal fun franchiseKey(name: String): String {
        var t = name
        STRIP.forEach { t = t.replace(it, "") }
        return t.replace(Regex("[\\s°'.\"’˚_:-]+$"), "").trim().lowercase()
    }

    private val kitsu = java.util.concurrent.ConcurrentHashMap<Entry, Long>()

    /** An entry of MyAnimeList's or AniList's, by the name ARM has for the list. */
    data class Entry(val source: String, val id: Long)

    /** "mal:5" and "anilist:5"; null for any other id. */
    internal fun entryOf(id: String): Entry? {
        val (list, n) = Regex("^(mal|anilist):(\\d+)$").find(id)?.destructured ?: return null
        return Entry(if (list == "mal") "myanimelist" else list, n.toLongOrNull() ?: return null)
    }

    /** The Kitsu entry of another list's, through ARM; null when it has none or ARM can't say. */
    suspend fun kitsuOf(e: Entry): Long? {
        kitsu[e]?.let { return it }
        val o = runCatching { arm(e.source, e.id) }.getOrNull()
        return o?.num("kitsu")?.also { kitsu[e] = it }
    }

    /** The MyAnimeList id of a Kitsu entry, through ARM. */
    suspend fun malOfKitsu(kitsu: Long): Long? =
        arm("kitsu", kitsu)?.num("myanimelist")

    /**
     * An entry's numbers on the other listings, from ARM; null where it knows none. Posted because
     * its cache has served one show's answer to every GET. `post`: the address and a JSON body.
     */
    suspend fun arm(source: String, id: Long, post: suspend (String, String) -> String): JsonObject? =
        armAnswer(post("https://relations.yuna.moe/api/ids", """{"$source":$id}"""), source, id)

    /** Not a default above: the compiler fails on a suspend one. */
    suspend fun arm(source: String, id: Long): JsonObject? = arm(source, id, Net::post)

    /** An answer about another show is refused: it would put progress on the wrong entry. */
    internal fun armAnswer(body: String, source: String, id: Long): JsonObject? {
        val said = runCatching { Parser.parseToJsonElement(body) }.getOrNull()
        if (said is JsonNull) return null
        val o = said as? JsonObject
        if (o?.num(source) != id) throw IOException("ARM answered for another entry, or not at all")
        return o
    }

    /** The MyAnimeList id behind an IMDb id; ARM lists none for what isn't anime. */
    suspend fun malOfImdb(tt: String, series: Boolean): Long? =
        pickMal(JsonArray(Parser.parseToJsonElement(Net.get("https://relations.yuna.moe/api/v2/imdb?id=$tt")).jsonArray.filter { (it as? JsonObject)?.str("imdb").let { id -> id == null || id == tt } }), series)

    /**
     * One IMDb id covers every season, special and film of a show. A film's page takes the film;
     * a show's takes its first season's entry.
     */
    internal fun pickMal(entries: JsonArray, series: Boolean): Long? {
        val known = entries.mapNotNull { it as? JsonObject }.filter { it.num("myanimelist") != null }
        val kinds = if (series) setOf("TV", "ONA") else setOf("MOVIE")
        val best = known.filter { it.str("media") in kinds }.minWithOrNull(
            compareBy<JsonObject>(
                { it.num("themoviedb-season")?.takeIf { s -> s > 0 } ?: Long.MAX_VALUE },
                { it.num("myanimelist")!! },
            ),
        )
        return (best ?: known.firstOrNull())?.num("myanimelist")
    }

    /** MyAnimeList's score for a title, from the same mirrors as its lists. */
    suspend fun score(mal: Long): String? {
        val body = runCatching { Net.get("$BASE/anime/$mal") }.getOrNull() ?: Net.get("$FALLBACK/anime/$mal")
        val got = (Parser.parseToJsonElement(body).jsonObject["data"] as? JsonObject)?.get("score")?.jsonPrimitive?.doubleOrNull
        return got?.takeIf { it > 0 }?.let { "%.1f".format(java.util.Locale.US, it) }
    }

    private fun JsonObject.str(k: String) = this[k]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotBlank() }
    private fun JsonObject.num(k: String) = this[k]?.jsonPrimitive?.longOrNull
}
