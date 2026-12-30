package app.harbor.core.library

import app.harbor.tv.Meta
import java.time.ZoneId
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class CalendarRulesTest {
    private fun clock(zone: String) = BrowseClock({ 1_766_404_800_000L }, ZoneId.of(zone))

    @Test fun aBareDateIsTheSameEverywhereAndAMomentFallsOnItsDayHere() {
        assertEquals("2026-12-01", clock("Pacific/Kiritimati").release("2026-12-01")?.first)
        assertEquals("2026-12-02", clock("Asia/Tokyo").release("2026-12-01T23:00:00Z")?.first)
    }

    @Test fun sixWeeksFromASundayOrAMonday() {
        val month = ReleaseMonth(2026, 12, emptyList(), clock = clock("UTC"))
        assertEquals(42, month.days.size)
        assertEquals("2026-11-29", month.days.first().date)
        assertEquals("2026-11-30", ReleaseMonth(2026, 12, emptyList(), mondayFirst = true, clock = clock("UTC")).days.first().date)
    }

    @Test fun aSequelPutIntoTheSeasonBeforeItShowsOnce() {
        val show = ReleaseCalendar.Show("Show", null, true, listOf(1 to 14, 2 to 3).map { (s, e) ->
            ReleaseCalendar.Show.Episode(SeasonNumber(s, e), null, "2026-12-05")
        })
        val out = ReleaseCalendar.releases(listOf(ReleaseCalendar.Saved("tt1", false, "Show", 0, false) to show), emptyList(), "2026-12-")
        assertEquals(listOf("S02E03"), out.map { it.number })
    }

    @Test fun theFiltersKeepWhatTheyDontKnow() {
        val choices = CalendarChoices(JsonObject(mapOf("other" to JsonPrimitive(1)))).toggle(CalendarChoices.Kind.anime)
        assertEquals(JsonPrimitive(1), choices.json["other"])
        assertEquals(false, choices.shows(CalendarChoices.Kind.anime))
        assertEquals(true, choices.shows(CalendarChoices.Kind.movie))
    }

    @Test fun labels() {
        val release = Release(Meta(id = "tt1", type = "series", name = "Show"), SeasonNumber(2, 3), "Its name", "2026-12-05")
        assertEquals("Show S02E03: Its name", release.label)
    }
}
