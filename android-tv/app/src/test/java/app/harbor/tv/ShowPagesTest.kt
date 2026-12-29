package app.harbor.tv

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The shows' pages Home goes by: asked for once, never waited for long, and never lost to a failure. */
@OptIn(ExperimentalCoroutinesApi::class)
class ShowPagesTest {
    private val hour = 3_600_000L
    private fun show(id: String) = LibItem(id, type = "series")
    private fun meta(id: String) = Meta(id, "series", videos = listOf(Video(id = "$id:1:1", season = 1, episode = 1, overview = "A long story")))
    private fun TestScope.pages(ask: suspend (LibItem) -> Meta) = ShowPages(backgroundScope, StandardTestDispatcher(testScheduler), { currentTime + hour }, ask)

    @Test fun aPageIsAskedForOnceInSixHours() = runTest {
        var asked = 0
        val p = pages { asked++; meta(it._id) }
        assertEquals("a:1:1", p.of(listOf(show("a"), show("a")), 1000)["a"]!!.videos.single().id)
        assertNull(p.of(listOf(show("a")), 1000)["a"]!!.videos.single().overview)
        assertEquals(1, asked)
        delay(6 * hour)
        p.of(listOf(show("a")), 1000)
        assertEquals(2, asked)
    }

    @Test fun aSlowShowHoldsNothingUp() = runTest {
        val p = pages { if (it._id == "slow") delay(20_000); meta(it._id) }
        val both = listOf(show("slow"), show("a"))
        assertEquals(setOf("a"), p.of(both, 3000).keys)
        assertEquals(3000, currentTime)
        assertTrue(p.waitsFor(both))
        p.settle(both)
        assertFalse(p.waitsFor(both))
        assertEquals(setOf("slow", "a"), p.of(both, 0).keys)
    }

    @Test fun theLastPageStandsInForOneThatDoesNotAnswer() = runTest {
        var down = false; var asked = 0
        val p = pages { asked++; if (down) error("offline"); meta(it._id) }
        p.of(listOf(show("a")), 1000)
        down = true
        delay(6 * hour)
        assertEquals(setOf("a"), p.of(listOf(show("a")), 1000).keys)
        // Not asked again at every turn.
        p.of(listOf(show("a")), 1000)
        assertEquals(2, asked)
        delay(6 * 60_000)
        down = false
        p.of(listOf(show("a")), 1000)
        assertEquals(3, asked)
    }

    @Test fun aPageWithoutEpisodesIsNoPage() = runTest {
        val p = pages { Meta(it._id, "series") }
        assertTrue(p.of(listOf(show("a")), 1000).isEmpty())
    }
}
