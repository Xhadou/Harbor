package app.harbor.tv

import java.time.LocalDate
import java.time.ZoneId

/** Where a show's page opens: the episode, and whether it is one to carry on with rather than start. */
data class Opening(val episode: Video, val resume: Boolean)

private val justADay = Regex("""\d{4}-\d{2}-\d{2}(T00:00(:00(\.0+)?)?(Z|\+00:00)?)?""")

/** When it came or comes out; 0 where nobody has said. A day alone, which addons tell as midnight UTC, begins at midnight here. */
internal val Video.outAt: Long get() = outAt(ZoneId.systemDefault())

internal fun Video.outAt(zone: ZoneId): Long {
    val r = released ?: return 0L
    val exact = if (justADay.matches(r)) 0L else isoMs(r)
    return exact.takeIf { it > 0 } ?: runCatching { LocalDate.parse(r.take(10)).atStartOfDay(zone).toInstant().toEpochMilli() }.getOrDefault(0L)
}

/** Out by now; an episode without a date counts as out. */
private fun Video.out(now: Long): Boolean = outAt <= now

/**
 * The episode a show's page opens on, of its `episodes` in order: the one `asked` for (a card or a
 * link), then the one left part-way (`place`, the profile's saved place while it is in progress),
 * then the first unwatched one from the one `last` played on, then the first unwatched one there
 * is. Episodes not out yet are passed over; caught up, it stays on the last one played.
 */
fun openingEpisode(
    episodes: List<Video>, watched: Set<String>, asked: String?, place: LibItem?, last: LibItem?, now: Long,
): Opening? {
    if (episodes.isEmpty()) return null
    val partWay = place?.let { episodeOf(it, episodes) }
    val wanted = episodes.firstOrNull { it.id == asked }
    if (wanted != null && (wanted == partWay || wanted.key !in watched)) return Opening(wanted, resume = wanted == partWay)
    if (partWay != null) return Opening(partWay, resume = true)
    val lastOne = last?.let { episodeOf(it, episodes) }
    // An anime id has no ticks in the cloud: its item says only that the last episode was seen.
    val seen = if (lastOne != null && last.state!!.flaggedWatched > 0 && !last._id.startsWith("tt")) watched + lastOne.key else watched
    fun List<Video>.fresh() = firstOrNull { it.key !in seen && it.out(now) }
    val from = lastOne?.let(episodes::indexOf) ?: 0
    val next = episodes.drop(from).fresh() ?: episodes.fresh() ?: lastOne ?: episodes.first()
    return Opening(next, resume = false)
}

/** Where a season's row starts: the episode the page opens on when it is in it, else its first unwatched one. */
fun landingIn(season: List<Video>, start: Video?, watched: Set<String>, now: Long): Int =
    season.indexOfFirst { it.id == start?.id }.takeIf { it >= 0 }
        ?: season.indexOfFirst { it.key !in watched && it.out(now) }.coerceAtLeast(0)
