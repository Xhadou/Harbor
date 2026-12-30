package app.harbor.tv

import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.longOrNull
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

    @Test fun aChapterAsLongAsAThemeGivesTheFilesOwnTimes() {
        val got = mergeSources(
            mapOf(
                SkipSource.ChapterShapes to SourceAnswer(listOf(seg(SkipKind.Intro, 120, 209))),
                SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 118, 205))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Intro, 120, 209)), got)
        // One of any other length is only a guess: a service goes before it.
        val short = SkipSource.ChapterShapes to SourceAnswer(listOf(seg(SkipKind.Intro, 0, 45)))
        assertEquals(listOf(seg(SkipKind.Intro, 118, 205)), mergeSources(mapOf(short, SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 118, 205)))), episode))
        assertEquals(listOf(seg(SkipKind.Intro, 0, 45)), mergeSources(mapOf(short), episode))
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

    @Test fun whatIsNotCheckedWaitsForSkipDb() {
        val answers = mapOf(
            SkipSource.AniSkip to SourceAnswer(listOf(seg(SkipKind.Recap, 0, 40))),
            SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 45, 135))),
        )
        assertEquals(emptyList<SkipSegment>(), mergeSources(answers, episode, pending = setOf(SkipSource.SkipDb)))
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40), seg(SkipKind.Intro, 45, 135)), mergeSources(answers + (SkipSource.SkipDb to SourceAnswer()), episode))
        assertEquals(listOf(seg(SkipKind.Recap, 0, 40)), mergeSources(answers + (SkipSource.SkipDb to SourceAnswer(outOfRange = setOf(SkipKind.Intro))), episode))
    }

    @Test fun onlyWhatCanNoLongerBeBeatenIsTakenEarly() {
        // SkipDB has answered, but the file's own chapters haven't: skipping SkipDB's intro now
        // would skip it again when the chapters came with other times.
        val answers = mapOf(SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 55, 140))))
        assertEquals(emptyList<SkipSegment>(), mergeSources(answers, episode, pending = setOf(SkipSource.Chapters)))
        assertEquals(emptyList<SkipSegment>(), mergeSources(answers, episode, pending = setOf(SkipSource.AniSkip)))
        assertEquals(listOf(seg(SkipKind.Intro, 55, 140)), mergeSources(answers, episode, pending = setOf(SkipSource.TheIntroDb)))
        val chapters = answers + (SkipSource.Chapters to SourceAnswer(listOf(seg(SkipKind.Intro, 60, 150))))
        assertEquals(listOf(seg(SkipKind.Intro, 60, 150)), mergeSources(chapters, episode))
        // Two that agree: the other two together have less. One that disagrees with SkipDB leaves it open.
        val blind = setOf(SkipSource.TheIntroDb, SkipSource.IntroDbApp)
        val both = answers + (SkipSource.AniSkip to SourceAnswer(listOf(seg(SkipKind.Intro, 57, 143))))
        assertEquals(listOf(seg(SkipKind.Intro, 57, 143)), mergeSources(both, episode, blind))
        val apart = answers + (SkipSource.AniSkip to SourceAnswer(listOf(seg(SkipKind.Intro, 200, 290))))
        assertEquals(emptyList<SkipSegment>(), mergeSources(apart, episode, blind))
        // Nothing is weightier than what the file says itself.
        assertEquals(listOf(seg(SkipKind.Intro, 60, 150)), mergeSources(chapters, episode, blind + SkipSource.AniSkip))
    }

    private fun json(text: String) = Parser.parseToJsonElement(text)

    @Test fun introsBeginInTheFirstHalfAndCreditsInTheLastThird() {
        val d = 1_440_000L
        val swapped = listOf(seg(SkipKind.Intro, 1310, 1400), seg(SkipKind.Outro, 76, 166), seg(SkipKind.Recap, 500, 560), seg(SkipKind.Outro, 904, 994))
        assertEquals(emptyList<SkipSegment>(), usableSegments(swapped, d))
        val right = listOf(seg(SkipKind.Intro, 700, 790), seg(SkipKind.Recap, 300, 330), seg(SkipKind.Outro, 1000, 1090))
        assertEquals(right, usableSegments(right, d))
    }

    @Test fun aLoneTimingForAnotherLengthIsNotShown() {
        val d = 1_440_000L
        fun answer(length: Double) = SkipSource.AniSkip to SkipTimes.aniSkipAnswer(json("""{"found":true,"results":[{"interval":{"startTime":60,"endTime":150},"skipType":"op","episodeLength":$length}]}"""), durationMs = d)
        val shown = listOf(seg(SkipKind.Intro, 60, 150))
        assertEquals(shown, mergeSources(mapOf(answer(1441.5)), d))
        assertEquals(shown, mergeSources(mapOf(answer(1446.0)), d))
        assertEquals(emptyList<SkipSegment>(), mergeSources(mapOf(answer(1452.0)), d))
        // The nearer its length, the more it takes to outweigh it.
        val other = SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 90, 180)))
        assertEquals(shown, mergeSources(mapOf(other, answer(1441.5)), d))
        assertEquals(listOf(seg(SkipKind.Intro, 90, 180)), mergeSources(mapOf(other, answer(1452.0)), d))
    }

    @Test fun aRecapThatCrossesIntoTheIntroByAMomentStays() {
        val got = mergeSources(mapOf(SkipSource.SkipDb to SourceAnswer(listOf(SkipSegment(SkipKind.Recap, 0, 60_100), seg(SkipKind.Intro, 60, 152)))), 1_448_000)
        assertEquals(2, got.size)
        assertTrue(got[0].kind == SkipKind.Recap && got[1].endMs == 152_000L && got[0].endMs <= got[1].startMs)
    }

    /** What the services said of real episodes, and where the opening and the ending are. */
    @Test fun realAnswersGiveTheRightTimes() {
        val cases = app.harbor.core.Fixtures.json("skip-answers").jsonArray
        assertTrue(cases.size > 10)
        for (e in cases) {
            val c = e.jsonObject
            val d = c["length"]!!.jsonPrimitive.long
            val got = mergeSources(
                mapOf(
                    SkipSource.AniSkip to SkipTimes.aniSkipAnswer(c["aniSkip"], c["aniSkipAny"], d), SkipSource.SkipDb to SkipTimes.skipDbAnswer(c["skipDb"]),
                    SkipSource.TheIntroDb to SkipTimes.theIntroDbAnswer(c["theIntroDb"], d), SkipSource.IntroDbApp to SkipTimes.introDbAppAnswer(c["introDbApp"]),
                ),
                d,
            )
            for ((field, kind) in listOf("intro" to SkipKind.Intro, "outro" to SkipKind.Outro)) {
                // Not in the file: nobody knows.
                val wanted = c[field] ?: continue
                val start = got.firstOrNull { it.kind == kind && !it.preview }?.startMs
                val at = (wanted as? JsonPrimitive)?.longOrNull
                val right = if (at != null) start != null && kotlin.math.abs(start - at * 1000) <= 5_000 else start == null
                assertTrue("${c["what"]}, ${d / 1000} s, $field: $start", right)
            }
        }
    }

    @Test fun creditsThatNearlyAgreeOutweighOneSevenMinutesEarly() {
        val d = 2_885_000L
        val answers = mapOf(
            SkipSource.SkipDb to SourceAnswer(claims = listOf(SkipClaim(seg(SkipKind.Outro, 2434, 2500), 0.6, checked = false))),
            SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Outro, 2842, 2885))), SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Outro, 2849, 2885))),
        )
        assertEquals(listOf(seg(SkipKind.Outro, 2842, 2885)), mergeSources(answers, d))
        // Openings are told to the second: these two are different ones.
        val openings = mapOf(SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 60, 150))), SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 72, 162))))
        assertEquals(listOf(seg(SkipKind.Intro, 60, 150)), mergeSources(openings, d))
    }

    @Test fun timesOfAnotherReleaseAreLeftOut() {
        val d = 1_452_000L
        val shorter = json("""{"found":true,"results":[{"interval":{"startTime":81,"endTime":171},"skipType":"op","episodeLength":1430}]}""")
        val known = SkipTimes.aniSkipAnswer(null, shorter, d)
        assertEquals(emptyList<SkipSegment>(), known.segments)
        assertEquals(listOf(seg(SkipKind.Intro, 81, 171)), known.elsewhere)
        // TheIntroDB tells that release's opening, so its ending is that one's too; IntroDB.app tells something else.
        val answers = mapOf(
            SkipSource.AniSkip to known,
            SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 80, 170), seg(SkipKind.Outro, 1310, 1400))),
            SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 109, 199))),
        )
        assertEquals(listOf(seg(SkipKind.Intro, 109, 199)), mergeSources(answers, d))
        // SkipDB held its times against the length: with it behind them they are this one's too.
        val backed = answers + (SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 81, 171))))
        assertEquals(listOf(seg(SkipKind.Intro, 81, 171), seg(SkipKind.Outro, 1310, 1400)), mergeSources(backed, d))
        // For a length AniSkip itself takes, they stand.
        assertEquals(emptyList<SkipSegment>(), SkipTimes.aniSkipAnswer(shorter, shorter, 1_440_000).elsewhere)
    }

    @Test fun anOpeningInTheMiddleOfASureRecapIsAnotherReleases() {
        val d = 1_464_000L
        // The longer release has a card of 16 s before all else.
        val recap = SkipTimes.aniSkipAnswer(json("""{"found":true,"results":[{"interval":{"startTime":17,"endTime":66},"skipType":"recap","episodeLength":1463.5}]}"""), durationMs = d)
        val blind = mapOf(SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 49, 141))), SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 49, 141))))
        assertEquals(listOf(seg(SkipKind.Intro, 49, 141)), mergeSources(blind, d))
        assertEquals(listOf(seg(SkipKind.Recap, 17, 66)), mergeSources(blind + (SkipSource.AniSkip to recap), d))
    }

    @Test fun aSkipIsNotOfferedWithOnlyAMomentLeft() {
        val intro = seg(SkipKind.Intro, 60, 150)
        assertTrue(worthSkipping(intro, 60_000, offered = false) && worthSkipping(intro, 145_000, offered = false))
        assertFalse(worthSkipping(intro, 145_100, offered = false))
        // The button that is up stays to the end.
        assertTrue(worthSkipping(intro, 149_000, offered = true))
        // A short card: its first half.
        val card = seg(SkipKind.Intro, 60, 66)
        assertTrue(worthSkipping(card, 62_900, offered = false))
        assertFalse(worthSkipping(card, 63_100, offered = false))
        assertTrue(worthSkipping(seg(SkipKind.Outro, 1300, 1400), 1_399_000, offered = false))
    }

    @Test fun whatTheViewerMetKeepsItsTimes() {
        val met = seg(SkipKind.Intro, 60, 150)
        val recap = seg(SkipKind.Recap, 0, 40)
        val outro = seg(SkipKind.Outro, 1300, 1390)
        assertEquals(listOf(recap, met), keeping(emptyList(), listOf(recap, met)))
        // A late answer moves the opening: not the one that was offered.
        assertEquals(listOf(recap, met, outro), keeping(listOf(met), listOf(recap, seg(SkipKind.Intro, 82, 172), outro)))
        // Nor does it go, or get company it overlaps.
        assertEquals(listOf(met), keeping(listOf(met), listOf(seg(SkipKind.Recap, 0, 70))))
    }

    @Test fun previewsNeverStandInForCredits() {
        val preview = seg(SkipKind.Outro, 2650, 2700).copy(preview = true)
        // TheIntroDB knows only the preview; IntroDB.app's credits before it are still wanted.
        val got = mergeSources(
            mapOf(
                SkipSource.TheIntroDb to SourceAnswer(listOf(preview)),
                SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Outro, 2550, 2640))),
            ),
            episode,
        )
        assertEquals(listOf(seg(SkipKind.Outro, 2550, 2640), preview), got)
        // SkipDB's answer marks its preview, and a preview out of range vetoes no credits.
        val skipDb = SkipTimes.skipDbAnswer(
            Parser.parseToJsonElement(
                """{"segments":{"preview":{"start_ms":2650000,"end_ms":2700000,"match":"out-of-range"},"outro":{"start_ms":2550000,"end_ms":2640000,"confidence":0.9}}}""",
            ),
        )
        assertEquals(emptySet<SkipKind>(), skipDb.outOfRange)
        assertEquals(listOf(SkipSegment(SkipKind.Outro, 2_550_000, 2_640_000)), skipDb.segments)
        val marked = SkipTimes.skipDbAnswer(Parser.parseToJsonElement("""{"segments":{"preview":{"start_ms":2650000,"end_ms":2700000,"confidence":0.9}}}"""))
        assertTrue(marked.segments.single().preview)
    }

    @Test fun longCreditsOnlyFromTheLastQuarter() {
        val film = 6_000_000L
        // An open-ended credits timing from a shorter cut: two thirds in, it would skip a third of the film.
        assertEquals(emptyList<SkipSegment>(), usableSegments(listOf(SkipSegment(SkipKind.Outro, 4_000_000, film)), film))
        assertEquals(listOf(SkipSegment(SkipKind.Outro, 4_600_000, film)), usableSegments(listOf(SkipSegment(SkipKind.Outro, 4_600_000, film)), film))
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

    @Test fun skipDbsOwnShiftIsUndone() {
        // Family Guy S4E27 asked with a 1314 s file: the theme really runs to 31 s.
        val got = SkipTimes.skipDbAnswer(
            Parser.parseToJsonElement("""{"segments":{"intro":{"start_ms":-10300,"end_ms":20700,"adjusted":true,"offset_ms":-10300,"match":"shifted","confidence":0.82}}}"""),
        )
        assertEquals(listOf(SkipSegment(SkipKind.Intro, 0, 31_000)), got.segments)
    }

    @Test fun twoSourcesThatAgreeOutvoteOneAlone() {
        val answers = mapOf(
            SkipSource.SkipDb to SourceAnswer(listOf(seg(SkipKind.Intro, 21, 52))),
            SkipSource.TheIntroDb to SourceAnswer(listOf(seg(SkipKind.Intro, 0, 30))),
            SkipSource.IntroDbApp to SourceAnswer(listOf(seg(SkipKind.Intro, 1, 31))),
        )
        assertEquals(listOf(seg(SkipKind.Intro, 0, 30)), mergeSources(answers, episode))
        val titled = answers + (SkipSource.Chapters to SourceAnswer(listOf(seg(SkipKind.Intro, 60, 150))))
        assertEquals(listOf(seg(SkipKind.Intro, 60, 150)), mergeSources(titled, episode))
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

    @Test fun aSkipIsTakenBackToWhereTheViewerWas() {
        val intro = seg(SkipKind.Intro, 60, 150)
        assertEquals(SkipUndo(listOf(intro), 72_000), undoAfter(intro, 72_000, showing = null))
        // A later skip, elsewhere, is its own.
        val outro = seg(SkipKind.Outro, 1200, 1290)
        assertEquals(SkipUndo(listOf(outro), 1_200_000), undoAfter(outro, 1_200_000, SkipUndo(listOf(intro), 72_000)))
    }

    @Test fun skipsThatRunTogetherAreTakenBackTogether() {
        val recap = seg(SkipKind.Recap, 0, 40)
        val intro = seg(SkipKind.Intro, 40, 130)
        val first = undoAfter(recap, 250, null)
        assertEquals(SkipUndo(listOf(recap, intro), 250), undoAfter(intro, 40_100, first))
    }

    @Test fun anUndoneSegmentIsOfferedNotSkippedAgain() {
        val auto = SkipSettings(autoIntro = true, autoRecap = true)
        val skipped = SkippedSegments()
        val intro = seg(SkipKind.Intro, 60, 150)
        assertTrue(skipped.first(intro))
        skipped.undo(intro)
        assertFalse(skipped.first(intro))
        assertTrue(skipButtonWanted(intro, auto, skipped))
        // A better source moves it a little: still the one the viewer went back to.
        val moved = seg(SkipKind.Intro, 63, 152)
        assertFalse(skipped.first(moved))
        assertTrue(skipButtonWanted(moved, auto, skipped))
        // Anything else is skipped as before.
        assertTrue(skipped.first(seg(SkipKind.Recap, 0, 59)))
        assertTrue(skipped.first(seg(SkipKind.Intro, 600, 690)))
    }

    @Test fun aButtonSkipTakenBackIsNotThenSkippedByItself() {
        val skipped = SkippedSegments()
        val recap = seg(SkipKind.Recap, 0, 40)
        skipped.undo(recap)
        assertFalse(skipped.first(recap))
    }
}
