package app.harbor.tv

import app.harbor.core.titles.aired
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonElement

/* What the services with skip times are asked, and what they said (SkipServices.swift). */

/** Where an episode, or a film, stands at the services that go by IMDb's numbers. */
data class SkipPlace(
    val imdb: String?,
    /** TheIntroDB takes TMDB's number as well. */
    val tmdb: String? = null,
    val season: Int? = null,
    val episode: Int? = null,
) {
    companion object {
        /** [aired]: where the show's IMDb page has the episode; [imdb]: the title's page there, for one that goes by another number. */
        fun of(titleId: String, numbers: Pair<Int, Int>?, aired: Pair<Int, Int>?, imdb: String?): SkipPlace? {
            val tt = (titleId.takeIf { it.startsWith("tt") } ?: imdb?.takeIf { it.startsWith("tt") })?.substringBefore(':')
            val tmdb = if (titleId.startsWith("tmdb:")) titleId.substringAfterLast(':') else null
            if (tt == null && tmdb == null) return null
            // An anime listing counts each season from 1: its own numbers would bring another season's times.
            if (aired == null && numbers != null && animeId(titleId)) return null
            val at = aired ?: numbers
            return SkipPlace(tt, tmdb, at?.first, at?.second)
        }

        /** For what plays, by its title's details. [playId]: what it is kept under. Nobody knows an addon's own title. */
        fun of(m: Meta, playId: String, videoId: String): SkipPlace? {
            if (!playId.startsWith("tt") && !playId.startsWith("tmdb:") && !animeId(playId)) return null
            if (m.type == "movie") return of(playId, null, null, m.imdb_id)
            val v = m.videos.firstOrNull { it.id == videoId }
            return of(playId, v?.let { it.season to it.episode } ?: seasonEpisode(playId, videoId), v?.aired?.let { it.season to it.episode }, m.imdb_id)
        }
    }
}

/** How IMDb and Kitsu know what plays, as far as it is certain. [whole] false: what was looked up wasn't all found, and may be later. */
data class SkipKnown(val place: SkipPlace? = null, val entry: SkipEntry? = null, val whole: Boolean = true)

/** An episode of an anime as Kitsu counts it, which leads to AniSkip. */
data class SkipEntry(val kitsu: Long, val episode: Int) {
    companion object {
        /** "kitsu:1:3". */
        fun of(id: String?): SkipEntry? {
            val parts = id?.split(':') ?: return null
            if (parts.size < 3 || parts[0] != "kitsu") return null
            return SkipEntry(parts[1].toLongOrNull() ?: return null, parts.last().toIntOrNull() ?: return null)
        }
    }
}

internal class SkipReply(val status: Int, val body: JsonElement?, val retryAfterSec: Long? = null)

/** Asks the services once for each episode and keeps what they said for the session. */
internal class SkipServices(
    private val http: suspend (url: String, bearer: String?) -> SkipReply,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** [body] null: it has nothing for this. */
    private class Said(val body: JsonElement?)

    private val had = ConcurrentHashMap<String, Said>()
    private val until = ConcurrentHashMap<String, Long>()

    /**
     * Asked without a length it gives its best times of each kind, for whatever length: those do when all were sent
     * in for a file as long as this one. Else it is asked for this length, and the first answer tells which times
     * are another release's.
     */
    suspend fun aniSkip(e: SkipEntry, durationMs: Long): SourceAnswer {
        val maps = get(SkipTimes.kitsuMappingsUrl(e.kitsu)) ?: return SourceAnswer.Failed
        val mal = SkipTimes.malId(maps.body) ?: return SourceAnswer()
        val best = get(SkipTimes.aniSkipUrl(mal, e.episode, 0))
        if (best != null && (durationMs <= 0 || SkipTimes.aniSkipFits(best.body, durationMs))) return SkipTimes.aniSkipAnswer(best.body, durationMs = durationMs)
        val said = get(SkipTimes.aniSkipUrl(mal, e.episode, Math.round(durationMs / 1000.0))) ?: return SourceAnswer.Failed
        return SkipTimes.aniSkipAnswer(said.body, any = best?.body, durationMs = durationMs)
    }

    suspend fun skipDb(p: SkipPlace, durationMs: Long): SourceAnswer {
        val imdb = p.imdb ?: return SourceAnswer()
        val said = get(SkipTimes.skipDbUrl(imdb, p.season, p.episode, durationMs / 1000)) ?: return SourceAnswer.Failed
        return SkipTimes.skipDbAnswer(said.body)
    }

    suspend fun theIntroDb(p: SkipPlace, durationMs: Long, key: String?): SourceAnswer {
        val said = get(SkipTimes.theIntroDbUrl(p), key) ?: return SourceAnswer.Failed
        return SkipTimes.theIntroDbAnswer(said.body, durationMs)
    }

    suspend fun introDbApp(p: SkipPlace): SourceAnswer {
        val said = get(SkipTimes.introDbAppUrl(p.imdb ?: return SourceAnswer(), p.season ?: return SourceAnswer(), p.episode ?: return SourceAnswer())) ?: return SourceAnswer.Failed
        return SkipTimes.introDbAppAnswer(said.body)
    }

    /** Null: it failed. */
    private suspend fun get(url: String, bearer: String? = null): Said? {
        // Another key may be told more.
        val key = url + bearer.orEmpty()
        had[key]?.let { return it }
        until[key]?.let { if (now() < it) return null }
        val r = try { http(url, bearer) } catch (e: CancellationException) { throw e } catch (e: Exception) { return null }
        if (r.status in 200..299 || r.status == 404) return Said(r.body.takeIf { r.status != 404 }).also { had[key] = it }
        // A refusal is let be for a while, that episode's only (cooldown.ts).
        until[key] = now() + (r.retryAfterSec ?: 60).coerceIn(0, 30 * 60) * 1000
        return null
    }
}
