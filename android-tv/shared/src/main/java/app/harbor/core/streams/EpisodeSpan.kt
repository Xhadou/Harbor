package app.harbor.core.streams

/** A run of episodes of one season that a release name states, as `S01E02E03` or `1x02-03` do. */
data class EpisodeSpan(val season: Int, val episode: Int, val episodeEnd: Int) {
    fun contains(season: Int, episode: Int): Boolean = this.season == season && episode in this.episode..episodeEnd

    /** `S01E02` or `S01E02–E04`. */
    val label: String get() = "S${pad2(season)}E${pad2(episode)}" + if (episodeEnd > episode) "\u2013E${pad2(episodeEnd)}" else ""

    companion object {
        // Only explicit, same-season notation is read. Bare numbers and cross-season ranges are not reliable
        // enough to choose a source by.
        private val rangeOfSeasons = Rx("""(?:^|[^a-z0-9])s\d{1,3}[ ._-]*e\d{1,4}\s*-\s*s\d{1,3}[ ._-]*e\d{1,4}(?!\d)""", "i")
        private val spanPatterns = listOf(
            Rx("""(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})[ ._-]*e(\d{1,4})(?!\d)""", "i"),
            Rx("""(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})\s*-\s*e(\d{1,4})(?!\d)""", "i"),
            Rx("""(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})\s*-\s*(\d{1,4})(?!\d)""", "i"),
            Rx("""(?:^|[^a-z0-9])(\d{1,3})x(\d{1,4})\s*-\s*(\d{1,4})(?!\d)""", "i"),
        )
        private val singlePatterns = listOf(
            Rx("""(?:^|[^a-z0-9])s(\d{1,3})[ ._-]*e(\d{1,4})(?!\d)""", "i"),
            Rx("""(?:^|[^a-z0-9])(\d{1,3})x(\d{1,4})(?!\d)""", "i"),
            Rx("""(?:^|[^a-z0-9])season[ ._-]*(\d{1,3})[ ._-]*(?:episode|ep)[ ._-]*(\d{1,4})(?!\d)""", "i"),
        )

        fun parse(text: String): EpisodeSpan? = parse(Hay(text))

        internal fun parse(h: Hay): EpisodeSpan? {
            if (rangeOfSeasons.test(h)) return null
            for (p in spanPatterns) {
                val m = p.firstMatch(h) ?: continue
                val season = m[1]!!.toInt()
                val episode = m[2]!!.toInt()
                val end = m[3]!!.toInt()
                return if (season > 0 && episode > 0 && end == episode + 1) EpisodeSpan(season, episode, end) else null
            }
            for (p in singlePatterns) {
                val m = p.firstMatch(h) ?: continue
                val season = m[1]!!.toInt()
                val episode = m[2]!!.toInt()
                if (season > 0 && episode > 0) return EpisodeSpan(season, episode, episode)
            }
            return null
        }
    }
}

internal fun pad2(n: Int): String = if (n in 0..9) "0$n" else "$n"
