package app.harbor.core.subtitles

import app.harbor.core.streams.int
import app.harbor.core.streams.obj
import app.harbor.core.streams.text
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.util.concurrent.ConcurrentHashMap

/**
 * How subtitle sites know an anime's episode (anime-numbering.ts). Its own entry counts from one in each cour; the
 * sites go by IMDb, and by the running number for a show that never stopped.
 */
data class AnimeNumbers(
    val imdb: String? = null,
    /** Null for a show counted through. */
    val season: Int? = null,
    val episode: Int? = null,
) {
    companion object {
        /** "kitsu:7442:5" → ("kitsu", 7442). */
        fun entry(id: String): Pair<String, Int>? {
            val p = id.split(':')
            if (p.size < 2 || p[0] !in listOf("kitsu", "mal", "anilist", "anidb")) return null
            return p[0] to (p[1].toIntOrNull() ?: return null)
        }

        /** From AniZip's page of the entry. An entry over two seasons or more is one long run. */
        fun read(page: JsonObject, episode: Int?): AnimeNumbers {
            var out = AnimeNumbers(imdb = page["mappings"].obj?.get("imdb_id").text?.takeIf { it.startsWith("tt") })
            val all = page["episodes"].obj
            if (episode == null || episode <= 0 || all == null) return out
            fun whole(o: JsonObject?, k: String): Int? = o?.get(k).int?.takeIf { it > 0 }
            if (all.values.mapNotNull { whole(it.obj, "seasonNumber") }.toSet().size >= 2) return out.copy(episode = episode)
            val e = all[episode.toString()].obj
            val s = whole(e, "seasonNumber")
            val n = whole(e, "episodeNumber")
            if (s != null && n != null) out = out.copy(season = s, episode = n)
            return out
        }
    }
}

/** Looks them up, once for each entry. */
class AnimeNumberBook {
    private val pages = ConcurrentHashMap<String, JsonObject>()

    /** Null for what isn't one of an anime site's own entries, and where nothing is known of it. */
    suspend fun find(videoId: String, episode: Int?, http: SubtitleHTTP = OkHttpSubtitleHTTP()): AnimeNumbers? {
        val (site, number) = AnimeNumbers.entry(videoId) ?: return null
        val key = "${site}_id=$number"
        val page = pages[key] ?: run {
            val answer = runCatchingSubtitle { http.get(SubtitleRequest("https://api.ani.zip/mappings?$key"), 12.0, 8 shl 20, false) }
            val found = answer?.takeIf { it.ok }?.let { runCatching { Json.parseToJsonElement(String(it.body)) as? JsonObject }.getOrNull() } ?: return null
            if (pages.size > 200) pages.clear()
            pages[key] = found
            found
        }
        return AnimeNumbers.read(page, episode).takeIf { it != AnimeNumbers() }
    }

    companion object {
        val shared = AnimeNumberBook()
    }
}
