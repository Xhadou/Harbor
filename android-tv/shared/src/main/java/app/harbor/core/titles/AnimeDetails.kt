package app.harbor.core.titles

import app.harbor.core.base.trKey
import app.harbor.core.home.quietly
import app.harbor.tv.Anime
import app.harbor.tv.Meta
import app.harbor.tv.Net
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlin.math.floor

/** An anime's entry on Kitsu, on AniList and on MyAnimeList. */
data class AnimeIds(val kitsu: Int?, val aniList: Int?, val mal: Int?)

/** A title that goes by its IMDb or TMDB id is one where `isAnime` says TMDB has it as Japanese animation. */
suspend fun animeIds(m: Meta, isAnime: Boolean, fetch: suspend (String) -> String = Net::get, send: Send = netSend): AnimeIds? {
    suspend fun ask(url: String) = getJson(fetch, url).obj
    for ((prefix, source) in listOf("kitsu:" to "kitsu", "mal:" to "myanimelist", "anilist:" to "anilist")) {
        if (!m.id.startsWith(prefix)) continue
        val n = m.id.removePrefix(prefix).takeWhile { it.isDigit() }.toIntOrNull() ?: continue
        val known = quietly { Anime.arm(source, n.toLong(), send::post) }
        var ids = AnimeIds(
            if (source == "kitsu") n else known?.get("kitsu").int,
            if (source == "anilist") n else known?.get("anilist").int,
            if (source == "myanimelist") n else known?.get("myanimelist").int,
        )
        if (ids.kitsu == null || ids.aniList == null || ids.mal == null) {
            val more = ask("https://api.ani.zip/mappings?${if (source == "myanimelist") "mal" else source}_id=$n")?.get("mappings")
            if (more != null) ids = AnimeIds(ids.kitsu ?: more["kitsu_id"].int, ids.aniList ?: more["anilist_id"].int, ids.mal ?: more["mal_id"].int)
        }
        return ids
    }
    if (!isAnime) return null
    val own = m.imdb_id ?: m.id
    val by = if (own.startsWith("tt")) "imdb_id=${own.substringBefore(':')}" else tmdbId(m.id)?.let { "themoviedb_id=${it.second}" } ?: return null
    val ids = ask("https://api.ani.zip/mappings?$by")?.get("mappings").obj ?: return null
    return AnimeIds(ids["kitsu_id"].int, ids["anilist_id"].int, ids["mal_id"].int)
}

/** Null for what isn't anime, and for a child. */
suspend fun animeDetails(
    m: Meta, isAnime: Boolean, kid: Boolean, naming: String = "english", fetch: suspend (String) -> String = Net::get, send: Send = netSend,
): AnimeDetails? {
    if (kid) return null
    return AnimeDetails.of(animeIds(m, isAnime, fetch, send) ?: return null, naming, send)
}

/** What AniList and Kitsu add to an anime's page (anilist/media-details.ts, anime-characters.ts, kitsu.ts). */
data class AnimeDetails(
    val native: String? = null,
    val romaji: String? = null,
    val english: String? = null,
    val synonyms: List<String> = emptyList(),
    val next: Airing? = null,
    val characters: List<Character> = emptyList(),
    /** How many are watching it, have seen it, gave up on it: most first. */
    val watching: List<Share> = emptyList(),
    val related: List<Related> = emptyList(),
    /** Where it streams, by Kitsu. */
    val services: List<TitleFacts.Service> = emptyList(),
) {
    data class Airing(val episode: Int, val at: Long)
    data class Character(val id: String, val name: String, val photo: String?, val role: String?, val favourites: Int?)
    data class Share(val label: String, val count: Int)
    data class Related(val meta: Meta, /** "Sequel" */ val relation: String, val format: String?, /** Announced, and not out yet. */ val upcoming: Boolean = false)

    /** The names it goes by, other than the one the page has; label to text (anime-titles-block.tsx). */
    fun names(besides: String): List<Pair<String, String>> {
        val seen = mutableSetOf(besides.trim().lowercase())
        val out = listOf(trKey("Native Title") to native, trKey("Romaji") to romaji, trKey("English") to english).mapNotNull { (label, t) ->
            val text = t?.trim()?.ifEmpty { null }
            if (text == null || !seen.add(text.lowercase())) null else label to text
        }
        val more = synonyms.filter { it.lowercase() !in seen }.take(4)
        return if (more.isEmpty()) out else out + (trKey("Also Known As") to more.joinToString("  •  "))
    }

    companion object {
        private const val FIELDS = "id idMal title { romaji english native userPreferred } coverImage { extraLarge large } bannerImage format averageScore seasonYear countryOfOrigin description status"
        private const val QUERY = "query (\$id: Int) { Media(id: \$id) { title { native romaji english } synonyms nextAiringEpisode { airingAt episode } " +
            "stats { statusDistribution { status amount } } relations { edges { relationType(version: 2) node { type status startDate { year } $FIELDS } } } " +
            "characters(sort: [ROLE, FAVOURITES_DESC], perPage: 25, page: 1) { edges { role node { id favourites name { full } image { large medium } } } } } }"

        private val roles = mapOf("MAIN" to trKey("Main"), "SUPPORTING" to trKey("Supporting"), "BACKGROUND" to trKey("Background"))
        private val states = mapOf("CURRENT" to trKey("Watching"), "PLANNING" to trKey("Plan to Watch"), "COMPLETED" to trKey("Completed"), "DROPPED" to trKey("Dropped"), "PAUSED" to trKey("On Hold"), "REPEATING" to trKey("Rewatching"))
        private val formats = mapOf("TV" to trKey("TV"), "TV_SHORT" to trKey("TV Short"), "MOVIE" to trKey("Movie"), "SPECIAL" to trKey("Special"), "OVA" to trKey("OVA"), "ONA" to trKey("ONA"), "MUSIC" to trKey("Music"))
        private val relations = mapOf(
            "ADAPTATION" to trKey("Adaptation"), "PREQUEL" to trKey("Prequel"), "SEQUEL" to trKey("Sequel"), "PARENT" to trKey("Parent Story"), "SIDE_STORY" to trKey("Side Story"), "CHARACTER" to trKey("Character"), "SUMMARY" to trKey("Summary"),
            "ALTERNATIVE" to trKey("Alternative"), "SPIN_OFF" to trKey("Spin-off"), "SOURCE" to trKey("Source"), "COMPILATION" to trKey("Compilation"), "CONTAINS" to trKey("Contains"), "OTHER" to trKey("Other"),
        )

        /** to-meta.ts: by its MyAnimeList id where it has one. `naming` is "english", "romaji" or "native". */
        private fun meta(o: JsonObject, naming: String): Meta? {
            val id = o["id"].int ?: return null
            val english = o["title"]["english"].content
            val romaji = o["title"]["romaji"].content ?: o["title"]["userPreferred"].content
            val native = o["title"]["native"].content
            val name = when (naming) {
                "romaji" -> romaji ?: english ?: native
                "native" -> native ?: romaji ?: english
                else -> english ?: romaji ?: native
            } ?: return null
            return Meta(
                id = o["idMal"].int?.let { "mal:$it" } ?: "anilist:$id",
                type = if (o["format"].content == "MOVIE") "movie" else "series",
                name = name,
                poster = o["coverImage"]["large"].content ?: o["coverImage"]["extraLarge"].content,
                background = o["bannerImage"].content,
                description = o["description"].content?.replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), " ")?.replace(Regex("<[^>]+>"), "")?.replace(Regex("\\s+"), " ")?.trim(),
                releaseInfo = o["seasonYear"].int?.toString() ?: o["startDate"]["year"].int?.toString(),
                imdbRating = o["averageScore"].num?.let { oneDecimal(it / 10) },
            )
        }

        fun fromAniList(media: JsonObject, naming: String = "english"): AnimeDetails {
            val airing = media["nextAiringEpisode"]
            val at = airing["airingAt"].int
            val episode = airing["episode"].int
            return AnimeDetails(
                native = media["title"]["native"].content,
                romaji = media["title"]["romaji"].content,
                english = media["title"]["english"].content,
                synonyms = media["synonyms"].list.mapNotNull { it.text?.trim()?.ifEmpty { null } },
                next = if (at != null && episode != null) Airing(episode, at * 1000L) else null,
                watching = media["stats"].objects("statusDistribution").mapNotNull { s ->
                    val n = s["amount"].int?.takeIf { it > 0 } ?: return@mapNotNull null
                    s["status"].content?.let { Share(states[it] ?: it, n) }
                }.sortedByDescending { it.count },
                related = media["relations"].objects("edges").mapNotNull { e ->
                    val o = e["node"].obj ?: return@mapNotNull null
                    if (o["type"].content == "MANGA") return@mapNotNull null
                    val m = meta(o, naming) ?: return@mapNotNull null
                    val format = o["format"].content
                    Related(m, e["relationType"].text?.let { relations[it] } ?: "Related", format?.let { formats[it] ?: it }, o["status"].content == "NOT_YET_RELEASED")
                },
                characters = media["characters"].objects("edges").mapNotNull { e ->
                    val o = e["node"]
                    val id = o["id"].int ?: return@mapNotNull null
                    val name = o["name"]["full"].content?.trim() ?: return@mapNotNull null
                    Character(id.toString(), name, o["image"]["large"].content ?: o["image"]["medium"].content, e["role"].text?.let { roles[it] }, o["favourites"].int?.takeIf { it > 0 })
                },
            )
        }

        /** character-card.tsx formatCount: 842, "4.2K", "128K". */
        fun count(n: Int): String {
            if (n < 1000) return "$n"
            val k = n / 1000.0
            return if (k >= 100 || k == Math.rint(k)) "${floor(k + 0.5).toInt()}K" else "${oneDecimal(k)}K"
        }

        private val marks = listOf(
            "crunchyroll" to "crunchyroll.svg", "netflix" to "netflix.svg", "hulu" to "hulu.svg", "hidive" to "hidive.png", "amazon" to "prime.svg",
            "prime" to "prime.svg", "disney" to "disney.svg", "youtube" to "youtube.png", "apple" to "apple.svg", "max" to "max.svg",
        )

        /** A file in "Lists/services". */
        fun mark(service: String): String? = service.lowercase().let { s -> marks.firstOrNull { it.first in s }?.second }

        /** Kitsu's links to services, each once. */
        fun services(answer: JsonObject): List<TitleFacts.Service> {
            val names = answer.objects("included").filter { it["type"].text == "streamers" }
                .mapNotNull { i -> i["id"].text?.let { id -> i["attributes"]["siteName"].text?.let { id to it } } }.toMap()
            val seen = mutableSetOf<String>()
            return answer.objects("data").mapNotNull { l ->
                val id = l["relationships"]["streamer"]["data"]["id"].text ?: return@mapNotNull null
                val number = id.toIntOrNull() ?: return@mapNotNull null
                val url = l["attributes"]["url"].text?.takeIf { it.startsWith("http") } ?: return@mapNotNull null
                val name = names[id]?.takeIf { seen.add(it.lowercase()) } ?: return@mapNotNull null
                TitleFacts.Service(-number, name, link = url, mark = mark(name))
            }
        }

        /** Null for what isn't anime; the caller keeps it from a kid. */
        suspend fun of(ids: AnimeIds, naming: String = "english", send: Send = netSend): AnimeDetails = coroutineScope {
            val links = async {
                ids.kitsu?.let { send(HttpAsk("GET", "https://kitsu.io/api/edge/anime/$it/streaming-links?include=streamer&page%5Blimit%5D=20"))?.takeIf { r -> r.ok }?.json.obj }
            }
            var out = AnimeDetails()
            ids.aniList?.let { n ->
                val body = buildJsonObject {
                    put("query", QUERY)
                    put("variables", buildJsonObject { put("id", n) })
                }
                val r = send(HttpAsk("POST", "https://graphql.anilist.co", mapOf("Content-Type" to "application/json", "Accept" to "application/json"), body.toString()))
                r?.takeIf { it.ok }?.json["data"]["Media"].obj?.let { out = fromAniList(it, naming) }
            }
            links.await()?.let { out = out.copy(services = services(it)) }
            out
        }
    }
}
