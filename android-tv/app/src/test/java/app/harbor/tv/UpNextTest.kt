package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UpNextTest {
    private val d = 1_500_000L
    private val lead = 45_000L
    private fun credits(s: Long, e: Long = d / 1000) = SkipSegment(SkipKind.Outro, s * 1000, e * 1000)
    private fun plan(
        segments: List<SkipSegment> = emptyList(), durationMs: Long = d, leadMs: Long = lead,
        hasNext: Boolean = true, autoPlay: Boolean = true, autoSkipOutro: Boolean = false,
    ) = upNextPlan(segments, durationMs, leadMs, hasNext, autoPlay, autoSkipOutro)

    @Test fun leadFromTheSetting() {
        assertEquals(45_000L, nextEpisodeLeadMs(-1, 1_500_000))
        assertEquals(15_000L, nextEpisodeLeadMs(-1, 200_000))
        assertEquals(24_000L, nextEpisodeLeadMs(-1, 600_000))
        assertEquals(0L, nextEpisodeLeadMs(0, 1_500_000))
        assertEquals(90_000L, nextEpisodeLeadMs(90, 1_500_000))
    }

    @Test fun cardComesWithTheCredits() {
        assertEquals(UpNextPlan(1_200_000, 45_000, atCredits = true), plan(listOf(credits(1200))))
    }

    @Test fun creditsInsideTheLeadLeaveTheCardAtTheLead() {
        assertEquals(UpNextPlan(1_455_000, 45_000, atCredits = false), plan(listOf(credits(1470))))
        // 1200 s in a 1230 s file is inside its 45 s lead.
        assertEquals(UpNextPlan(1_185_000, 45_000, atCredits = false), plan(listOf(credits(1200, 1230)), durationMs = 1_230_000))
    }

    @Test fun withoutCreditsTheLastFourPercent() {
        assertEquals(UpNextPlan(1_455_000, 45_000, atCredits = false), plan())
        // An intro is no credits.
        assertEquals(1_455_000L, plan(listOf(SkipSegment(SkipKind.Intro, 60_000, 150_000)))?.showAtMs)
    }

    @Test fun noCard() {
        assertNull(plan(leadMs = 0))
        assertNull(plan(durationMs = 120_000, leadMs = 15_000))
        assertNull(plan(listOf(credits(1200)), hasNext = false))
        assertNull(plan(durationMs = 0))
    }

    @Test fun theCountdown() {
        assertNull(plan(listOf(credits(1200)), autoPlay = false)?.countdownMs)
        assertEquals(5_000L, plan(listOf(credits(1200)), autoSkipOutro = true)?.countdownMs)
        // Auto-skip credits shortens only a card that sits at the credits.
        assertEquals(45_000L, plan(autoSkipOutro = true)?.countdownMs)
        assertEquals(45_000L, plan(listOf(credits(1470)), autoSkipOutro = true)?.countdownMs)
        // A lead longer than the file counts what there is.
        assertEquals(UpNextPlan(0, 160_000, atCredits = false), plan(durationMs = 160_000, leadMs = 200_000))
    }

    @Test fun secondsLeft() {
        val p = plan(listOf(credits(1200)))!!
        assertEquals(45_000L, upNextLeftMs(p, 1_200_000, d))
        assertEquals(35_000L, upNextLeftMs(p, 1_210_000, d))
        assertEquals(0L, upNextLeftMs(p, 1_300_000, d))
        // The file's end comes first: a plan from before the length settled.
        assertEquals(10_000L, upNextLeftMs(p, 1_230_000, 1_240_000))
        assertNull(upNextLeftMs(plan(listOf(credits(1200)), autoPlay = false)!!, 1_210_000, d))
    }

    @Test fun dueFromTheMarkToJustBeforeTheEnd() {
        val p = plan(listOf(credits(1200)))!!
        assertFalse(upNextDue(p, 1_199_999, d))
        assertTrue(upNextDue(p, 1_200_000, d))
        // A seek past the mark leaves it up; back before the mark, it goes until the mark comes again.
        assertTrue(upNextDue(p, 1_480_000, d))
        assertFalse(upNextDue(p, 1_100_000, d))
        assertTrue(upNextDue(p, 1_250_000, d))
        assertFalse(upNextDue(p, d - 500, d))
    }

    @Test fun creditsInTheFirstHalfNeverBringTheCard() {
        // Dropped by the merge, and the plan never takes them either.
        val early = credits(600, 720)
        assertEquals(emptyList<SkipSegment>(), mergeSources(mapOf(SkipSource.SkipDb to SourceAnswer(listOf(early))), d))
        assertEquals(1_455_000L, plan(mergeSources(mapOf(SkipSource.SkipDb to SourceAnswer(listOf(early))), d))?.showAtMs)
        assertEquals(UpNextPlan(1_455_000, 45_000, atCredits = false), plan(listOf(early)))
    }

    @Test fun autoPlayOffWithAutoSkipCreditsOffersTheCardAndNeverSeeks() {
        val c = credits(1200)
        val p = plan(listOf(c), autoPlay = false, autoSkipOutro = true)!!
        assertEquals(1_200_000L, p.showAtMs)
        assertNull(p.countdownMs)
        assertNull(upNextLeftMs(p, 1_250_000, d))
        assertFalse(autoSkips(c, SkipSettings(autoOutro = true), p))
        // Nor does the pill come for the credits the card stands for.
        assertTrue(cardStandsFor(c, p))
    }

    @Test fun autoSkipCreditsWithNoNextEpisodeSeeksAsBefore() {
        val c = credits(1200, 1400)
        val p = plan(listOf(c), hasNext = false, autoSkipOutro = true)
        assertNull(p)
        assertTrue(autoSkips(c, SkipSettings(autoOutro = true), p))
        assertFalse(cardStandsFor(c, p))
        assertFalse(skipsToNext(c, d, hasNext = false))
        // To the end of the file: still a seek, there being nothing to go on to.
        assertFalse(skipsToNext(credits(1200), d, hasNext = false))
    }

    @Test fun otherPartsSkipAsTheyDid() {
        val p = plan(listOf(credits(1200)))
        val intro = SkipSegment(SkipKind.Intro, 60_000, 150_000)
        assertTrue(autoSkips(intro, SkipSettings(autoIntro = true), p))
        assertFalse(autoSkips(intro, SkipSettings(), p))
        assertFalse(cardStandsFor(intro, p))
    }
}
