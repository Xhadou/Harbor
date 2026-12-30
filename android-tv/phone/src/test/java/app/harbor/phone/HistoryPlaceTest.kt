package app.harbor.phone

import app.harbor.core.library.LibraryEntry
import app.harbor.phone.look.Says
import app.harbor.phone.pages.library.HistoryPlace
import app.harbor.phone.pages.library.askToForget
import app.harbor.tv.LibItem
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class HistoryPlaceTest {
    @Before @After fun quiet() = Says.close()

    private fun entry(id: String) = LibraryEntry(LibItem(_id = id, name = "Film", type = "movie"), date = null, point = null)

    @Test fun `a line can go from where it is kept, and nowhere else`() {
        val own = listOf(entry("tt5"), entry("kitsu:7"))
        assertEquals(HistoryPlace.stremio, HistoryPlace.of(entry("tt5"), own, stremio = true))
        assertNull("Stremio has no history of an anime's own number", HistoryPlace.of(entry("kitsu:7"), own, stremio = true))
        assertEquals(HistoryPlace.harbor, HistoryPlace.of(entry("tt5"), own, stremio = false))
        assertEquals(HistoryPlace.harbor, HistoryPlace.of(entry("kitsu:7"), own, stremio = false))
        assertNull("a tracker's", HistoryPlace.of(entry("tt9"), own, stremio = false))
    }

    @Test fun `it is asked first, and said where it didn't happen`() = runBlocking {
        var forgot = 0
        var done = 0
        var here = true
        fun ask(place: HistoryPlace, works: Boolean) = askToForget(entry("tt5"), place, { here }, { forgot++; works }) { done++ }
        ask(HistoryPlace.harbor, true)
        assertEquals("nothing goes before a yes", 0, forgot)
        assertTrue(Says.question!!.danger)
        Says.question!!.go()
        assertEquals(1 to 1, forgot to done)
        assertNull(Says.now)
        val said = HistoryPlace.entries.map { ask(it, false); Says.question!!.go(); Says.now!!.words }
        assertNotEquals(said[0], said[1])
        assertEquals(1, done)
        // Another profile came in while the question stood.
        Says.close(); here = false; ask(HistoryPlace.harbor, true); Says.question!!.go()
        assertEquals(3, forgot)
        assertNull(Says.now)
    }
}
