package app.harbor.phone

import app.harbor.core.usage.Meter
import app.harbor.core.usage.MobileLimit
import app.harbor.core.usage.UsageBook
import app.harbor.phone.usage.UsageDesk
import app.harbor.phone.usage.UsageFile
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class UsageDeskTest {
    @get:Rule val tmp = TemporaryFolder()
    private var now = at("2026-12-30")
    private val meter = Meter { now }.apply { on = true }
    private val notes = MemoryNotes()
    private val file by lazy { File(tmp.root, "usage.json") }
    private var mobile = true
    private val said = mutableListOf<String>()
    private var turns = 0

    private fun at(day: String) = LocalDate.parse(day).atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

    /** As Harbor starts: with what was kept, and somebody looking. */
    private fun desk() = UsageFile(file) { it.run() }.let { f ->
        UsageDesk(f, notes, meter, { mobile }, { "${it / 1_000_000_000} GB" }, { now }).apply { says = { said += it }; turned = { turns++ }; open(f.read()); front = true }
    }

    private val film = Meter.Label(UsageBook.Kind.film, Meter.Use("tt1", "Film", null, "me", "1080p"))
    private fun fetch(gigabytes: Long, over: Boolean = true) = meter.add(film, received = gigabytes * 1_000_000_000, mobile = over)

    @Test fun whatCameIsInTheBookAndStaysOverARestart() {
        val desk = desk()
        fetch(2)
        desk.save()
        assertEquals(2_000_000_000L, desk.month.mobile)
        val again = desk()
        assertEquals(2_000_000_000L, again.book.sum(UsageBook.Period.all, again.today).total)
        assertEquals("Film", again.book.titles(UsageBook.Period.all, again.today, "me").single().name)
        again.reset()
        assertEquals(0L, desk().book.sum(UsageBook.Period.all, again.today).total)
        assertEquals("2026-12-30", desk().book.since)
    }

    @Test fun whatCameBeforeTheBookWasReadIsNotLost() {
        val f = UsageFile(file) { it.run() }
        f.write(UsageBook("2026-01-01", listOf(UsageBook.Line("2026-12-29", UsageBook.Network.wifi, UsageBook.Kind.other, received = 5))))
        val desk = UsageDesk(f, notes, meter, { mobile }, { "" }, { now })
        meter.add(Meter.Label(UsageBook.Kind.other, null), received = 7, mobile = false)
        desk.save()
        assertEquals("nothing is written over the book before it was read", 5L, f.read()!!.sum(UsageBook.Period.all, "2026-12-30").total)
        desk.open(f.read())
        assertEquals(12L, desk.book.sum(UsageBook.Period.all, desk.today).total)
        assertEquals("2026-01-01", desk.book.since)
    }

    @Test fun aDamagedBookBeginsAnew() {
        file.writeText("{\"since\":")
        assertEquals("2026-12-30", desk().book.since)
        assertTrue(file.readText().contains("2026-12-30") || desk().book.lines.isEmpty())
    }

    @Test fun saidOnceWhenNearAndOnceWhenReached() {
        val desk = desk()
        desk.set(10)
        fetch(7); desk.look()
        assertEquals(emptyList<String>(), said)
        fetch(1); desk.look(); desk.look()
        assertEquals(listOf("You have used 8 GB of 10 GB mobile data this month."), said)
        fetch(2); desk.look(); fetch(1); desk.look()
        assertEquals("Your mobile data limit is reached", said.last())
        assertEquals(2, said.size)
        assertTrue(desk.holdsDownloads)
        assertEquals(1, turns)
        // Not again after a restart, but again next month.
        desk.save()
        desk().look()
        assertEquals(2, said.size)
        now = at("2027-01-01")
        val next = desk()
        assertFalse(next.holdsDownloads)
        fetch(12); next.look()
        assertEquals(3, said.size)
    }

    @Test fun itIsSaidOnlyWhereItIsSeen() {
        val desk = desk()
        desk.front = false
        desk.set(1)
        fetch(1); desk.look()
        assertEquals(emptyList<String>(), said)
        desk.front = true
        assertEquals(1, said.size)
    }

    @Test fun atTheLimitItAsksOrPicksSmallerOnTheMobileNetworkOnly() {
        val desk = desk()
        fetch(3); desk.look()
        assertFalse(desk.asks || desk.spares)
        desk.set(2)
        assertTrue(desk.asks)
        assertFalse(desk.spares)
        desk.set(2, MobileLimit.Then.smaller)
        assertTrue(desk.spares)
        assertFalse(desk.asks)
        mobile = false
        assertFalse(desk.spares)
        mobile = true
        assertEquals(MobileLimit(2, MobileLimit.Then.smaller), desk().limit)
        // A higher one is another word, and what waited goes on.
        turns = 0
        desk.set(100)
        assertEquals(MobileLimit.State.fine, desk.state)
        assertFalse(desk.holdsDownloads)
        assertEquals(1, turns)
        desk.set(null)
        assertEquals(MobileLimit.State.off, desk.state)
        assertNull(desk().limit.gigabytes)
    }

    @Test fun aProfileThatIsGoneLeavesItsSumsOnly() {
        val desk = desk()
        fetch(2)
        desk.forget(setOf("me"))
        assertEquals(2_000_000_000L, desk.book.sum(UsageBook.Period.all, desk.today).total)
        assertFalse(file.readText().contains("Film"))
        assertFalse(file.readText().contains("tt1"))
    }
}
