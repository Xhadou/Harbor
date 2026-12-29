package app.harbor.core.titles

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.tv.isoMs
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

object EpisodeText {
    private val locale get() = Locale.forLanguageTag(Words.current.language)

    fun date(s: String?, zone: ZoneId = ZoneId.systemDefault()): String? {
        val ms = s?.let(::isoMs)?.takeIf { it > 0 } ?: return null
        // Midnight in Greenwich stands for a day, which is the same everywhere.
        val at = Instant.ofEpochMilli(ms).atZone(if ("T00:00:00" in s) ZoneOffset.UTC else zone)
        return DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale).format(at)
    }

    /** "Apr 2013 – Sep 2013", or "Oct 2026 – Current" while it runs. */
    fun months(from: String?, to: String?, runs: Boolean = false): String? {
        fun month(s: String?): String? {
            val ms = s?.let { isoMs("${it.take(10)}T00:00:00.000Z") }?.takeIf { it > 0 } ?: return null
            return DateTimeFormatter.ofPattern("MMM yyyy", locale).format(Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC))
        }
        val a = month(from) ?: return null
        if (runs) return "$a – ${tr("Current")}"
        return month(to)?.let { if (it == a) a else "$a – $it" } ?: a
    }

    /** "Watched", "42% watched" */
    fun seen(watched: Boolean, part: Double?): String? = when {
        watched -> tr("Watched")
        part != null && part > 0.01 -> tr("{pct}% watched", "pct" to Math.round(part * 100))
        else -> null
    }

    /** What is left of one that was begun. */
    fun left(runtimeMin: Int?, part: Double?): String? {
        if (part == null || part <= 0.01 || runtimeMin == null) return null
        return tr("{n}m left", "n" to maxOf(1L, Math.round(runtimeMin * (1 - part))))
    }
}
