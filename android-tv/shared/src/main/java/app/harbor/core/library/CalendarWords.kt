package app.harbor.core.library

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.util.Locale

/** Why a month has nothing in it (empty-states.tsx). */
object CalendarWords {
    fun quiet(calendar: CalendarState, nothingSaved: Boolean): Pair<String, String> {
        // There is something, but not for what was picked.
        if (calendar.releases.isNotEmpty()) {
            if (calendar.onlySaved && calendar.source != CalendarSource.library && calendar.count(ReleaseFilter.Kind.all) == 0) {
                return tr("Nothing this month") to tr("Nothing from your library lands this month. Toggle Watchlist off to see all releases.")
            }
            val kind = when (calendar.kind) { ReleaseFilter.Kind.movie -> tr("movies"); ReleaseFilter.Kind.tv -> tr("TV"); else -> tr("anime") }
            return tr("Nothing this month") to tr("No {kind} releases this month. Try a different filter.", "kind" to kind)
        }
        return when (calendar.source) {
            CalendarSource.library -> tr("Nothing from your library this month") to
                if (nothingSaved) tr("Save shows and films to your library and their dates show up here.")
                else tr("Your saved shows have no episodes scheduled for this month. Switch to All upcoming to browse the full release calendar.")
            CalendarSource.trakt -> tr("Nothing on Trakt this month") to tr("Trakt has no upcoming releases for your watchlist this month. Past months and dates more than six months out aren't covered by Trakt's calendar feed.")
            CalendarSource.anticipated -> tr("Nothing anticipated this month") to tr("None of Trakt's most-anticipated upcoming releases land in this month. Try a different month.")
            CalendarSource.simkl -> tr("Nothing on Simkl this month") to tr("Your Simkl plan-to-watch list has no episodes airing this month. Switch to All upcoming to browse everything.")
            CalendarSource.premieres -> tr("No Simkl premieres this month") to tr("Simkl lists no new shows or anime premiering this month. Try a different month.")
            CalendarSource.anime ->
                if (calendar.dubbed) tr("No dubbed episodes this month") to tr("The dub schedule has no episodes releasing this month. Try a different month.")
                else tr("Nothing airing this month") to tr("AniList has no anime episodes scheduled to air this month. Try a different month.")
            CalendarSource.all, CalendarSource.custom -> tr("Nothing this month") to tr("TMDB has no notable releases for this month and region.")
        }
    }
}

/** Dates as the pages write them, in the profile's language. */
object Days {
    private val locale get() = Locale.forLanguageTag(Words.current.language)

    fun date(iso: String): LocalDate? = runCatching { LocalDate.parse(iso.take(10)) }.getOrNull()
    fun long(iso: String): String? = date(iso)?.let { DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(locale).format(it) }
    fun weekday(iso: String): String? = date(iso)?.let { DateTimeFormatter.ofPattern("EEEE d MMMM", locale).format(it) }
    fun month(year: Int, month: Int): String = DateTimeFormatter.ofPattern("LLLL y", locale).format(LocalDate.of(year, month, 1))
    fun weekdays(mondayFirst: Boolean): List<String> {
        val all = java.time.DayOfWeek.entries.map { it.getDisplayName(TextStyle.SHORT_STANDALONE, locale) }
        return if (mondayFirst) all else listOf(all[6]) + all.dropLast(1)
    }
}
