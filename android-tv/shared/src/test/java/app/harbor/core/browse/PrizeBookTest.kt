package app.harbor.core.browse

import app.harbor.core.base.OwnThread
import app.harbor.core.data.BundledFiles
import app.harbor.core.data.BundledLists
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.atomic.AtomicInteger

/** What the app's own file of prizes has on a title. */
class PrizeBookTest {
    private val reads = AtomicInteger()
    private val lists = BundledLists(BundledFiles { name ->
        if (name == "awards.json") reads.incrementAndGet()
        listOf("macos/Harbor/Lists", "src/data").map { File("../..", "$it/$name") }.firstOrNull { it.isFile }?.inputStream() ?: throw FileNotFoundException(name)
    })

    /** The rule as it stands in the Mac's Awards: every entry of the file, one by one. */
    private suspend fun slowly(title: String, year: Int?): Map<String, List<TitleAward.Entry>> {
        val want = Awards.plain(title)
        return lists.awardHistory().mapValues { (_, buckets) ->
            buckets.toSortedMap().values.flatMap { b ->
                b.entries.filter { e -> e.title != null && (year == null || Math.abs(e.year - year) <= 1) && Awards.plain(e.title!!) == want }
                    .map { TitleAward.Entry(b.name, it.year, it.won != false, it.recipients.orEmpty()) }
            }
        }.filterValues { it.isNotEmpty() }
    }

    @Test fun aTitleHasThePrizesTheFileGivesIt() = runTest {
        val a = Awards(lists)
        val all = lists.awardHistory().values.flatMap { it.values }.flatMap { it.entries }.mapNotNull { e -> e.title?.let { it to e.year } }
        val some = all.filterIndexed { i, _ -> i % 400 == 0 }.flatMap { (t, y) -> listOf(t to y, t to y + 1, t to y + 2, t to null) }
        assertTrue(some.size > 100)
        for ((t, y) in some + listOf("PARASITE" to 2019, "Amelie" to 2001, "" to null, "日本" to null, "No such title at all" to null)) {
            val want = if (t.isEmpty() || Awards.plain(t).isEmpty()) emptyMap() else slowly(t, y)
            val got = a.bundled(t, y)
            assertEquals("$t $y", want, got)
            assertEquals("$t $y", want.keys.toList(), got.keys.toList())
        }
    }

    @Test fun theFileIsReadOnceForThemAll() = runTest {
        repeat(3) { Awards(lists).bundled("Parasite", 2019) }
        Awards(lists).of("Meryl Streep")
        assertEquals(1, reads.get())
    }

    @Test fun aTitlesPageDoesNotGoThroughTheFile() {
        OwnThread().use { main ->
            val a = Awards(lists)
            main.run { a.bundled("The Godfather", null) }
            val (got, cost) = main.run { a.bundled("The Godfather", null) }
            assertTrue(got.isNotEmpty())
            assertTrue("${cost.bytes / 1024} KB on the thread that draws", cost.bytes < 100_000)
        }
    }
}
