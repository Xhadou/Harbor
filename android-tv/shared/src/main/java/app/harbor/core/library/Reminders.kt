package app.harbor.core.library

import app.harbor.tv.Parser
import app.harbor.tv.Video
import app.harbor.tv.isoMs
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** A show the profile wants to hear about, in the released app's own form (reminders.ts). */
data class Reminder(
    val id: String,
    val name: String,
    val poster: String? = null,
    val type: String = "series",
    val episodes: Boolean = true,
    val seasons: Boolean = true,
    val tone: Tone = Tone.chime,
    val lastNotifiedAt: Long = System.currentTimeMillis(),
    val createdAt: Long = System.currentTimeMillis(),
    /** The episodes out when it last looked, "season×episode"; null before the first look. */
    val seenKeys: List<String>? = null,
) {
    enum class Tone { chime, pulse, silent }

    sealed class News {
        data class Season(val season: Int) : News()
        data class Episode(val season: Int, val episode: Int) : News()
        data class Episodes(val count: Int) : News()
    }

    /** Takes in what is out now, and says what there is to tell (reminders-runner.tsx). */
    fun look(videos: List<Video>, now: Long = System.currentTimeMillis()): Pair<Reminder, News?> {
        val out = videos.mapNotNull { v -> v.released?.let(::isoMs)?.takeIf { it in 1..now }?.let { v to it } }.sortedBy { it.second }
        if (out.isEmpty()) return this to null
        fun key(v: Video) = "${v.season}x${v.episode}"
        val before = seenKeys ?: return copy(lastNotifiedAt = now, seenKeys = out.map { key(it.first) }.takeLast(kept)) to null
        val seen = before.toSet()
        val next = copy(lastNotifiedAt = now, seenKeys = (before + out.map { key(it.first) }.filter { it !in seen }.distinct()).takeLast(kept))
        // Older than this it isn't news any more: Harbor was closed that day.
        val new = out.filter { (v, at) -> key(v) !in seen && now - at <= fresh && at > createdAt }.map { it.first }
        val last = new.lastOrNull() ?: return next to null
        val lastSeason = out.filter { key(it.first) in seen }.maxOfOrNull { it.first.season } ?: 0
        if (seasons) new.firstOrNull { it.season > lastSeason }?.let { return next to News.Season(it.season) }
        if (!episodes) return next to null
        return next to if (new.size == 1) News.Episode(last.season, last.episode) else News.Episodes(new.size)
    }

    private companion object {
        const val fresh = 36L * 60 * 60 * 1000
        const val kept = 800
    }
}

/** Each profile's reminders, on this phone only, and which shows had news it hasn't looked at. */
class ReminderStore(private val store: LocalStore) {
    private fun key(profile: String) = "reminders.$profile"
    private fun unseenKey(profile: String) = "remindersUnseen.$profile"

    private fun JsonElement?.text() = (this as? JsonPrimitive)?.contentOrNull

    fun all(profile: String): Map<String, Reminder> {
        val o = store.string(key(profile))?.let { runCatching { Parser.parseToJsonElement(it) as JsonObject }.getOrNull() } ?: return emptyMap()
        return o.mapNotNull { (k, v) ->
            val r = v as? JsonObject ?: return@mapNotNull null
            k to Reminder(
                k, r["name"].text() ?: return@mapNotNull null, r["poster"].text(), r["type"].text() ?: "series",
                r["episodes"].text() != "false", r["seasons"].text() != "false",
                Reminder.Tone.entries.firstOrNull { it.name == r["tone"].text() } ?: Reminder.Tone.chime,
                r["lastNotifiedAt"].text()?.toLongOrNull() ?: 0, r["createdAt"].text()?.toLongOrNull() ?: 0,
                (r["seenKeys"] as? JsonArray)?.mapNotNull { it.text() },
            )
        }.toMap()
    }

    fun keep(all: Map<String, Reminder>, profile: String) {
        if (all.isEmpty()) return store.remove(key(profile))
        val o = JsonObject(all.mapValues { (_, r) ->
            JsonObject(buildMap {
                put("id", JsonPrimitive(r.id)); put("name", JsonPrimitive(r.name)); r.poster?.let { put("poster", JsonPrimitive(it)) }
                put("type", JsonPrimitive(r.type)); put("episodes", JsonPrimitive(r.episodes)); put("seasons", JsonPrimitive(r.seasons))
                put("tone", JsonPrimitive(r.tone.name)); put("lastNotifiedAt", JsonPrimitive(r.lastNotifiedAt)); put("createdAt", JsonPrimitive(r.createdAt))
                r.seenKeys?.let { put("seenKeys", JsonArray(it.map(::JsonPrimitive))) }
            })
        })
        store.set(o.toString(), key(profile))
    }

    fun unseen(profile: String): List<String> = store.string(unseenKey(profile))?.split('\n')?.filter { it.isNotEmpty() }.orEmpty()

    fun keepUnseen(ids: List<String>, profile: String) =
        if (ids.isEmpty()) store.remove(unseenKey(profile)) else store.set(ids.joinToString("\n"), unseenKey(profile))
}
