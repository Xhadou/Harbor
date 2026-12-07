package app.harbor.tv

import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SkipTest {
    private fun seg(kind: SkipKind, s: Long, e: Long) = SkipSegment(kind, s * 1000, e * 1000)

    @Test fun earlierSourcesWinOverlaps() {
        val ani = listOf(seg(SkipKind.Intro, 60, 150))
        val other = listOf(seg(SkipKind.Intro, 55, 140), seg(SkipKind.Recap, 0, 40))
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40), seg(SkipKind.Intro, 60, 150)), mergeSegments(listOf(ani, other)))
    }

    @Test fun keepsOnlyUsableSegments() {
        val d = 1_400_000L
        val got = usableSegments(
            listOf(
                seg(SkipKind.Intro, 10, 11), // under 2 s
                seg(SkipKind.Intro, 30, 120),
                seg(SkipKind.Outro, 300, 400), // credits in the first half
                seg(SkipKind.Outro, 1300, 1500), // runs past the end: cut
                seg(SkipKind.Recap, 1500, 1600), // after the end
            ),
            d,
        )
        assertEquals(listOf(seg(SkipKind.Intro, 30, 120), SkipSegment(SkipKind.Outro, 1_300_000, d)), got)
    }

    @Test fun activeEndsJustBeforeTheSegmentDoes() {
        val segs = listOf(seg(SkipKind.Intro, 30, 120))
        assertNull(activeSegment(segs, 29_999))
        assertEquals(segs[0], activeSegment(segs, 30_000))
        assertNull(activeSegment(segs, 119_400))
    }

    @Test fun settingsFromTheMac() {
        val s = SkipSettings.from(Parser.parseToJsonElement("""{"autoSkipIntro":true,"showSkipButton":false,"skipButtonHideSec":8}""").jsonObject)
        assertTrue(s.auto(SkipKind.Intro))
        assertFalse(s.auto(SkipKind.Recap))
        assertFalse(s.showButton)
        assertEquals(8, s.hideAfterSec)
        assertEquals(SkipSettings(), SkipSettings.from(null))
    }
}
