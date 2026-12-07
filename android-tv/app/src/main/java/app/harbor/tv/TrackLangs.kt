package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/*
 * Which audio and subtitles a playback starts with, by the Mac's rules (track-preferences.ts):
 * what was chosen for the show comes first, then the profile's own languages from its Mac.
 */

/** A profile's audio and subtitle languages, as its Mac set them (Settings › Player), as language keys. */
data class TrackDefaults(
    val subLangs: List<String>,
    val audioLangs: List<String>,
    val subsOff: Boolean,
    /** Read from the profile's Mac, rather than this TV's language. */
    val fromMac: Boolean = false,
) {
    companion object {
        /** No Mac settings to go by: the TV's own language, then English. */
        fun fallback() = TrackDefaults(preferredLangs(), preferredLangs(), false)

        /** From the profile's synced `settings` document; what it leaves out falls back as the Mac's does. */
        fun from(settings: JsonObject?): TrackDefaults {
            if (settings == null) return fallback()
            fun list(field: String) = (settings[field] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull?.trim()?.takeIf(String::isNotEmpty) }.orEmpty()
            val general = list("preferredLanguages")
            val subs = list("preferredSubLangs").ifEmpty { general }.ifEmpty { listOf("English") }
            val audio = list("preferredAudioLangs").ifEmpty { general }.ifEmpty { listOf("English") }
            val off = (settings["subtitlesOffByDefault"] as? JsonPrimitive)?.booleanOrNull ?: false
            // "Original" stays as written: it means the title's own language, known only at playback.
            return TrackDefaults(subs.map(::macLangKey), audio.map(::macLangKey), off, fromMac = true)
        }
    }
}

/** The Mac's audio setting for "the title's own language" (audio-language.ts). */
internal const val ORIGINAL = "Original"

private fun macLangKey(name: String): String = if (name == ORIGINAL) ORIGINAL else langKey(name)

/** What was last chosen for one show on this TV: language keys, or [OFF_KEY] for subtitles off. */
data class ShowTracks(val text: String? = null, val audio: String? = null)

internal const val OFF_KEY = "off"

/** The languages to look for, best first, and whether subtitles start off. */
internal data class TrackPlan(val audio: List<String>, val text: List<String>, val textOff: Boolean)

/**
 * As trackPreferences() and subsOffFor() on the Mac. Japanese is dropped for a title that isn't
 * anime (unless nothing else is left), and "Original" becomes the title's language: Japanese for
 * anime, otherwise left out when the language isn't known.
 */
internal fun trackPlan(d: TrackDefaults, show: ShowTracks?, anime: Boolean, original: String? = null): TrackPlan {
    fun keepJa(langs: List<String>) = if (anime) langs else langs.filter { it != "ja" }.ifEmpty { langs }
    val originalKey = original?.let(::langKey)?.takeIf { it != "und" } ?: if (anime) "ja" else null
    val audioBase = keepJa(d.audioLangs.mapNotNull { if (it == ORIGINAL) originalKey else it }.distinct())
    val textBase = keepJa(d.subLangs.filter { it != ORIGINAL })
    fun first(pick: String?, rest: List<String>) = if (pick == null || pick == OFF_KEY) rest else listOf(pick) + rest.filter { it != pick }
    val off = show?.text?.let { it == OFF_KEY } ?: d.subsOff
    return TrackPlan(first(show?.audio, audioBase), first(show?.text, textBase), off)
}

/** Anime by its id or its genres, as the Mac tells (track-preferences.ts). */
internal fun isAnime(id: String, genres: List<String>): Boolean =
    id.startsWith("kitsu:") || id.startsWith("mal:") || genres.any { it.equals("anime", true) }

/**
 * The choices made per show on this TV, for each profile, kept across launches: the Mac keeps
 * its own the same way, on the machine (player-prefs.ts), and so does this TV.
 */
class TrackMemory(private val prefs: SharedPreferences) {
    private fun key(profile: String) = "tracks.$profile"

    private fun read(profile: String): JsonObject =
        runCatching { Parser.parseToJsonElement(prefs.getString(key(profile), null) ?: "{}").jsonObject }.getOrDefault(JsonObject(emptyMap()))

    fun get(profile: String, show: String): ShowTracks? {
        val o = read(profile)[show] as? JsonObject ?: return null
        fun s(k: String) = (o[k] as? JsonPrimitive)?.contentOrNull
        return ShowTracks(text = s("t"), audio = s("a"))
    }

    fun put(profile: String, show: String, change: (ShowTracks) -> ShowTracks) {
        val all = read(profile)
        val now = change(get(profile, show) ?: ShowTracks())
        val entry = buildJsonObject {
            now.text?.let { put("t", it) }
            now.audio?.let { put("a", it) }
            put("at", System.currentTimeMillis())
        }
        // The most recent 200 shows, as the Mac keeps.
        val kept = (all + (show to entry)).entries
            .sortedByDescending { ((it.value as? JsonObject)?.get("at") as? JsonPrimitive)?.longOrNull ?: 0L }
            .take(MAX_SHOWS).associate { it.key to it.value }
        prefs.edit().putString(key(profile), JsonObject(kept).toString()).apply()
    }

    private companion object { const val MAX_SHOWS = 200 }
}
