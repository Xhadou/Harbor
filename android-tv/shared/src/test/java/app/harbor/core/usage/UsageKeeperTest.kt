package app.harbor.core.usage

import app.harbor.core.usage.UsageBook.Kind
import app.harbor.core.usage.UsageBook.Period
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The keeper by itself, as the TV has it. */
class UsageKeeperTest {
    @get:Rule val tmp = TemporaryFolder()
    private var now = LocalDate.parse("2026-12-30").atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
    private val meter = Meter { now }.apply { on = true }
    private val at by lazy { File(tmp.root, "usage.json") }
    private val file by lazy { UsageFile(at) { it.run() } }

    private fun keeper() = UsageKeeper(file, meter) { now }.apply { open(file.read()) }
    private fun film(id: String, profile: String) = Meter.Label(Kind.film, Meter.Use(id, "Film $id", null, profile, "1080p"))

    @Test fun leavingTheScreenWritesItDown() {
        val k = keeper()
        k.front = true
        k.save()
        meter.add(film("a", "me"), received = 900, mobile = false)
        val before = at.readText()
        k.front = false
        assertFalse(before.contains("Film a"))
        assertEquals(900L, file.read()!!.sum(Period.all, k.today).total)
        assertFalse("the new file took the old one's place", File(at.path + ".new").exists())
    }

    @Test fun eachProfileSeesItsOwnTitlesAndAllTheSums() {
        val k = keeper()
        meter.add(film("a", "me"), received = 5_000, seconds = 1_800.0, mobile = false)
        meter.add(film("b", "you"), received = 7_000, mobile = false)
        meter.add(Meter.Label(Kind.trailer), received = 300, mobile = false)
        meter.add(Meter.Label(Kind.other), received = 40, mobile = false)
        k.look()
        assertEquals(mapOf(Kind.film to 12_000L, Kind.trailer to 300L, Kind.other to 40L), k.book.sum(Period.today, k.today).kinds)
        val mine = k.book.titles(Period.month, k.today, "me").single()
        assertEquals(listOf("Film a", "1080p", 10_000L), listOf(mine.name, mine.quality, mine.perHour))
        assertEquals(listOf("b"), k.book.titles(Period.month, k.today, "you").map { it.id })
    }

    @Test fun aProfileThatIsGoneLeavesOnlySums() {
        val k = keeper()
        meter.add(film("a", "me"), received = 5_000, mobile = false)
        k.forget(setOf("me"))
        assertFalse(at.readText().contains("Film a"))
        assertEquals(5_000L, file.read()!!.sum(Period.all, k.today).total)
    }

    @Test fun startingAgainFromZeroIsWrittenDownAtOnce() {
        val k = keeper()
        meter.add(film("a", "me"), received = 5_000, mobile = false)
        k.look()
        now += 86_400_000
        k.reset()
        assertTrue(file.read()!!.lines.isEmpty())
        assertEquals("2026-12-31", file.read()!!.since)
    }
}
