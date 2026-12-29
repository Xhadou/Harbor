package app.harbor.core.titles

import app.harbor.tv.Meta
import java.time.LocalDate
import kotlin.math.abs

/** Another entry of an anime's story: a season listed by itself (anime-detail.ts FranchiseEntry). */
data class FranchiseEntry(
    val meta: Meta,
    /** "2019-04-29", or the year alone. */
    val start: String?,
    val format: String? = null,
    val isCurrent: Boolean = false,
    /** How many episodes it has; null while nobody says. */
    val episodes: Int? = null,
    /** Announced, and not out yet. */
    val isUpcoming: Boolean = false,
) {
    companion object {
        private val side = setOf("ova", "ona", "special", "music", "movie")

        /** The seasons still to come, soonest first and those without a date last. */
        fun ahead(all: List<FranchiseEntry>): List<FranchiseEntry> =
            all.filter { it.isUpcoming && !it.isCurrent && it.format.orEmpty().lowercase() !in side }.sortedBy { it.start ?: "9" }

        /** The entry a chosen season is, by when both began (anime-season-art.ts). */
        fun of(start: String?, all: List<FranchiseEntry>, anchor: String): FranchiseEntry? {
            val from = day(start) ?: return null
            if (all.size <= 1) return null
            val best = all.filter { !it.isCurrent && it.format.orEmpty().lowercase() !in side && it.meta.background != null }
                .mapNotNull { e -> day(e.start)?.let { e to abs(it - from) } }
                .minByOrNull { it.second } ?: return null
            return best.first.takeIf { best.second <= 150 && it.meta.id != anchor }
        }

        /** Days since 1970; of a year alone, its middle. */
        private fun day(s: String?): Long? {
            val t = s?.trim() ?: return null
            if (t.length < 4) return null
            return runCatching { LocalDate.parse(if (t.length == 4) "$t-06-30" else t.take(10)).toEpochDay() }.getOrNull()
        }
    }
}
