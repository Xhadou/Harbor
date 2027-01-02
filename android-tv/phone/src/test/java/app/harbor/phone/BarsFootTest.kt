package app.harbor.phone

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import app.harbor.phone.pages.player.BarsFoot
import app.harbor.phone.pages.player.Between
import app.harbor.phone.pages.player.Edges
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Where the subtitles stand while the player's controls show; the measures are a phone's of 2340 by 1080. */
class BarsFootTest {
    private val wide = IntSize(2340, 1080)
    private fun foot(name: Float, tools: Rect = Rect(1634f, 737f, 2167f, 870f), skip: Int = 0) =
        BarsFoot().also { it.name = name; it.tools = tools; it.low = 210f; it.skip = skip }

    @Test fun `between the name and the buttons, over the timeline`() =
        assertEquals(Between(735, 746, 210f), foot(695f).between(40f, wide))

    @Test fun `with the skip button in the row they go over it, beside the name`() =
        assertEquals(Between(735, 173, 343f), foot(695f, skip = 480).between(40f, wide))

    @Test fun `no such room beside a very long name, nor on an upright screen`() {
        assertNull(foot(1500f).between(40f, wide))
        assertNull(foot(300f, Rect(500f, 1900f, 1030f, 2030f)).between(40f, IntSize(1080, 2340)))
    }

    /** A tablet, a split screen or a phone set so doesn't lie down for a film: its rows go nearer the sides and clear the camera at the top. */
    @Test fun leftUprightTheControlsStayOnTheScreen() {
        assertEquals(Edges(12.dp, 44.dp, 14.dp, upright = true), Edges.of(upright = true, side = 0.dp, top = 44.dp, low = 0.dp))
        assertEquals(Edges(12.dp, 20.dp, 24.dp, upright = true), Edges.of(upright = true, side = 0.dp, top = 0.dp, low = 24.dp))
    }

    @Test fun lyingDownTheyClearTheCameraAtTheSide() {
        assertEquals(Edges(48.dp), Edges.of(upright = false, side = 0.dp, top = 0.dp, low = 0.dp))
        assertEquals(Edges(58.dp), Edges.of(upright = false, side = 44.dp, top = 0.dp, low = 0.dp))
    }
}
