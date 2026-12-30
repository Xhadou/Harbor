package app.harbor.phone

import app.harbor.core.library.KidsGate
import app.harbor.core.library.Reminder
import app.harbor.core.library.Viewer
import app.harbor.phone.base.ReminderDoor
import app.harbor.phone.base.episodesFor
import app.harbor.phone.base.NoticeBook
import app.harbor.phone.base.NoticeBox
import app.harbor.phone.base.PlannedNotice
import app.harbor.phone.base.ReminderPlan
import app.harbor.phone.base.ReminderTap
import app.harbor.phone.base.RemindersAhead
import app.harbor.tv.Video
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class RemindersTest {
    private val now = Instant.parse("2027-01-01T00:00:00Z").toEpochMilli()
    private val show = Reminder("tt1", "A show")
    private fun weekly(count: Int) = (1..count).map { Video(season = 1, episode = it, released = Instant.parse("2027-01-02T18:00:00Z").plusSeconds(it * 604_800L).toString()) }

    private class Box(val book: NoticeBook = NoticeBook(Memory())) : NoticeBox {
        override fun whose() = book.all.firstOrNull()?.let { it.profile to it.age }
        override fun put(all: List<PlannedNotice>, profile: String, keeping: Set<String>, age: Int?) { book.replace(all, profile, keeping, age) }
        override fun empty() = book.keep(emptyList())
    }

    @Test fun upTo48ArePlannedAhead() {
        val all = ReminderPlan.notices(show, weekly(60), now, ZoneOffset.UTC)
        assertEquals(60, all.size)
        assertEquals(48, ReminderPlan.nearest(all).size)
        assertEquals(all.first(), ReminderPlan.nearest(all.reversed()).first())
    }

    @Test fun aDayAloneIsToldInTheMorning() {
        val n = ReminderPlan.notices(show, listOf(Video(season = 2, episode = 1, released = "2027-02-01T00:00:00.000Z")), now, ZoneOffset.UTC).single()
        assertEquals(Instant.parse("2027-02-01T09:00:00Z").toEpochMilli(), n.at)
    }

    @Test fun whatIsPlannedIsThereAfterARestart() {
        val store = Memory()
        NoticeBook(store).replace(ReminderPlan.notices(show, weekly(3), now, ZoneOffset.UTC), "p", emptySet())
        val again = NoticeBook(store)
        assertEquals(3, again.all.size)
        assertEquals("p", again.all.first().profile)
        again.take(again.all.first().id)
        assertEquals(2, NoticeBook(store).all.size)
    }

    @Test fun aShowThatCouldNotBeAskedKeepsItsNotices() = runTest {
        val box = Box()
        var there = true
        val videos = weekly(2).map { it.copy(released = "2099-03-0${it.episode}T12:00:00Z") }
        val ahead = RemindersAhead(this, box) { if (there) videos else null }
        ahead.plan("p", null, listOf(show)); advanceUntilIdle()
        assertEquals(2, box.book.all.size)
        there = false
        RemindersAhead(this, box) { null }.plan("p", null, listOf(show)); advanceUntilIdle()
        assertEquals(2, box.book.all.size)
    }

    /** TMDB stood in for: tt1 is rated for all, tt2 for grown-ups. */
    private fun gate(age: Int = 8) = KidsGate("k", Viewer.Kid(age), fetch = { url ->
        when {
            "find/tt1" in url -> """{"tv_results":[{"id":1}]}"""
            "find/tt2" in url -> """{"tv_results":[{"id":2}]}"""
            "find/tt3" in url -> throw java.io.IOException()
            else -> """{"first_air_date":"2020-01-01","genres":[],"content_ratings":{"results":[{"iso_3166_1":"US","rating":"${if ("tv/1?" in url) "TV-G" else "TV-MA"}"}]}}"""
        }
    })

    private val coming = listOf(Video(season = 1, episode = 1, released = "2099-03-01T12:00:00Z"))

    @Test fun aChildIsRemindedOnlyOfWhatItsAgeMaySee() = runTest {
        val box = Box()
        val gate = gate()
        RemindersAhead(this, box) { r -> episodesFor(gate, r.id, r.type) { coming } }.plan("p", 8, listOf(show, Reminder("tt2", "Not for children")))
        advanceUntilIdle()
        assertEquals(listOf("tt1"), box.book.all.map { it.show })
        assertEquals(null, episodesFor(gate, "tt3", "series") { coming })
    }

    @Test fun whatWasPlannedForAGrownUpGoesWhenTheProfileIsAChilds() = runTest {
        val box = Box()
        box.book.replace(ReminderPlan.notices(show, weekly(3), now, ZoneOffset.UTC), "p", emptySet())
        // Nothing can be learned of it just now.
        RemindersAhead(this, box) { null }.plan("p", 8, listOf(show))
        advanceUntilIdle()
        assertEquals(0, box.book.all.size)
    }

    @Test fun nothingIsPlannedOnceAnotherCameInWhileTheShowWasAsked() = runTest {
        val box = Box()
        val answer = CompletableDeferred<Unit>()
        val mine = CoroutineScope(coroutineContext + Job())
        // Swallows the end of its scope, as a careless asking does.
        RemindersAhead(mine, box) { runCatching { answer.await() }; coming }.plan("p", null, listOf(show))
        advanceUntilIdle()
        mine.cancel()
        advanceUntilIdle()
        assertEquals(0, box.book.all.size)
    }

    @Test fun aTapOpensInItsOwnProfileAlone() = runTest {
        val done = ArrayList<String>()
        var pin = false
        var over = false
        val door = ReminderDoor(this, { pin }, { over }, { _, then -> done += "pin"; then() }) { done += it }
        fun went(): List<String> { advanceUntilIdle(); return done.toList().also { done.clear() } }

        // Waits for someone to go in; another finds only Harbor open.
        door.tapped("tt1", "p", null)
        assertEquals(emptyList<String>(), went())
        door.came("q"); door.came("p")
        assertEquals(emptyList<String>(), went())
        // The PIN typed on the way in isn't asked for twice; one already in is asked.
        pin = true
        door.tapped("tt1", "p", null); door.came("p")
        assertEquals(listOf("tt1"), went())
        door.tapped("tt1", "p", "p")
        assertEquals(listOf("pin", "tt1"), went())
        over = true
        door.tapped("tt2", "p", "p")
        assertEquals(emptyList<String>(), went())
    }

    @Test fun aTapAsksForThePinAndNeverOpensWhatIsOverAChildsAge() {
        assertEquals(ReminderTap.open, ReminderTap.of(there = true, locked = false, over = false))
        assertEquals(ReminderTap.askPin, ReminderTap.of(true, locked = true, over = false))
        assertEquals(ReminderTap.nothing, ReminderTap.of(true, locked = false, over = true))
        assertEquals(ReminderTap.nothing, ReminderTap.of(false, false, false))
    }
}
