package app.harbor.phone

import app.harbor.core.library.Reminder
import app.harbor.phone.base.NoticeBook
import app.harbor.phone.base.NoticeBox
import app.harbor.phone.base.PlannedNotice
import app.harbor.phone.base.ReminderPlan
import app.harbor.phone.base.ReminderTap
import app.harbor.phone.base.RemindersAhead
import app.harbor.tv.Video
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.coroutines.ExperimentalCoroutinesApi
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
        override fun whose() = book.all.firstOrNull()?.profile
        override fun put(all: List<PlannedNotice>, profile: String, keeping: Set<String>) { book.replace(all, profile, keeping) }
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
        ahead.plan("p", quiet = false, listOf(show)); advanceUntilIdle()
        assertEquals(2, box.book.all.size)
        there = false
        RemindersAhead(this, box) { null }.plan("p", false, listOf(show)); advanceUntilIdle()
        assertEquals(2, box.book.all.size)
    }

    @Test fun nothingIsPlannedForAChildOrALockedProfile() = runTest {
        val box = Box()
        box.book.replace(ReminderPlan.notices(show, weekly(3), now, ZoneOffset.UTC), "p", emptySet())
        RemindersAhead(this, box) { weekly(3) }.plan("p", quiet = true, listOf(show))
        advanceUntilIdle()
        assertEquals(0, box.book.all.size)
    }

    @Test fun aTapAsksForThePinAndNeverOpensWhatIsOverAChildsAge() {
        assertEquals(ReminderTap.open, ReminderTap.of(there = true, locked = false, over = false))
        assertEquals(ReminderTap.askPin, ReminderTap.of(true, locked = true, over = false))
        assertEquals(ReminderTap.nothing, ReminderTap.of(true, locked = false, over = true))
        assertEquals(ReminderTap.nothing, ReminderTap.of(false, false, false))
    }
}
