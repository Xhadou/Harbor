package app.harbor.phone

import app.harbor.core.home.Because
import app.harbor.core.home.ShelfRow
import app.harbor.phone.look.PlayShown
import app.harbor.phone.look.heroHeight
import app.harbor.phone.pages.home.ContinueSplit
import app.harbor.phone.pages.home.HomePart
import app.harbor.phone.pages.home.seeAllAfter
import app.harbor.tv.Meta
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HomeLookTest {
    private fun left(id: String) = PlayShown(Meta(id = id, type = "movie", name = id), "line", null, source = id)
    private fun row(id: String, ranked: Boolean = false) = HomePart.Titles(ShelfRow(id, id, items = listOf(Meta(id = "${id}0", type = "movie", name = id)), ranked = ranked))

    @Test fun continueSplitTakesOneAndTwo() {
        val split = ContinueSplit.of(listOf("a", "b", "c", "d").map(::left))
        assertEquals("a", split.lead?.source)
        assertEquals(listOf("b", "c"), split.tiles.map { it.source })
    }

    @Test fun continueSplitOfOneHasNoTiles() {
        val split = ContinueSplit.of(listOf(left("a")))
        assertEquals("a", split.lead?.source)
        assertEquals(emptyList<PlayShown>(), split.tiles)
    }

    @Test fun seeAllSkipsRankedAndBecauseRows() {
        assertEquals("first", seeAllAfter(listOf(HomePart.Hero, row("top", true), row(Because.KEY), row("first"), row("second"))))
        assertNull(seeAllAfter(listOf(HomePart.Hero, row("top", true))))
    }

    @Test fun heroIsSeventyTwoPercent() {
        assertEquals(629.dp, heroHeight(874.dp))
        assertEquals(500.dp, heroHeight(600.dp))
    }
}
