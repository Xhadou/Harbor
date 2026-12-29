package app.harbor.tv

import android.content.SharedPreferences
import app.harbor.shared.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.FormBody
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import java.util.concurrent.ConcurrentHashMap

/*
 * MyAnimeList and AniList progress, as the Mac's mal/sync.ts and anilist/sync.ts keep it: from
 * 90 s in an untouched or planned title goes to Watching, and from 70% the episode is written
 * as progress, finishing it at the last episode, or counted as a rewatch on a finished title.
 * The connection comes from the profile's Mac through the vault; the TV only refreshes
 * MyAnimeList's token. Anime is matched by its Kitsu id.
 */

/** The anime playing, as the lists know it: a Kitsu entry and the episode within it. */
data class AnimeTarget(val kitsu: Long, val episode: Int) {
    companion object {
        /** From the video's id: `kitsu:42:8` is episode 8, `kitsu:42` (a film) episode 1. Anything else isn't matched. */
        fun of(videoId: String): AnimeTarget? {
            if (!videoId.startsWith("kitsu:")) return null
            val parts = videoId.split(':')
            val kitsu = parts.getOrNull(1)?.toLongOrNull() ?: return null
            val episode = if (parts.size >= 3) parts.last().toIntOrNull() ?: return null else 1
            return if (episode >= 1) AnimeTarget(kitsu, episode) else null
        }
    }
}

/**
 * A list entry as the service holds it. `completed`: its status is completed; `rewatching`:
 * MyAnimeList's is_rewatching or AniList's REPEATING; `repeat`: rewatches counted so far.
 */
data class ListEntry(val progress: Int, val completed: Boolean = false, val rewatching: Boolean = false, val planning: Boolean = false, val repeat: Int = 0)

/** What to write for an episode watched to 70%. */
sealed interface ListWrite {
    /** A first watch: the episode as progress, completed at the last one. */
    data class Progress(val episode: Int, val completed: Boolean) : ListWrite
    /** A rewatch started or carried on: the episode as rewatch progress. */
    data class Rewatch(val episode: Int) : ListWrite
    /** The rewatch's last episode: completed again, with one more rewatch counted. */
    data class RewatchDone(val episode: Int, val times: Int) : ListWrite
    /** Past the entry's episodes: AniList looks for the later cour that aired it; MyAnimeList leaves it. */
    data object Beyond : ListWrite
}

internal object ListPlan {
    /**
     * The Mac's syncMalProgress/syncAnimeProgress decision; null writes nothing. [finishedAt] is
     * the episode at which this title was last completed here, so the finale's replay doesn't
     * start a phantom rewatch.
     */
    fun progress(entry: ListEntry?, total: Int, episode: Int, countRewatches: Boolean, finishedAt: Int?): ListWrite? {
        if (episode < 1) return null
        if (total > 0 && episode > total) return ListWrite.Beyond
        if (entry != null && (entry.completed || entry.rewatching)) {
            // Off: a finished entry stays exactly as the user set it.
            if (!countRewatches) return null
            if (finishedAt != null && entry.completed && episode >= finishedAt) return null
            if (entry.rewatching && total > 0 && episode >= total) return ListWrite.RewatchDone(total, entry.repeat + 1)
            // Starting a rewatch ignores the completed progress; carrying one on only moves forward.
            if (entry.rewatching && episode <= entry.progress) return null
            return ListWrite.Rewatch(episode)
        }
        if (episode <= (entry?.progress ?: 0)) return null
        return ListWrite.Progress(episode, completed = total > 0 && episode >= total)
    }

    /** Before 70%: only a title not on the list, or still planned and not yet fully watched, becomes Watching. */
    fun marksWatching(entry: ListEntry?, total: Int): Boolean =
        entry == null || (entry.planning && !(total > 0 && entry.progress >= total))

    /** A request AniList refused for its token (anilist/errors.ts isAuthenticationError). */
    fun anilistAuthError(code: Int, body: String): Boolean {
        if (code == 401) return true
        if (code != 400 && code != 200) return false
        val errors = runCatching { Parser.parseToJsonElement(body).jsonObject["errors"] as? JsonArray }.getOrNull() ?: return false
        return errors.any { e ->
            val m = ((e as? JsonObject)?.get("message") as? JsonPrimitive)?.contentOrNull?.trim() ?: return@any false
            Regex("^(invalid token|token (?:has )?expired|unauthenticated)\\.?$", RegexOption.IGNORE_CASE).matches(m)
        }
    }

    /** MyAnimeList's and AniList's ids in Kitsu's mappings. */
    fun kitsuMappings(o: JsonObject): Pair<Long?, Long?> {
        val data = o["data"] as? JsonArray ?: return null to null
        fun id(site: String) = data.firstNotNullOfOrNull { d ->
            val a = (d as? JsonObject)?.get("attributes") as? JsonObject
            if ((a?.get("externalSite") as? JsonPrimitive)?.contentOrNull == site) (a["externalId"] as? JsonPrimitive)?.contentOrNull?.toLongOrNull() else null
        }
        return id("myanimelist/anime") to id("anilist/anime")
    }
}

/** An AniList entry with its first sequel, as ENTRY_QUERY reads it. */
internal data class MediaNode(val id: Long, val episodes: Int, val finished: Boolean, val entry: ListEntry?, val sequel: MediaNode? = null)

/** The later cour that aired an episode, and the episode within it. */
internal data class SplitEntry(val mediaId: Long, val episode: Int, val total: Int, val entry: ListEntry?)

/**
 * AniList splits a franchise into cours that Kitsu keeps as one entry; numbering runs on across
 * the split, so a finished entry's count is taken off until the sequel holding the episode is
 * found (resolveSplitEntry on the Mac). Only finished entries are passed: an airing one may not
 * have its full count yet.
 */
internal suspend fun splitEntry(media: MediaNode, target: Int, fetch: suspend (Long) -> MediaNode?): SplitEntry? {
    val seen = mutableSetOf(media.id)
    var current = media
    var remaining = target
    repeat(4) {
        val total = current.episodes
        if (!current.finished || total <= 0 || remaining <= total) return null
        remaining -= total
        val sequel = current.sequel ?: return null
        if (!seen.add(sequel.id)) return null
        if (sequel.episodes > 0 && remaining <= sequel.episodes) return SplitEntry(sequel.id, remaining, sequel.episodes, sequel.entry)
        current = fetch(sequel.id) ?: return null
    }
    return null
}

/**
 * One playback's list updates: Watching once from 90 s, the episode once from 70% (the Mac's
 * TASTE_MIN_SEC and SYNC_RATIO) or the watched `point` the profile chose.
 */
class AnimeWatch(point: Double? = null, private val send: (ready: Boolean) -> Unit) {
    private var sent = 0
    private val share = point ?: CW_WATCHED_RATIO

    fun at(pos: Long, dur: Long) {
        if (pos < MIN_MS) return
        if (dur > 0 && pos.toDouble() / dur >= share) { if (sent < 2) { sent = 2; send(true) } }
        else if (sent < 1) { sent = 1; send(false) }
    }

    companion object { private const val MIN_MS = 90_000L }
}

/** MyAnimeList's renewal: its token endpoint, asked directly with the app's public id and no secret. */
internal fun malRefreshForm(clientId: String, refresh: String): FormBody =
    FormBody.Builder().add("client_id", clientId).add("grant_type", "refresh_token").add("refresh_token", refresh).build()

class AnimeLists(private val prefs: SharedPreferences, private val trackers: Trackers) {
    private val ids = ConcurrentHashMap<Long, Pair<Long?, Long?>>()
    private val inflight = ConcurrentHashMap.newKeySet<String>()
    /** A finish counted in this run, movies included (the Mac's rewatchCompleted). */
    private val finishedNow = ConcurrentHashMap<String, Int>()
    private val refreshing = Mutex()

    /**
     * Tells the profile's list about this episode: `ready` once watched to 70%, else only that
     * it's being watched. Never throws.
     */
    suspend fun push(profile: String, t: Tracker, target: AnimeTarget, ready: Boolean, countRewatches: Boolean) {
        if (!t.anime) return
        val flight = "$profile|${t.name}|${target.kitsu}|${target.episode}|$ready"
        if (!inflight.add(flight)) return
        try {
            val (mal, anilist) = ids(target.kitsu)
            val media = (if (t == Tracker.Mal) mal else anilist)
            if (media == null) { android.util.Log.i("HarborTV", "${t.label}: no entry for this anime"); return }
            if (t == Tracker.Mal) pushMal(profile, media, target, ready, countRewatches)
            else pushAniList(profile, media, target, ready, countRewatches)
        } catch (e: Exception) {
            android.util.Log.w("HarborTV", "${t.label} progress failed: ${e.javaClass.simpleName}")
        } finally {
            inflight.remove(flight)
        }
    }

    // ------------------------------------------------------------ MyAnimeList

    private suspend fun pushMal(profile: String, id: Long, target: AnimeTarget, ready: Boolean, countRewatches: Boolean) {
        val (code, body) = mal(profile, "GET", "/anime/$id?fields=num_episodes,my_list_status", null) ?: return
        if (code != 200) { android.util.Log.w("HarborTV", "MyAnimeList entry: HTTP $code"); return }
        val o = Parser.parseToJsonElement(body).jsonObject
        val total = o.num("num_episodes")?.toInt() ?: 0
        val entry = (o["my_list_status"] as? JsonObject)?.let {
            val status = it.str("status")
            ListEntry(
                it.num("num_episodes_watched")?.toInt() ?: 0, completed = status == "completed",
                rewatching = (it["is_rewatching"] as? JsonPrimitive)?.booleanOrNull == true, planning = status == "plan_to_watch",
                repeat = it.num("num_times_rewatched")?.toInt() ?: 0,
            )
        }
        if (!ready) {
            if (ListPlan.marksWatching(entry, total)) malSave(profile, id, mapOf("status" to "watching"), null)
            return
        }
        val key = finishKey(profile, Tracker.Mal, target)
        when (val w = ListPlan.progress(entry, total, target.episode, countRewatches, finishedAt(key))) {
            null, ListWrite.Beyond -> Unit
            is ListWrite.Progress -> {
                val ok = malSave(profile, id, mapOf("num_watched_episodes" to "${w.episode}", "status" to if (w.completed) "completed" else "watching"), w.episode)
                if (ok && w.completed) rememberFinish(key, w.episode)
            }
            is ListWrite.Rewatch -> {
                forgetFinish(key)
                malSave(profile, id, mapOf("num_watched_episodes" to "${w.episode}", "status" to "watching", "is_rewatching" to "true"), w.episode)
            }
            is ListWrite.RewatchDone -> {
                val fields = mapOf(
                    "num_watched_episodes" to "${w.episode}", "status" to "completed", "is_rewatching" to "false", "num_times_rewatched" to "${w.times}",
                )
                if (malSave(profile, id, fields, w.episode)) rememberFinish(key, target.episode)
            }
        }
    }

    /** Writes the fields; true when MyAnimeList answers with the episode count asked for (or any success without one). */
    private suspend fun malSave(profile: String, id: Long, fields: Map<String, String>, expect: Int?): Boolean {
        val form = FormBody.Builder().apply { fields.forEach { (k, v) -> add(k, v) } }.build()
        val (code, body) = mal(profile, "PATCH", "/anime/$id/my_list_status", form) ?: return false
        val ok = code == 200 && (expect == null || Parser.parseToJsonElement(body).jsonObject.num("num_episodes_watched")?.toInt() == expect)
        log(Tracker.Mal, code, ok)
        return ok
    }

    /** A MyAnimeList request with the profile's token, refreshed first when it ran out and again on a 401. Null without a connection. */
    private suspend fun mal(profile: String, method: String, path: String, body: RequestBody?): Pair<Int, String>? {
        val owner = trackers.serving(profile, Tracker.Mal)
        var s = trackers.session(profile, Tracker.Mal) ?: return null
        if (s.expiresAt <= System.currentTimeMillis()) s = refreshMal(owner, s) ?: return null
        val first = http(method, "$MAL_API$path", body, s.access)
        if (first.first != 401) return first
        val next = refreshMal(owner, s) ?: return null
        return http(method, "$MAL_API$path", body, next.access)
    }

    /** A new MyAnimeList token for the old (both rotate), saved for the profile's vault; a refused one is cleared here only. */
    private suspend fun refreshMal(owner: String, old: TrackerSession): TrackerSession? = refreshing.withLock { refreshMalLocked(owner, old) }

    private suspend fun refreshMalLocked(owner: String, old: TrackerSession): TrackerSession? {
        val cur = trackers.session(owner, Tracker.Mal) ?: return null
        // Another push refreshed it while this one waited.
        if (cur.access != old.access && cur.expiresAt > System.currentTimeMillis()) return cur
        val refresh = cur.refresh ?: return null
        if (BuildConfig.MAL_CLIENT_ID.isEmpty()) return null
        val (code, body) = http("POST", MAL_TOKEN, malRefreshForm(BuildConfig.MAL_CLIENT_ID, refresh), null)
        if (code == 400 || code == 401) {
            android.util.Log.w("HarborTV", "MyAnimeList refresh refused: HTTP $code")
            trackers.save(owner, Tracker.Mal, null, quiet = true)
            return null
        }
        if (code != 200) { android.util.Log.w("HarborTV", "MyAnimeList refresh: HTTP $code"); return null }
        val o = Parser.parseToJsonElement(body).jsonObject
        val access = o.str("access_token") ?: return null
        val next = TrackerSession(access, o.str("refresh_token") ?: refresh, System.currentTimeMillis() + (o.num("expires_in") ?: 0) * 1000, cur.username)
        trackers.save(owner, Tracker.Mal, next)
        return next
    }

    // ------------------------------------------------------------ AniList

    private suspend fun pushAniList(profile: String, id: Long, target: AnimeTarget, ready: Boolean, countRewatches: Boolean) {
        val media = aniMedia(profile, id) ?: return
        if (!ready) {
            if (ListPlan.marksWatching(media.entry, media.episodes)) {
                val saved = aniList(profile, SAVE_STATUS, buildJsonObject { put("mediaId", id); put("status", "CURRENT") })
                log(Tracker.AniList, null, saved != null)
            }
            return
        }
        val key = finishKey(profile, Tracker.AniList, target)
        when (val w = ListPlan.progress(media.entry, media.episodes, target.episode, countRewatches, finishedAt(key))) {
            null -> Unit
            ListWrite.Beyond -> {
                val split = splitEntry(media, target.episode) { aniMedia(profile, it) } ?: return
                val sibling = split.entry
                if (sibling != null && (sibling.completed || sibling.rewatching)) return
                if (split.episode <= (sibling?.progress ?: 0)) return
                aniSave(profile, SAVE, split.mediaId, split.episode, if (split.total > 0 && split.episode >= split.total) "COMPLETED" else "CURRENT")
            }
            is ListWrite.Progress -> {
                if (aniSave(profile, SAVE, id, w.episode, if (w.completed) "COMPLETED" else "CURRENT") && w.completed) rememberFinish(key, w.episode)
            }
            is ListWrite.Rewatch -> {
                forgetFinish(key)
                aniSave(profile, SAVE, id, w.episode, "REPEATING")
            }
            is ListWrite.RewatchDone -> {
                val vars = buildJsonObject { put("mediaId", id); put("progress", w.episode); put("repeat", w.times) }
                val saved = aniList(profile, SAVE_REWATCH_DONE, vars)
                val ok = saved.savedProgress() == w.episode
                log(Tracker.AniList, null, ok)
                if (ok) rememberFinish(key, target.episode)
            }
        }
    }

    private suspend fun aniSave(profile: String, query: String, mediaId: Long, progress: Int, status: String): Boolean {
        val saved = aniList(profile, query, buildJsonObject { put("mediaId", mediaId); put("progress", progress); put("status", status) })
        val ok = saved.savedProgress() == progress
        log(Tracker.AniList, null, ok)
        return ok
    }

    private fun JsonObject?.savedProgress() = (this?.get("SaveMediaListEntry") as? JsonObject)?.num("progress")?.toInt()

    private suspend fun aniMedia(profile: String, id: Long): MediaNode? =
        (aniList(profile, ENTRY, buildJsonObject { put("id", id) })?.get("Media") as? JsonObject)?.let(::mediaNode)

    private fun mediaNode(o: JsonObject): MediaNode? {
        val id = o.num("id") ?: return null
        val e = o["mediaListEntry"] as? JsonObject
        val status = e?.str("status")
        val entry = e?.let {
            ListEntry(
                it.num("progress")?.toInt() ?: 0, completed = status == "COMPLETED", rewatching = status == "REPEATING",
                planning = status == "PLANNING", repeat = it.num("repeat")?.toInt() ?: 0,
            )
        }
        val sequel = ((o["relations"] as? JsonObject)?.get("edges") as? JsonArray)?.firstNotNullOfOrNull { edge ->
            val eo = edge as? JsonObject ?: return@firstNotNullOfOrNull null
            if (eo.str("relationType") != "SEQUEL") return@firstNotNullOfOrNull null
            (eo["node"] as? JsonObject)?.let(::mediaNode)
        }
        return MediaNode(id, o.num("episodes")?.toInt() ?: 0, o.str("status") == "FINISHED", entry, sequel)
    }

    /**
     * An AniList query with the profile's token; its `data`, or null when it failed. AniList's
     * tokens don't refresh: one it refuses is cleared here only, and an expired one isn't sent.
     */
    private suspend fun aniList(profile: String, query: String, variables: JsonObject): JsonObject? {
        val s = trackers.session(profile, Tracker.AniList) ?: return null
        if (s.expiresAt <= System.currentTimeMillis()) return null
        val payload = buildJsonObject { put("query", query); put("variables", variables) }.toString()
        var (code, body) = http("POST", ANILIST, payload.toRequestBody(JSON), s.access)
        // One short wait absorbs a burst; the Mac waits the same at most.
        if (code == 429) { delay(5_000); http("POST", ANILIST, payload.toRequestBody(JSON), s.access).let { code = it.first; body = it.second } }
        if (ListPlan.anilistAuthError(code, body)) {
            android.util.Log.w("HarborTV", "AniList refused the token: HTTP $code")
            val owner = trackers.serving(profile, Tracker.AniList)
            if (trackers.session(owner, Tracker.AniList)?.access == s.access) trackers.save(owner, Tracker.AniList, null, quiet = true)
            return null
        }
        if (code != 200) { android.util.Log.w("HarborTV", "AniList: HTTP $code"); return null }
        val o = runCatching { Parser.parseToJsonElement(body).jsonObject }.getOrNull() ?: return null
        if ((o["errors"] as? JsonArray)?.isNotEmpty() == true) { android.util.Log.w("HarborTV", "AniList: query refused"); return null }
        return o["data"] as? JsonObject
    }

    // ------------------------------------------------------------ shared

    /** MyAnimeList's and AniList's ids for a Kitsu entry: ARM first, as the Mac asks, then Kitsu's own mappings. */
    private suspend fun ids(kitsu: Long): Pair<Long?, Long?> {
        ids[kitsu]?.let { return it }
        val arm = runCatching { Parser.parseToJsonElement(Net.get("https://relations.yuna.moe/api/ids?source=kitsu&id=$kitsu")).jsonObject }.getOrNull()
        var mal = arm?.num("myanimelist") ?: arm?.num("mal")
        var anilist = arm?.num("anilist")
        if (mal == null || anilist == null) {
            runCatching { Parser.parseToJsonElement(Net.get("https://kitsu.io/api/edge/anime/$kitsu/mappings")).jsonObject }.getOrNull()
                ?.let(ListPlan::kitsuMappings)?.let { (m, a) -> mal = mal ?: m; anilist = anilist ?: a }
        }
        return (mal to anilist).also { if (mal != null || anilist != null) ids[kitsu] = it }
    }

    private fun finishKey(profile: String, t: Tracker, target: AnimeTarget) = "$profile|${t.name}|kitsu:${target.kitsu}"

    private fun finishedAt(key: String): Int? = finishedNow[key] ?: stored()[key]

    /** Kept across restarts for multi-episode titles only: a film's replay can't be told from its own last ticks. */
    @Synchronized private fun rememberFinish(key: String, episode: Int) {
        finishedNow[key] = episode
        if (episode > 1) writeStored(stored() + (key to episode))
    }

    @Synchronized private fun forgetFinish(key: String) {
        finishedNow.remove(key)
        val all = stored()
        if (key in all) writeStored(all - key)
    }

    private fun stored(): Map<String, Int> {
        val raw = prefs.getString(FINISHED, null) ?: return emptyMap()
        return runCatching {
            Parser.parseToJsonElement(raw).jsonObject.mapNotNull { (k, v) -> (v as? JsonPrimitive)?.longOrNull?.toInt()?.let { k to it } }.toMap()
        }.getOrDefault(emptyMap())
    }

    private fun writeStored(all: Map<String, Int>) {
        prefs.edit().putString(FINISHED, buildJsonObject { all.forEach { (k, v) -> put(k, v) } }.toString()).apply()
    }

    /** `code` when the service gave one here; AniList's failures are logged where they happen. */
    private fun log(t: Tracker, code: Int?, ok: Boolean) {
        if (ok) android.util.Log.i("HarborTV", "${t.label} progress recorded")
        else android.util.Log.w("HarborTV", "${t.label} progress not confirmed" + (code?.let { ": HTTP $it" } ?: ""))
    }

    private suspend fun http(method: String, url: String, body: RequestBody?, bearer: String?): Pair<Int, String> = withContext(Dispatchers.IO) {
        val b = Request.Builder().url(url).header("Accept", "application/json")
        bearer?.let { b.header("Authorization", "Bearer $it") }
        b.method(method, body)
        Net.client.newCall(b.build()).execute().use { it.code to (it.body?.string() ?: "") }
    }

    private fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
    private fun JsonObject.num(k: String) = (this[k] as? JsonPrimitive)?.longOrNull

    companion object {
        private const val FINISHED = "animeLists.finished.v1"
        private const val MAL_API = "https://api.myanimelist.net/v2"
        private const val MAL_TOKEN = "https://myanimelist.net/v1/oauth2/token"
        private const val ANILIST = "https://graphql.anilist.co"
        private val JSON = "application/json".toMediaType()

        private const val ENTRY = """query (${'$'}id: Int) {
  Media(id: ${'$'}id, type: ANIME) {
    id episodes status
    mediaListEntry { id progress status repeat }
    relations { edges { relationType node { id episodes status mediaListEntry { id progress status } } } }
  }
}"""
        private const val SAVE = """mutation (${'$'}mediaId: Int, ${'$'}progress: Int, ${'$'}status: MediaListStatus) {
  SaveMediaListEntry(mediaId: ${'$'}mediaId, progress: ${'$'}progress, status: ${'$'}status) { id progress status }
}"""
        // AniList counts a finished rewatch by `repeat`, which a status change alone doesn't bump.
        private const val SAVE_REWATCH_DONE = """mutation (${'$'}mediaId: Int, ${'$'}progress: Int, ${'$'}repeat: Int) {
  SaveMediaListEntry(mediaId: ${'$'}mediaId, progress: ${'$'}progress, status: COMPLETED, repeat: ${'$'}repeat) { id progress status repeat }
}"""
        private const val SAVE_STATUS = """mutation (${'$'}mediaId: Int, ${'$'}status: MediaListStatus) {
  SaveMediaListEntry(mediaId: ${'$'}mediaId, status: ${'$'}status) { id status }
}"""
    }
}
