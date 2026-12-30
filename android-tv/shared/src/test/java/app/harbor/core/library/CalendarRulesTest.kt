package app.harbor.core.library

import app.harbor.core.browse.Answer
import app.harbor.tv.Meta
import app.harbor.tv.TitleService
import java.time.ZoneId
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class CalendarRulesTest {
    private val away = TitleService({ _, _, _ -> Answer(404, "") })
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

    @Test fun anEpisodesDayIsTheSameWestOfGreenwichAsOnItsPage() = runTest {
        val show = """{"meta":{"id":"tt1","type":"series","name":"Show","videos":[
            {"id":"tt1:1:1","season":1,"episode":1,"released":"2025-12-28T00:00:00.000Z"},{"id":"tt1:1:2","season":1,"episode":2,"released":"2025-12-29T02:30:00.000Z"}]}}"""
        val saved = listOf(LibraryEntry(app.harbor.tv.LibItem(_id = "tt1", name = "Show", type = "series"), date = null, point = null))
        for (zone in listOf("America/New_York", "Asia/Tokyo")) {
            val calendar = ReleaseCalendar(
                CalendarOptions(), CustomCalendar(), TrackerCalendar(null, null), clock(zone),
                fetch = { if ("/meta/series/tt1" in it) show else throw java.io.IOException("not here") }, post = { _, _ -> throw java.io.IOException("not here") }, titles = away,
            )
            val days = calendar.month(2025, 12, CalendarSource.library, saved).associate { it.number to it.date }
            assertEquals(zone, "2025-12-28", days["S01E01"])
            // One with its time of day falls on its day here.
            assertEquals(zone, if (zone == "Asia/Tokyo") "2025-12-29" else "2025-12-28", days["S01E02"])
        }
    }

    @Test fun aServicesListWithoutItsSignInAsksForThatAndNotForTheNetwork() = runTest {
        fun calendar() = ReleaseCalendar(
            CalendarOptions(), CustomCalendar(), TrackerCalendar(null, null), clock("UTC"),
            fetch = { throw java.io.IOException("not here") }, post = { _, _ -> throw java.io.IOException("not here") }, titles = away,
        )
        for ((source, asks) in listOf(CalendarSource.trakt to true, CalendarSource.simkl to true, CalendarSource.all to false)) {
            val model = CalendarModel(this, calendar(), { ProfileLibrary() }, source, clock("UTC"))
            model.load()
            testScheduler.advanceUntilIdle()
            assertEquals(source.name, asks, model.state.value.signIn)
        }
    }

    @Test fun aLibraryThatCouldntBeAskedIsNoEmptyMonth() = runTest {
        var on = false
        val calendar = ReleaseCalendar(
            CalendarOptions(), CustomCalendar(), TrackerCalendar(null, null), clock("UTC"),
            fetch = { if (on) """{"meta":{"id":"tt1","type":"series","name":"Show","videos":[]}}""" else throw java.io.IOException("not here") },
            post = { _, _ -> throw java.io.IOException("not here") }, titles = away,
        )
        val saved = listOf(LibraryEntry(app.harbor.tv.LibItem(_id = "tt1", name = "Show", type = "series"), date = null, point = null))
        val model = CalendarModel(this, calendar, { ProfileLibrary(saved = saved) }, CalendarSource.library, clock("UTC"))
        model.load()
        testScheduler.advanceUntilIdle()
        assertEquals(true, model.state.value.failed)
        on = true
        model.load()
        testScheduler.advanceUntilIdle()
        assertEquals(false, model.state.value.failed)

        val unread = CalendarModel(this, calendar, { throw java.io.IOException("not here") }, CalendarSource.library, clock("UTC"))
        unread.load()
        testScheduler.advanceUntilIdle()
        assertEquals(true, unread.state.value.failed)
    }

    @Test fun labels() {
        val release = Release(Meta(id = "tt1", type = "series", name = "Show"), SeasonNumber(2, 3), "Its name", "2026-12-05")
        assertEquals("Show S02E03: Its name", release.label)
    }
}
