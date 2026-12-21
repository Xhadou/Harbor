package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/** The source a title was last played from: what a Continue Watching card carries on with. */
data class LastSource(val videoId: String, val url: String, val addon: String?, val bingeGroup: String?)

/**
 * Of a video's streams, the one that carries on from the source last played: the very same
 * link first; else the same release from the same addon (its bingeGroup), which is how the next
 * episode of a show keeps to the release the last one played from. Nothing else counts as
 * carrying on: the caller then shows the list, where the choice is the viewer's.
 */
internal fun resumePick(streams: List<Stream>, last: LastSource?): Stream? {
    if (last == null) return null
    val playable = streams.filter { it.playable }
    return playable.firstOrNull { it.url == last.url }
        ?: playable.firstOrNull { last.bingeGroup != null && it.bingeGroup == last.bingeGroup && it.addon == last.addon }
}

/**
 * What a list of sources says on the one [resumePick] would carry on with: the source this video
 * was played from, or for another episode of the show, the release the last one played from.
 */
internal fun lastPlayedMark(s: Stream, streams: List<Stream>, last: LastSource?, videoId: String?): String? = when {
    last == null || s !== resumePick(streams, last) -> null
    s.url == last.url || last.videoId == videoId -> "LAST PLAYED"
    else -> "SAME RELEASE AS LAST TIME"
}

/** Each profile's last source per title, on this TV: links are this TV's addons' own. */
class SourceMemory(private val prefs: SharedPreferences) {
    private fun key(profile: String) = "sources.$profile"

    private fun read(profile: String): JsonObject =
        runCatching { Json.parseToJsonElement(prefs.getString(key(profile), null) ?: "{}").jsonObject }.getOrDefault(JsonObject(emptyMap()))

    fun get(profile: String, title: String): LastSource? {
        val o = read(profile)[title] as? JsonObject ?: return null
        fun s(k: String) = (o[k] as? JsonPrimitive)?.contentOrNull
        return LastSource(s("v") ?: return null, s("u") ?: return null, s("a"), s("b"))
    }

    fun put(profile: String, title: String, source: LastSource) {
        val entry = buildJsonObject {
            put("v", source.videoId); put("u", source.url)
            source.addon?.let { put("a", it) }
            source.bingeGroup?.let { put("b", it) }
            put("at", System.currentTimeMillis())
        }
        // The most recent titles only: Continue Watching never holds more than these.
        val kept = (read(profile) + (title to entry)).entries
            .sortedByDescending { ((it.value as? JsonObject)?.get("at") as? JsonPrimitive)?.longOrNull ?: 0L }
            .take(MAX_TITLES).associate { it.key to it.value }
        prefs.edit().putString(key(profile), JsonObject(kept).toString()).apply()
    }

    private companion object { const val MAX_TITLES = 120 }
}
