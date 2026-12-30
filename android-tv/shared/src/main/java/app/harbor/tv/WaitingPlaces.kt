package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString

/** Where somebody stopped, as it goes to Stremio or into the profile's vault, with all that is needed to send it later. */
@Serializable
internal data class WaitingPlace(
    val profile: String,
    /** The profile whose Stremio login it goes to; null: it is the watching profile's own, for its vault. */
    val login: String? = null,
    val id: String,
    val type: String,
    val name: String = "",
    val poster: String? = null,
    val videoId: String,
    val offsetMs: Long,
    val durationMs: Long,
    val t: Long,
    /** From where on it counted as watched for the profile. */
    val point: Double? = null,
    /** The show's list, for Stremio's field of watched episodes: only with one that counts as watched. */
    val episodes: List<Episode>? = null,
) {
    @Serializable
    data class Episode(val id: String, val season: Int, val episode: Int, val released: String? = null)

    val series: Boolean get() = type != "movie"
    val watched: Boolean get() = countsAsWatched(offsetMs, durationMs, point)
    val finished: Boolean get() = positionFinished(offsetMs, durationMs, point)
    val videos: List<Video>? get() = episodes?.map { Video(id = it.id, season = it.season, episode = it.episode, released = it.released) }

    /** videoId is the title's id plus ":season:episode", or ":episode" for anime ids. */
    val numbers: Pair<Int?, Int?>
        get() {
            val rest = videoId.removePrefix(id).removePrefix(":").split(':').mapNotNull { it.toIntOrNull() }
            return when {
                !series -> null to null
                rest.size >= 2 -> rest[rest.size - 2] to rest.last()
                rest.size == 1 -> 1 to rest[0]
                else -> null to null
            }
        }

    val item: LibItem
        get() = LibItem(_id = id, name = name, type = if (series) "series" else "movie", poster = poster, _mtime = isoOf(t),
            state = LibState(timeOffset = offsetMs, duration = durationMs, video_id = videoId))
}

/**
 * Places that haven't reached where they are kept, on this device until they have (WatchingDesk.swift, `StremioWaiting`).
 * Each list is written under the profile it belongs to, so it goes with the profile and no other account sees it.
 */
internal class WaitingPlaces(private val prefs: SharedPreferences) {
    private val read = HashMap<String, Pair<String, List<WaitingPlace>>>()

    @Synchronized private fun list(key: String): List<WaitingPlace> {
        val text = prefs.getString(key, null) ?: return emptyList()
        read[key]?.takeIf { it.first == text }?.let { return it.second }
        return runCatching { Parser.decodeFromString<List<WaitingPlace>>(text) }.getOrDefault(emptyList()).also { read[key] = text to it }
    }

    @Synchronized private fun write(key: String, change: (List<WaitingPlace>) -> List<WaitingPlace>) {
        val old = list(key)
        val new = change(old)
        if (new == old) return
        if (new.isEmpty()) prefs.edit().remove(key).apply() else prefs.edit().putString(key, Parser.encodeToString(new)).apply()
    }

    private fun keyOf(w: WaitingPlace) = w.login?.let { STREMIO + it } ?: (VAULT + w.profile)

    fun ofProfile(id: String): List<WaitingPlace> = list(VAULT + id)
    fun ofLogin(id: String): List<WaitingPlace> = list(STREMIO + id)
    operator fun contains(w: WaitingPlace): Boolean = w in list(keyOf(w))

    /** The older one of the title goes, but not an episode that counted as watched: nothing after it says so again. */
    fun note(w: WaitingPlace) = write(keyOf(w)) { old -> (old.filterNot { it.id == w.id && (it.videoId == w.videoId || !it.watched) } + w).takeLast(MOST) }
    fun settle(w: WaitingPlace) = write(keyOf(w)) { it - w }
    fun drop(profile: String?, login: String?, id: String) {
        if (profile != null) write(VAULT + profile) { l -> l.filterNot { it.id == id } }
        if (login != null) write(STREMIO + login) { l -> l.filterNot { it.id == id } }
    }
    /** Takes out what fits, for something that may fail: then [putBack], where nothing newer came meanwhile. */
    fun take(profile: String, login: String?, which: (WaitingPlace) -> Boolean): List<WaitingPlace> {
        val out = ofProfile(profile).filter(which) + login?.let(::ofLogin).orEmpty().filter(which)
        for ((key, places) in out.groupBy(::keyOf)) write(key) { it - places.toSet() }
        return out
    }
    fun putBack(places: List<WaitingPlace>) {
        for ((key, those) in places.groupBy(::keyOf)) write(key) { now -> those.filter { w -> now.none { it.id == w.id && (it.videoId == w.videoId || !w.watched) } } + now }
    }
    fun forgetLogin(id: String) { for (k in listOf(STREMIO, HELD)) write(k + id) { emptyList() } }

    /** What the login's library said of the titles this device holds itself: a start without a connection knows no more. */
    fun hold(login: String, items: List<LibItem>) = write(HELD + login) {
        items.mapNotNull { i -> i.state?.let { WaitingPlace("", login, i._id, i.type, i.name, i.poster, it.video_id ?: i._id, it.timeOffset, it.duration, i.mtimeMs) } }
    }
    fun held(login: String): List<LibItem> = list(HELD + login).map { it.item.copy(removed = true, temp = true) }

    companion object {
        private const val VAULT = "places."
        private const val STREMIO = "placesStremio."
        private const val HELD = "placesHeld."
        private const val MOST = 500

        /** The last place of each title. */
        fun last(all: List<WaitingPlace>): List<WaitingPlace> = all.sortedByDescending { it.t }.distinctBy { it.id }

        /** Stremio's library with what it hasn't got yet; where another device was there since, its place stands. */
        fun over(library: List<LibItem>, waiting: List<WaitingPlace>): List<LibItem> {
            if (waiting.isEmpty()) return library
            val known = library.associateBy { it._id }
            val newer = last(waiting).filter { w -> (known[w.id]?.mtimeMs ?: 0) < w.t }.map { w ->
                val old = known[w.id] ?: w.item.copy(removed = true, temp = true, state = LibState())
                val s = old.state ?: LibState()
                old.copy(_mtime = isoOf(w.t), state = s.copy(
                    timeOffset = if (w.finished) 0 else w.offsetMs, duration = w.durationMs, video_id = w.videoId, timeWatched = w.offsetMs, lastWatched = isoOf(w.t),
                    flaggedWatched = if (w.watched) 1 else s.flaggedWatched, timesWatched = if (w.watched && s.flaggedWatched == 0) s.timesWatched + 1 else s.timesWatched,
                ))
            }
            if (newer.isEmpty()) return library
            val ids = newer.mapTo(HashSet()) { it._id }
            return newer + library.filter { it._id !in ids }
        }
    }
}
