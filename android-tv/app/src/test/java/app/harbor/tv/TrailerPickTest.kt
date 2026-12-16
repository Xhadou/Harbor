package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TrailerPickTest {
    private data class S(val height: Int, val fps: Int, val avc: Boolean, val vp9: Boolean = false)

    private fun best(max: Int, vararg s: S) = sharpest(s.toList(), max, { it.height }, { it.fps }, { it.avc }, { it.vp9 })

    private fun vp9(height: Int, fps: Int = 24) = S(height, fps, avc = false, vp9 = true)

    @Test fun theTallestH264WithinTheCap() {
        assertEquals(S(1080, 24, true), best(1080, S(720, 24, true), S(1080, 24, true), S(2160, 24, false)))
        assertEquals(S(720, 24, true), best(720, S(720, 24, true), S(1080, 24, true)))
    }

    @Test fun aFasterRateGivesWayAtTheSameHeightAndNeverForASmallerPicture() {
        assertEquals(S(1080, 30, true), best(1080, S(1080, 60, true), S(1080, 30, true)))
        assertEquals(S(1080, 60, true), best(1080, S(720, 30, true), S(1080, 60, true)))
    }

    @Test fun aTallerVp9BeatsH264AndH264WinsAtTheSameHeight() {
        assertEquals(vp9(1440), best(1440, S(1080, 24, true), vp9(1080), vp9(1440)))
        assertEquals(S(1080, 24, true), best(1080, S(1080, 24, true), vp9(1080), vp9(1440)))
    }

    @Test fun aCodecTheTvCannotDecodeOnlyWhereThereIsNothingElse() {
        assertEquals(S(720, 24, true), best(1440, S(720, 24, true), S(1440, 24, false)))
        assertEquals(S(1080, 24, false), best(1080, S(1080, 24, false)))
    }

    @Test fun nothingWithinTheCap() {
        assertNull(best(720, S(1080, 24, true), S(0, 24, true)))
    }
}
