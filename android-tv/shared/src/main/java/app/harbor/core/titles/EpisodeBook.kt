package app.harbor.core.titles

import app.harbor.tv.CastMember
import app.harbor.tv.Net
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

@Serializable
data class EpisodeNote(
    val name: String? = null,
    val overview: String? = null,
    val still: String? = null,
    val aired: String? = null,
    val runtime: Int? = null,
    /** TMDB's own score, shown where IMDb has none. */
    val vote: Double? = null,
)

/** A part of a longer story, as TMDB's users divided the show. */
data class StoryArc(val id: String, val name: String, val episodes: List<SeasonEpisode>)

/** One episode's page (episode-detail.tsx). `people` photos are TMDB's. */
data class EpisodePage(
    val note: EpisodeNote,
    val imdb: String?,
    val people: List<CastMember> = emptyList(),
    val stills: List<String> = emptyList(),
)

/** "Season 2" and its like say no more than the number. */
internal fun isGenericSeason(name: String, number: Int): Boolean {
    val n = name.trim()
    return n.equals("Specials", true) && number == 0 || Regex("(season|series|staffel|saison|temporada|stagione|book)\\s*\\d+", RegexOption.IGNORE_CASE).matches(n)
}

/**
 * Asks TMDB, OMDb and Harbor's service about a show's episodes, and keeps what they said for the run.
 * `language` is the profile's ("de-DE"); `names` and `stories` are what each is asked in.
 */
class EpisodeBook(
    private val tmdb: TmdbAsk,
    private val service: String,
    private val language: String = "en-US",
    translateTitles: Boolean = true,
    translateOverviews: Boolean = true,
    private val fetch: suspend (String) -> String = Net::get,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    private val names = if (translateTitles) language else "en-US"
    private val stories = if (translateOverviews) language else "en-US"
    private val seasons = java.util.concurrent.ConcurrentHashMap<String, Map<Int, EpisodeNote>>()
    private val backup = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, Map<String, Double>>>()
    private val own = java.util.concurrent.ConcurrentHashMap<String, Map<String, Double>>()
    private val arcs = java.util.concurrent.ConcurrentHashMap<String, List<StoryArc>>()
    private val listed = java.util.concurrent.ConcurrentHashMap<String, List<TmdbSeason>>()
    private val pages = java.util.concurrent.ConcurrentHashMap<String, EpisodePage>()

    val hasKey: Boolean get() = tmdb.hasKey

    private fun spoken(l: String) = if (l.isEmpty()) emptyMap() else mapOf("language" to l)

    private suspend fun read(show: String, season: Int, l: String): Map<Int, EpisodeNote>? {
        val list = tmdb.get("tv/$show/season/$season", spoken(l))?.objects("episodes") ?: return null
        val out = LinkedHashMap<Int, EpisodeNote>()
        for (e in list) e["episode_number"].int?.let { out.putIfAbsent(it, note(e)) }
        return out
    }

    /** A season in the profile's language. Where TMDB has only the Japanese for it, in English. */
    suspend fun season(show: String, season: Int): Map<Int, EpisodeNote> {
        val key = "$show:$season"
        seasons[key]?.let { return it }
        var out = read(show, season, names) ?: return emptyMap()
        val base = names.lowercase().substringBefore('-')
        if (base !in listOf("", "en", "ja", "zh") && out.values.any { isForeign(it.name) || isForeign(it.overview) }) {
            read(show, season, "en-US")?.let { out = it }
        }
        if (stories != names) read(show, season, stories)?.let { other -> out = out.mapValues { (n, e) -> other[n]?.let { e.copy(overview = it.overview) } ?: e } }
        seasons[key] = out
        return out
    }

    /** The seasons as they stand with the show. */
    suspend fun seasons(show: String): List<TmdbSeason> {
        listed[show]?.let { return it }
        val all = tmdb.get("tv/$show", spoken(names))?.objects("seasons") ?: return emptyList()
        val out = all.mapNotNull { s ->
            s["season_number"].int?.let { TmdbSeason(it, s["name"].content?.trim(), s["overview"].content?.trim(), s["poster_path"].content?.let { p -> tmdbImage(p, "w500") }, s["air_date"].content) }
        }
        listed[show] = out
        return out
    }

    /** The seasons' names, those that say more than a number. */
    suspend fun seasonNames(show: String): Map<Int, String> =
        seasons(show).mapNotNull { s -> s.name?.takeUnless { isGenericSeason(it, s.number) }?.let { s.number to it } }.toMap()

    /** What TMDB says of one season, by the languages it has that in. */
    suspend fun story(show: String, season: Int, language: String): SeasonStory? {
        val base = language.lowercase().substringBefore('-').ifEmpty { "en" }
        val region = if ('-' in language) language.substringAfterLast('-').uppercase() else null
        val all = tmdb.get("tv/$show/season/$season/translations")?.objects("translations") ?: return null
        val ordered = all.filter { it["iso_3166_1"].content == region } + all.filter { it["iso_3166_1"].content != region }
        return SeasonStory.best(ordered.map { SeasonStory.of(it["data"]["overview"].content, it["iso_639_1"].content?.lowercase() ?: "und") }, base)
    }

    /** IMDb's by "2:4": OMDb's with the profile's key, over those of Harbor's service. */
    suspend fun scores(imdb: String?, season: Int, omdbKey: String?): Map<String, Double> {
        if (imdb == null || !Regex("tt\\d+").matches(imdb)) return emptyMap()
        return coroutineScope {
            val ours = async { served(imdb) }
            val theirs = async { omdb(imdb, season, omdbKey?.trim()?.ifEmpty { null }) }
            ours.await() + theirs.await()
        }
    }

    private fun usable(v: Double?) = v?.takeIf { it.isFinite() && it > 0 && it <= 10 }

    private suspend fun served(imdb: String): Map<String, Double> {
        backup[imdb]?.let { if (it.first > clock()) return it.second }
        val r = withTimeoutOrNull(5000) { getJson(fetch, "$service/api/imdb/episodes/$imdb") }
        val out = r["ratings"].obj.orEmpty().mapNotNull { (k, v) -> usable(v.num)?.let { k to it } }.toMap()
        backup[imdb] = clock() + (if (out.isEmpty()) 60_000 else 3_600_000) to out
        return out
    }

    private suspend fun omdb(imdb: String, season: Int, key: String?): Map<String, Double> {
        if (key == null || season < 1) return emptyMap()
        own["$imdb:$season"]?.let { return it }
        val o = getJson(fetch, "https://www.omdbapi.com/?i=$imdb&Season=$season&apikey=${encoded(key)}").obj ?: return emptyMap()
        if (o["Response"].text == "False") return emptyMap()
        val out = o.objects("Episodes").mapNotNull { e ->
            val n = e["Episode"].int ?: return@mapNotNull null
            usable(e["imdbRating"].num)?.let { "$season:$n" to it }
        }.toMap()
        own["$imdb:$season"] = out
        return out
    }

    /** The largest of the show's divisions by story, in its order; none where TMDB has none. */
    suspend fun arcs(show: String): List<StoryArc> {
        arcs[show]?.let { return it }
        val all = tmdb.get("tv/$show/episode_groups")?.objects("results") ?: return emptyList()
        val id = all.filter { it["type"].int == 5 }.sortedByDescending { it["group_count"].int ?: 0 }.firstOrNull()?.get("id").content
            ?: return emptyList<StoryArc>().also { arcs[show] = it }
        val groups = tmdb.get("tv/episode_group/${encoded(id)}")?.objects("groups") ?: return emptyList()
        val out = groups.sortedBy { it["order"].int ?: 0 }.mapNotNull { g ->
            val gid = g["id"].content ?: return@mapNotNull null
            val name = g["name"].content ?: return@mapNotNull null
            val episodes = g.objects("episodes").mapNotNull { e -> e["season_number"].int?.let { s -> e["episode_number"].int?.let { SeasonEpisode(s, it) } } }
            if (episodes.isEmpty()) null else StoryArc(gid, name, episodes)
        }
        arcs[show] = out
        return out
    }

    /** Null where TMDB doesn't know it. */
    suspend fun page(show: String, at: SeasonEpisode): EpisodePage? {
        val key = "$show:${at.season}:${at.episode}"
        pages[key]?.let { return it }
        val mine = language.lowercase().substringBefore('-')
        val art = if (mine in listOf("", "en")) "en,null" else "$mine,en,null"
        val raw = tmdb.get(
            "tv/$show/season/${at.season}/episode/${at.episode}",
            mapOf("append_to_response" to "credits,images,external_ids", "include_image_language" to art, "language" to names.ifEmpty { "en" }),
        ) ?: return null
        var note = note(raw, "original")
        // As it stands in the list, where the two are asked in different languages.
        seasons["$show:${at.season}"]?.get(at.episode)?.let { note = note.copy(name = it.name ?: note.name, overview = it.overview ?: note.overview) }
        val people = (raw["credits"].objects("cast") + raw["credits"].objects("guest_stars"))
            .sortedBy { it["order"].int ?: Int.MAX_VALUE }
            .distinctBy { it["id"].int }
            .mapNotNull { p ->
                val id = p["id"].int ?: return@mapNotNull null
                val name = p["name"].content ?: return@mapNotNull null
                CastMember(name, p["character"].content.orEmpty(), p["profile_path"].content?.let { tmdbImage(it, "w185") }, id.toLong())
            }
        val stills = raw["images"].objects("stills").mapNotNull { s -> s["file_path"].content?.let { tmdbImage(it, "w780") } }.take(12)
        return EpisodePage(note, raw["external_ids"]["imdb_id"].content, people, stills).also { pages[key] = it }
    }

    companion object {
        /** Has Japanese or Chinese in it. */
        private fun isForeign(s: String?) = s != null && s.any { it in '぀'..'ヿ' || it in '㐀'..'䶿' || it in '一'..'鿿' }

        fun note(e: JsonObject, width: String = "w780") = EpisodeNote(
            e["name"].content?.trim(), e["overview"].content?.trim(), e["still_path"].content?.let { tmdbImage(it, width) }, e["air_date"].content,
            e["runtime"].int?.takeIf { it > 0 }, e["vote_average"].num?.takeIf { it > 0 },
        )
    }
}
