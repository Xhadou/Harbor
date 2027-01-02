package app.harbor.phone

import app.harbor.core.home.Because
import app.harbor.core.home.HomeArrangement
import app.harbor.core.home.HomeContent
import app.harbor.core.home.LaterHome
import app.harbor.core.home.ShelfRow
import app.harbor.phone.pages.home.historyOf
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BecauseTest {
    private fun film(id: String, type: String = "movie") = Meta(id = id, type = type, name = id)
    private fun row(id: String, ranked: Boolean = false) = ShelfRow(id, id, items = listOf(film("${id}0")), ranked = ranked)
    private val never: (Meta) -> Boolean = { false }

    @Test fun seedsAreTheFirstThreeOncePerTitle() {
        assertEquals(listOf("c", "b", "a"), Because.seeds(listOf("c", "b", "b", "a", "d").map { film(it) }, never).map { it.id })
    }

    @Test fun heldSeedsAreSkipped() {
        assertEquals(listOf("show"), Because.seeds(listOf(film("film"), film("show", "series"))) { it.type == "movie" }.map { it.id })
    }

    @Test fun picksDropTheSeedTheWatchedAndTheHeld() {
        val liked = listOf("seed", "seen", "a", "b", "c", "d", "e").map { film(it) } + film("s", "series")
        val picks = Because.picks(liked, "seed", { it.id == "seen" }, { it.type == "series" })
        assertEquals(listOf("a", "b", "c", "d", "e"), picks.map { it.id })
    }

    @Test fun underFivePicksIsNoRow() {
        assertTrue(Because.picks(listOf("a", "b", "c", "d").map { film(it) }, "x", never, never).isEmpty())
    }

    @Test fun placedAfterTheFirstUnrankedRow() {
        val rows = listOf(row(Because.KEY), row("top", ranked = true), row("first"), row("second"))
        assertEquals(listOf("top", "first", Because.KEY, "second"), Because.place(rows, HomeArrangement()).map { it.id })
    }

    @Test fun theProfilesOrderWins() {
        val rows = listOf(row(Because.KEY), row("a"))
        assertEquals(listOf(Because.KEY, "a"), Because.place(rows, HomeArrangement(order = listOf(Because.KEY, "a"))).map { it.id })
    }

    @Test fun itIsNotStoredForTheNextLaunchNorMadeTheTopTen() {
        val content = HomeContent(rows = listOf(row("a"), row(Because.KEY)))
        assertEquals(listOf("a"), HomeContent.read(content.text())?.rows?.map { it.id })
        assertTrue(LaterHome.isLater(Because.KEY))
    }

    @Test fun historyIsWhatWasWatchedNewestFirst() {
        fun item(id: String, at: String, offset: Long) = LibItem(_id = id, type = "movie", name = id, _mtime = at, state = app.harbor.tv.LibState(timeOffset = offset, duration = 100))
        val places = listOf(item("old", "2026-01-01", 5), item("never", "2026-05-01", 0), item("new", "2026-03-01", 5), item("old", "2025-01-01", 5))
        assertEquals(listOf("new", "old"), historyOf(places).map { it.id })
    }
}
