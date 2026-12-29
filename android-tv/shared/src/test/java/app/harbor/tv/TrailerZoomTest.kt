package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TrailerZoomTest {
    /** A 160x90 preview frame with [bar] black rows top and bottom. */
    private fun frame(bar: Int, bottom: Int = bar, lit: Int = 0xFF808080.toInt()) =
        IntArray(160 * 90) { i -> if (i / 160 in bar until 90 - bottom) lit else 0xFF050505.toInt() }

    @Test fun barsAreTheBlackRowsBothEndsShare() {
        assertEquals(11f / 90, frameBar(frame(11), 160, 90)!!, 0.001f)
        assertEquals(0f, frameBar(frame(0), 160, 90)!!, 0.001f)
        // A title over one bar, or a dark top of the shot: only what both ends have is bar.
        assertEquals(5f / 90, frameBar(frame(bar = 30, bottom = 5), 160, 90)!!, 0.001f)
    }

    @Test fun aBlackFrameSaysNothing() {
        assertNull(frameBar(IntArray(160 * 90) { 0xFF000000.toInt() }, 160, 90))
    }

    @Test fun aFullFrameTrailerIsNotZoomed() {
        assertEquals(1f, barZoom(trailerBar(List(91) { 0f }), 16f / 9), 0.001f)
    }

    @Test fun aScopeTrailerWithFullFrameShotsAndDarkOnesStillLosesItsBars() {
        val bars = List(15) { 0f } + List(55) { 11f / 90 } + List(5) { 30f / 90 }
        assertEquals(1.36f, barZoom(trailerBar(bars), 16f / 9), 0.001f)
    }

    @Test fun aTwoToOneTrailerIsZoomedOnlyPastItsOwnBars() {
        val bars = List(11) { 0f } + List(90) { 5f / 90 }
        assertEquals(1.154f, barZoom(trailerBar(bars), 16f / 9), 0.003f)
    }

    @Test fun darkShotsDoNotMakeATwoToOneTrailersBarsLookThicker() {
        // Counted from a real one: in its dark shots only a corner logo is lit, rows above the bar.
        val bars = listOf(4f / 90) + List(40) { 5f / 90 } + List(7) { 6f / 90 } + List(12) { 9f / 90 } + List(5) { 25f / 90 }
        assertEquals(1.154f, barZoom(trailerBar(bars), 16f / 9), 0.003f)
    }

    @Test fun withTooFewFramesItZoomsAsBefore() {
        assertEquals(1.36f, barZoom(trailerBar(listOf(0f, 0f, 0f)), 16f / 9), 0.001f)
        assertEquals(1.36f, barZoom(null, 16f / 9), 0.001f)
    }

    @Test fun aStreamThatIsItselfWideHasNoBarsToCrop() {
        // The preview frames are 16:9, so they pad a 2.39:1 stream with bars it does not have.
        assertEquals(1f, barZoom(11.5f / 90, 2.39f), 0.001f)
    }
}
