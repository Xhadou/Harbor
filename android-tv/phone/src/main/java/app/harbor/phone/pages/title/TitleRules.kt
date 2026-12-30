package app.harbor.phone.pages.title

import app.harbor.core.base.tr
import app.harbor.core.titles.EpisodeText
import app.harbor.core.titles.ReleaseDates
import app.harbor.tv.Video

/** The page's main button: what a press of it does, and whether it asks which source first. */
data class MainAct(val words: String, val symbol: String, val asks: Boolean) {
    companion object {
        /** `episode`: the show's that is played next. `soon`: how long until it is out, in words. */
        fun of(film: Boolean, episode: Video?, begun: Boolean, upcoming: Boolean = false, soon: String? = null): MainAct {
            if (upcoming) return MainAct(TitleLine.joined(tr("Upcoming"), soon), "calendar", true)
            val e = episode.takeUnless { film }
            val word = if (begun) tr("Resume") else tr("Play")
            return MainAct(if (e == null) word else "$word ${EpisodeWords.number(e)}", "play.fill", false)
        }
    }
}

object TitleLine {
    fun joined(vararg parts: String?): String = parts.filterNot { it.isNullOrBlank() }.joinToString(" · ")

    /** `year` is the one it began in. */
    fun words(kind: String, genres: List<String>, year: String?, length: String?, rated: String?, seen: String?): String =
        joined(kind, genres.take(2).joinToString(", "), year?.take(4), length, rated, seen)

    private val minutes = Regex("(\\d+) ?min.*")

    /** "148 min" in the app's language; whatever else an addon wrote stays. */
    fun minutes(said: String): String = minutes.matchEntire(said)?.let { tr("{n} min", "n" to it.groupValues[1]) } ?: said
}

object EpisodeWords {
    fun number(v: Video): String = tr("S{s} E{e}", "s" to v.season, "e" to v.episode)

    fun named(v: Video, n: Int = v.episode): String {
        val t = v.title?.takeIf { it.isNotBlank() } ?: v.name?.takeIf { it.isNotBlank() }
        return if (t == null || t == "Episode $n") tr("Episode {n}", "n" to n) else "$n. $t"
    }

    /** What matters most of it now. */
    fun line(seen: Boolean, left: String?, ahead: String?, minutes: String?, date: String?): String =
        if (seen) TitleLine.joined(tr("Watched"), minutes) else left ?: ahead ?: TitleLine.joined(minutes, date)

    /** How far off one is that isn't out. */
    fun ahead(released: String?, today: String): String? {
        val d = ReleaseDates.days(released, today) ?: return null
        return when {
            d <= 0 -> null
            d == 1 -> tr("Tomorrow")
            d < 14 -> tr("In {n} days", "n" to d)
            else -> EpisodeText.date(released)
        }
    }
}

/** What of an episode is kept from someone who hasn't seen it. */
data class Spoiler(val still: Boolean = false, val title: Boolean = false, val words: Boolean = false) {
    companion object {
        fun of(watched: Boolean, next: Boolean, flag: (String) -> Boolean): Spoiler =
            if (!flag("hideSpoilers") || watched || next && flag("spoilerSkipNext")) Spoiler()
            else Spoiler(flag("spoilerHideThumbnails"), flag("spoilerHideTitles"), flag("spoilerHideDescriptions"))
    }
}

/** What may start by itself on a press of Play; null and the list of sources opens. */
fun playsBy(flag: (String) -> Boolean): app.harbor.phone.base.AutoPick? =
    app.harbor.phone.base.AutoPick(last = flag("rememberLastStream"), best = flag("instantPlay")).takeIf { it.last || it.best }
