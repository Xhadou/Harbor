package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

/*
 * Episodes out since the viewer last watched a show, as the Mac finds them (new-episodes.ts):
 * the shows in Continue Watching, episodes released after the show was last played, within
 * 45 days and not in the future, and not already marked watched. Home shows them as a row,
 * and a Continue Watching card counts them.
 */

/** One episode out since the show was last watched. */
data class NewEpisode(
    val key: String,
    val seriesId: String,
    val seriesName: String,
    val videoId: String,
    val season: Int,
    val episode: Int,
    val title: String,
    val still: String?,
    val poster: String?,
    val released: Long,
)

class NewEpisodes(private val prefs: SharedPreferences) {
    private class Found(val at: Long, val metaVideos: List<Video>, val poster: String?)
    /** Each show's episode list, kept a while: a show's schedule doesn't change by the minute. */
    private val metas = HashMap<String, Found>()

    /**
     * The new episodes of `items`' shows, newest first. `watched` gives a show's watched
     * "season:episode" keys from its episode list.
     */
    suspend fun find(items: List<LibItem>, now: Long, watched: (LibItem, List<Video>) -> Set<String>): List<NewEpisode> = coroutineScope {
        val shows = items.filter { it.type == "series" && it._id.startsWith("tt") }.take(MAX_SERIES)
        val gate = Semaphore(4)
        shows.map { item ->
            async(Dispatchers.Default) {
                val since = lastWatchedMs(item) ?: return@async emptyList()
                val found = gate.withPermit { videosOf(item, now) } ?: return@async emptyList()
                val seen = watched(item, found.metaVideos)
                found.metaVideos.mapNotNull { v ->
                    val rel = v.released?.let(::isoMs)?.takeIf { it > 0 } ?: return@mapNotNull null
                    if (rel > now || rel <= since || now - rel >= RECENT_MS) return@mapNotNull null
                    if (v.season == 0 && v.episode == 0) return@mapNotNull null
                    if ("${v.season}:${v.episode}" in seen) return@mapNotNull null
                    NewEpisode(
                        key = "${item._id}:${v.season}:${v.episode}", seriesId = item._id, seriesName = item.name,
                        videoId = v.id, season = v.season, episode = v.episode, title = v.label,
                        still = v.thumbnail, poster = found.poster ?: item.poster, released = rel,
                    )
                }
            }
        }.awaitAll().flatten().distinctBy { it.key }.sortedByDescending { it.released }.take(MAX_CARDS)
    }

    /**
     * Each show's next episode due within [SOON_MS], soonest first: Home's "Coming soon", the
     * TV's form of the Mac's calendar. `shows` are LibItems (Continue Watching, the library).
     */
    suspend fun upcoming(shows: List<LibItem>, now: Long): List<NewEpisode> = coroutineScope {
        val gate = Semaphore(4)
        shows.filter { it.type == "series" && it._id.startsWith("tt") }.distinctBy { it._id }.take(MAX_SERIES).map { item ->
            async(Dispatchers.Default) {
                val found = gate.withPermit { videosOf(item, now) } ?: return@async null
                found.metaVideos.asSequence()
                    .filter { it.season > 0 }
                    .mapNotNull { v -> v.released?.let(::isoMs)?.takeIf { it > now && it - now < SOON_MS }?.let { v to it } }
                    .minByOrNull { it.second }
                    ?.let { (v, rel) ->
                        NewEpisode(
                            key = "${item._id}:${v.season}:${v.episode}", seriesId = item._id, seriesName = item.name,
                            videoId = v.id, season = v.season, episode = v.episode, title = v.label,
                            still = v.thumbnail, poster = found.poster ?: item.poster, released = rel,
                        )
                    }
            }
        }.awaitAll().filterNotNull().sortedBy { it.released }
    }

    private suspend fun videosOf(item: LibItem, now: Long): Found? {
        synchronized(metas) { metas[item._id] }?.takeIf { now - it.at < TTL_MS }?.let { return it }
        val meta = runCatching { withContext(Dispatchers.IO) { Stremio.meta(emptyList(), "series", item._id, item.name) } }.getOrNull() ?: return null
        return Found(now, meta.videos, meta.poster).also { synchronized(metas) { metas[item._id] = it } }
    }

    /** The profile's dismissed episodes ("tt…:season:episode"). */
    fun dismissed(owner: String): Set<String> =
        prefs.getString("newEpisodesDismissed.$owner", null)?.split('\n')?.filter { it.isNotEmpty() }?.toSet().orEmpty()

    fun dismiss(owner: String, keys: Collection<String>) {
        val all = (prefs.getString("newEpisodesDismissed.$owner", null)?.split('\n').orEmpty().filter { it.isNotEmpty() } + keys)
            .distinct().takeLast(600)
        prefs.edit().putString("newEpisodesDismissed.$owner", all.joinToString("\n")).apply()
    }

    companion object {
        private const val TTL_MS = 6 * 60 * 60 * 1000L
        private const val RECENT_MS = 45 * 24 * 60 * 60 * 1000L
        private const val MAX_SERIES = 40
        private const val MAX_CARDS = 60
        private const val SOON_MS = 30 * 24 * 60 * 60 * 1000L

        /** When an episode comes, in a TV's few words: "Today", "Tomorrow", "Fri", "26 Dec". */
        fun whenDue(released: Long, now: Long): String {
            val zone = java.util.TimeZone.getDefault()
            fun day(ms: Long) = (ms + zone.getOffset(ms)) / 86_400_000L
            val days = day(released) - day(now)
            val fmt = { p: String -> java.text.SimpleDateFormat(p, java.util.Locale.getDefault()).format(java.util.Date(released)) }
            return when {
                days <= 0 -> "Today"
                days == 1L -> "Tomorrow"
                days < 7 -> fmt("EEE")
                else -> fmt("d MMM")
            }
        }

        /** When the show was last played: Stremio's lastWatched, else when its item last changed. */
        fun lastWatchedMs(item: LibItem): Long? =
            (item.state?.lastWatched ?: item._mtime.takeIf { it.isNotEmpty() })?.let(::isoMs)?.takeIf { it > 0 }
    }
}
