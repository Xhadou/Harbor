package app.harbor.tv

/** Where a show's page opens: the episode, and whether it is one to carry on with rather than start. */
internal data class Opening(val episode: Video, val resume: Boolean)

/** When it came or comes out, by its time or its day alone; 0 where nobody has said. */
internal val Video.outAt: Long
    get() {
        val r = released ?: return 0L
        return isoMs(r).takeIf { it > 0 }
            ?: runCatching { java.time.LocalDate.parse(r.take(10)).atStartOfDay(java.time.ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrDefault(0L)
    }

/** Out by now; an episode without a date counts as out. */
private fun Video.out(now: Long): Boolean = outAt <= now

/**
 * The episode a show's page opens on, of its `episodes` in order: the one `asked` for (a card or a
 * link), then the one left part-way (`place`, the profile's saved place while it is in progress),
 * then the first unwatched one from the one `last` played on, then the first unwatched one there
 * is. Episodes not out yet are passed over; caught up, it stays on the last one played.
 */
internal fun openingEpisode(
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
internal fun landingIn(season: List<Video>, start: Video?, watched: Set<String>, now: Long): Int =
    season.indexOfFirst { it.id == start?.id }.takeIf { it >= 0 }
        ?: season.indexOfFirst { it.key !in watched && it.out(now) }.coerceAtLeast(0)
