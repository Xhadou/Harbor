package app.harbor.tv

import app.harbor.core.base.tr
import android.content.SharedPreferences

/*
 * Episodes out since the viewer last watched a show, as the Mac finds them (new-episodes.ts):
 * the shows watched last, episodes released after the show was last played, within 45 days
 * and not in the future, and not already marked watched. Home shows them as a row,
 * and a Continue Watching card counts them.
 */

/** One episode out since the show was last watched. */
@kotlinx.serialization.Serializable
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
    /** The profile's dismissed episodes ("tt…:season:episode"). */
    fun dismissed(owner: String): Set<String> =
        prefs.getString("newEpisodesDismissed.$owner", null)?.split('\n')?.filter { it.isNotEmpty() }?.toSet().orEmpty()

    fun dismiss(owner: String, keys: Collection<String>) {
        val all = (prefs.getString("newEpisodesDismissed.$owner", null)?.split('\n').orEmpty().filter { it.isNotEmpty() } + keys)
            .distinct().takeLast(600)
        prefs.edit().putString("newEpisodesDismissed.$owner", all.joinToString("\n")).apply()
    }

    companion object {
        private const val RECENT_MS = 45 * 24 * 60 * 60 * 1000L
        internal const val MAX_SERIES = 40
        private const val MAX_CARDS = 60
        private const val SOON_MS = 30 * 24 * 60 * 60 * 1000L

        /** The shows new episodes are looked for in: the ones watched last, of all the profile's `places` (its library, or its own record). */
        internal fun followed(places: List<LibItem>): List<LibItem> =
            places.filter { it.type == "series" && it._id.startsWith("tt") && (!it.removed || it.temp) }
                .mapNotNull { i -> lastWatchedMs(i)?.let { i to it } }.sortedByDescending { it.second }
                .map { it.first }.distinctBy { it._id }.take(MAX_SERIES)

        /**
         * The new episodes of `shows`, newest first. `watched` gives a show's watched
         * "season:episode" keys from its episode list.
         */
        internal fun find(shows: List<LibItem>, pages: Map<String, ShowPage>, now: Long, watched: (LibItem, List<Video>) -> Set<String>): List<NewEpisode> =
            shows.flatMap { item ->
                val since = lastWatchedMs(item) ?: return@flatMap emptyList()
                val page = pages[item._id] ?: return@flatMap emptyList()
                val out = page.videos.mapNotNull { v ->
                    val rel = v.outAt.takeIf { it > 0 } ?: return@mapNotNull null
                    if (rel > now || rel <= since || now - rel >= RECENT_MS || (v.season == 0 && v.episode == 0)) null else v to rel
                }
                if (out.isEmpty()) return@flatMap emptyList()
                val seen = watched(item, page.videos)
                out.filter { (v, _) -> v.key !in seen }.map { (v, rel) -> episode(item, page, v, rel) }
            }.distinctBy { it.key }.sortedByDescending { it.released }.take(MAX_CARDS)

        /**
         * Each show's next episode due within [SOON_MS], soonest first: Home's "Coming soon", the
         * TV's form of the Mac's calendar.
         */
        internal fun upcoming(shows: List<LibItem>, pages: Map<String, ShowPage>, now: Long): List<NewEpisode> =
            shows.distinctBy { it._id }.mapNotNull { item ->
                val page = pages[item._id] ?: return@mapNotNull null
                page.videos.filter { it.season > 0 }
                    .mapNotNull { v -> v.outAt.takeIf { it > now && it - now < SOON_MS }?.let { v to it } }
                    .minByOrNull { it.second }?.let { (v, rel) -> episode(item, page, v, rel) }
            }.sortedBy { it.released }

        private fun episode(item: LibItem, page: ShowPage, v: Video, rel: Long) = NewEpisode(
            key = "${item._id}:${v.season}:${v.episode}", seriesId = item._id, seriesName = item.name,
            videoId = v.id, season = v.season, episode = v.episode, title = v.label,
            still = v.thumbnail, poster = page.poster ?: item.poster, released = rel,
        )

        /** When an episode comes, in a TV's few words: "Today", "Tomorrow", "Fri", "26 Dec". */
        fun whenDue(released: Long, now: Long): String {
            val zone = java.util.TimeZone.getDefault()
            fun day(ms: Long) = (ms + zone.getOffset(ms)) / 86_400_000L
            val days = day(released) - day(now)
            val fmt = { p: String -> java.text.SimpleDateFormat(p, java.util.Locale.getDefault()).format(java.util.Date(released)) }
            return when {
                days <= 0 -> tr("Today")
                days == 1L -> tr("Tomorrow")
                days < 7 -> fmt("EEE")
                else -> fmt("d MMM")
            }
        }

        /** When the show was last played: Stremio's lastWatched, else when its item last changed. */
        fun lastWatchedMs(item: LibItem): Long? =
            (item.state?.lastWatched ?: item._mtime.takeIf { it.isNotEmpty() })?.let(::isoMs)?.takeIf { it > 0 }
    }
}
