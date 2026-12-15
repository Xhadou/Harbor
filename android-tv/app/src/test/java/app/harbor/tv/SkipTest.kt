package app.harbor.tv

import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SkipTest {
    private fun seg(kind: SkipKind, s: Long, e: Long) = SkipSegment(kind, s * 1000, e * 1000)
    private val episode = 2_700_000L

    @Test fun earlierSourcesWinOverlaps() {
        val got = mergeSources(
            mapOf(
                SkipSource.AniSkip to SourceAnswer(listOf(seg(SkipKind.Intro, 60, 150))),
                SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 55, 140), seg(SkipKind.Recap, 0, 40))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40), seg(SkipKind.Intro, 60, 150)), got)
    }

    @Test fun titledChaptersFirstThenTheServicesInOrder() {
        val got = mergeSources(
            mapOf(
                SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Outro, 2500, 2600))),
                SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Outro, 2550, 2700), seg(SkipKind.Recap, 0, 30))),
                SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 55, 140), seg(SkipKind.Recap, 0, 40))),
                SkipSource.AniSkip to SourceAnswer(listOf(seg(SkipKind.Intro, 60, 150))),
                SkipSource.Chapters to SourceAnswer(listOf(seg(SkipKind.Intro, 100, 190))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40), seg(SkipKind.Intro, 100, 190), seg(SkipKind.Outro, 2550, 2700)), got)
    }

    @Test fun chaptersGuessedByShapeComeLast() {
        val got = mergeSources(
            mapOf(
                SkipSource.ChapterShapes to SourceAnswer(listOf(seg(SkipKind.Intro, 120, 209))),
                SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 118, 205))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Intro, 118, 205)), got)
    }

    @Test fun oneSegmentPerKindNeverUnioned() {
        // SkipDB's intro after a cold open; IntroDB.app's from another release, not overlapping it.
        val got = mergeSources(
            mapOf(
                SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 120, 210))),
                SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 0, 90), seg(SkipKind.Recap, 300, 330))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Intro, 120, 210), seg(SkipKind.Recap, 300, 330)), got)
    }

    @Test fun anUnusableSegmentDoesNotClaimItsKind() {
        val got = mergeSources(
            mapOf(
                SkipSource.Chapters to SourceAnswer(listOf(seg(SkipKind.Intro, 10, 11))),
                SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 30, 120))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Intro, 30, 120)), got)
    }

    @Test fun vetoDropsBlindSources() {
        // SkipDB finds this file's length out of range for its intro: TheIntroDB and IntroDB.app
        // can't tell, so their intros are left out; their credits and the file's own chapters stay.
        val got = mergeSources(
            mapOf(
                SkipSource.SkipDb to SourceAnswer(outOfRange = setOf(SkipKind.Intro)),
                SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 0, 90), seg(SkipKind.Outro, 2550, 2700))),
                SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 10, 100))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Outro, 2550, 2700)), got)

        val withChapters = mergeSources(
            mapOf(
                SkipSource.Chapters to SourceAnswer(listOf(seg(SkipKind.Intro, 75, 165))),
                SkipSource.SkipDb to SourceAnswer(outOfRange = setOf(SkipKind.Intro)),
                SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 0, 90))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Intro, 75, 165)), withChapters)
    }

    @Test fun blindSourcesWaitForSkipDb() {
        val answers = mapOf(
            SkipSource.AniSkip to SourceAnswer(listOf(seg(SkipKind.Recap, 0, 40))),
            SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 45, 135))),
        )
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40)), mergeSources(answers, episode, pending = setOf(SkipSource.SkipDb)))
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40), seg(SkipKind.Intro, 45, 135)), mergeSources(answers + (SkipSource.SkipDb to SourceAnswer()), episode))
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40)), mergeSources(answers + (SkipSource.SkipDb to SourceAnswer(outOfRange = setOf(SkipKind.Intro))), episode))
    }

    @Test fun skipDbOutOfRangeIsSurfacedPerKind() {
        val got = SkipTimes.skipDbAnswer(
            Parser.parseToJsonElement(
                """{"segments":{"intro":{"start_ms":60000,"end_ms":150000,"match":"out-of-range"},"recap":{"start_ms":0,"end_ms":40000,"confidence":0.9,"match":"adjusted"}}}""",
            ),
        )
        assertEquals(setOf(SkipKind.Intro), got.outOfRange)
        assertEquals(listOf(SkipSegment(SkipKind.Recap, 0, 40_000)), got.segments)
        assertFalse(got.failed)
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

    @Test fun filmCreditsToTheEndKeptHoweverLong() {
        val film = 6_000_000L
        // TheIntroDB's credits with no end run to the end of the file: nine minutes.
        val toTheEnd = SkipSegment(SkipKind.Outro, 5_460_000, film)
        val midway = SkipSegment(SkipKind.Outro, 5_000_000, 5_500_000)
        val longIntro = SkipSegment(SkipKind.Intro, 0, 400_000)
        assertEquals(listOf(toTheEnd), usableSegments(listOf(longIntro, midway, toTheEnd), film))
    }

    @Test fun creditsSkipKeepsMidCreditsScene() {
        val d = 2_700_000L
        val early = SkipSegment(SkipKind.Outro, 2_550_000, 2_640_000) // a scene follows
        val toTheEnd = SkipSegment(SkipKind.Outro, 2_550_000, d)
        val nearlyTheEnd = SkipSegment(SkipKind.Outro, 2_550_000, d - 4_000)
        assertFalse(skipsToNext(early, d, hasNext = true))
        assertTrue(skipsToNext(toTheEnd, d, hasNext = true))
        assertTrue(skipsToNext(nearlyTheEnd, d, hasNext = true))
        assertFalse(skipsToNext(toTheEnd, d, hasNext = false))
        assertFalse(skipsToNext(SkipSegment(SkipKind.Intro, 60_000, 150_000), d, hasNext = true))
    }

    @Test fun skippedOncePerPlaybackByKey() {
        val auto = SkipSettings(autoIntro = true)
        val skipped = SkippedSegments()
        val intro = seg(SkipKind.Intro, 60, 150)
        assertEquals("Intro:60000:150000", intro.key)
        assertFalse(skipButtonWanted(intro, auto, skipped))
        assertTrue(skipped.first(intro))
        // The same segment from a later merge is the same skip: not again, the button instead.
        assertFalse(skipped.first(intro.copy()))
        assertTrue(skipButtonWanted(intro.copy(), auto, skipped))
        assertFalse(skipButtonWanted(intro, auto.copy(showButton = false), skipped))
        assertTrue(skipButtonWanted(seg(SkipKind.Recap, 0, 40), auto, skipped))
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
