package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull

/** The Mac's names for when something counts as watched, in percent; null in either is "not chosen". */
internal const val ANIME_WATCHED = "animeWatchedThreshold"
internal const val TITLES_WATCHED = "nonAnimeWatchedThreshold"

/** The choices offered, in percent. */
internal val WATCHED_POINTS = (50..100 step 5).toList()

/** A synced value as the Mac reads it: a real number held within 50 to 100, anything else not chosen. */
internal fun watchedPercent(v: JsonElement?): Double? =
    (v as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it.isFinite() }?.coerceIn(50.0, 100.0)

/**
 * The share of its length past which a title counts as watched, as the profile chose it. Null
 * where nobody has: each place then keeps the mark it always had (70% ticks, 90% finishes).
 */
internal data class WatchedPoints(val titles: Double? = null, val anime: Double? = null) {
    val chosen get() = titles != null || anime != null
    fun of(anime: Boolean): Double? = if (anime) this.anime else titles

    companion object {
        fun from(settings: JsonObject?) = WatchedPoints(
            titles = watchedPercent(settings?.get(TITLES_WATCHED))?.div(100),
            anime = watchedPercent(settings?.get(ANIME_WATCHED))?.div(100),
        )
    }
}

/** Whether playback that got this far is watched: past the chosen point, else past 70% as always. */
internal fun countsAsWatched(offsetMs: Long, durationMs: Long, point: Double?): Boolean {
    if (durationMs <= 0) return false
    val ratio = offsetMs.toDouble() / durationMs
    return if (point != null) ratio >= point else ratio > CW_WATCHED_RATIO
}

/** Whether a place left before the point was chosen is already past it. Never without a chosen point. */
internal fun pastPoint(state: LibState?, point: Double?): Boolean =
    point != null && state != null && countsAsWatched(state.timeOffset, state.duration, point)

/**
 * The titles found to be anime under an IMDb or TMDB id, which doesn't say so itself. Learned as
 * their pages open and kept, so a card, a page and the player all ask for the same point.
 */
internal class AnimeTitles(private val prefs: SharedPreferences) {
    private val ids: MutableSet<String> by lazy {
        prefs.getString(KEY, null).orEmpty().split('\n').filterTo(linkedSetOf()) { it.isNotEmpty() }
    }

    @Synchronized operator fun contains(id: String): Boolean = animeId(id) || stem(id) in ids

    /** True when any of them was news. */
    @Synchronized fun learn(titles: List<String>): Boolean {
        val fresh = titles.filterNot(::animeId).map(::stem).filter { it !in ids }
        if (fresh.isEmpty()) return false
        ids += fresh
        while (ids.size > MAX) ids.remove(ids.first())
        prefs.edit().putString(KEY, ids.joinToString("\n")).apply()
        return true
    }

    /** A video id's title: "tt1:2:3" is an episode of "tt1", "tmdb:5:1:1" one of "tmdb:5". */
    private fun stem(id: String) = id.split(':').let { if (it[0] == "tmdb") it.take(2) else it.take(1) }.joinToString(":")

    private companion object {
        const val KEY = "animeTitles"
        const val MAX = 400
    }
}

/** An id only an anime catalog gives (the Mac's test in watched-threshold.ts). */
internal fun animeId(id: String): Boolean = ANIME_ID.containsMatchIn(id)
private val ANIME_ID = Regex("^(?:kitsu|mal|anilist|anidb):")
