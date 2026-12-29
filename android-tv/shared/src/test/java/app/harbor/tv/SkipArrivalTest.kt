package app.harbor.tv

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.last
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
class SkipArrivalTest {
    private val episode = 2_700_000L
    private val recap = SkipSegment(SkipKind.Recap, 0, 40_000)
    private val intro = SkipSegment(SkipKind.Intro, 60_000, 150_000)

    @Test fun aFastSourceArrivesBeforeASlowOneAnswers() = runTest {
        val slow = CompletableDeferred<SourceAnswer>()
        val cache = mutableMapOf<String, List<SkipSegment>>()
        val got = lookUp("tt1:1:2|2700", cache, episode) {
            mapOf(
                SkipSource.AniSkip to suspend { SourceAnswer(listOf(recap)) },
                SkipSource.TheIntroDb to suspend { slow.await() },
            )
        }.first { it.isNotEmpty() }
        assertEquals(listOf(recap), got)
        assertFalse(slow.isCompleted)
        assertTrue(cache.isEmpty())
    }

    @Test fun aWeakAnswerWaitsForTheSourceAboveIt() = runTest {
        val chapters = CompletableDeferred<SourceAnswer>()
        val seen = mutableListOf<List<SkipSegment>>()
        val job = launch {
            lookUp("k", mutableMapOf(), episode) {
                mapOf(
                    SkipSource.Chapters to suspend { chapters.await() },
                    SkipSource.SkipDb to suspend { SourceAnswer(listOf(SkipSegment(SkipKind.Intro, 55_000, 140_000))) },
                )
            }.toList(seen)
        }
        runCurrent()
        // SkipDB has answered; nothing is published while the chapters above it are still being read.
        assertTrue(seen.all { it.isEmpty() })
        chapters.complete(SourceAnswer(listOf(intro)))
        job.join()
        assertEquals(listOf(intro), seen.last())
    }

    /** The better one hangs: the weaker one's times wait their while, and no longer. */
    @Test fun aHangingServiceHoldsTheOthersBackForSoLong() = runTest {
        val got = lookUp("k", mutableMapOf(), 1_440_000, patienceMs = 8_000) {
            mapOf(SkipSource.AniSkip to suspend { awaitCancellation() }, SkipSource.IntroDbApp to suspend { SourceAnswer(listOf(intro)) })
        }.first { it.isNotEmpty() }
        assertEquals(listOf(intro), got)
        assertEquals(8_000L, currentTime)
    }

    @Test fun eachArrivalIsPublished() = runTest {
        val second = CompletableDeferred<SourceAnswer>()
        val seen = lookUp("k", mutableMapOf(), episode) {
            mapOf(
                SkipSource.AniSkip to suspend { SourceAnswer(listOf(recap)) },
                SkipSource.SkipDb to suspend { second.await() },
                SkipSource.Chapters to suspend { second.complete(SourceAnswer(listOf(intro))); SourceAnswer() },
            )
        }.toList()
        assertEquals(listOf(recap, intro), seen.last())
        assertTrue(seen.size >= 2)
    }

    @Test fun aFailedSourceIsNotCached() = runTest {
        val cache = mutableMapOf<String, List<SkipSegment>>()
        val got = lookUp("k", cache, episode) {
            mapOf(
                SkipSource.SkipDb to suspend { throw IOException("timeout") },
                SkipSource.AniSkip to suspend { SourceAnswer(listOf(intro)) },
            )
        }.last()
        assertEquals(listOf(intro), got)
        assertFalse("k" in cache)

        val chapters = lookUp("k", cache, episode) {
            mapOf(SkipSource.Chapters to suspend { SourceAnswer.Failed }, SkipSource.AniSkip to suspend { SourceAnswer(listOf(intro)) })
        }.last()
        assertEquals(listOf(intro), chapters)
        assertFalse("k" in cache)
    }

    @Test fun aCleanAnswerIsCachedAndAskedNoMore() = runTest {
        val cache = mutableMapOf<String, List<SkipSegment>>()
        lookUp("k", cache, episode) {
            mapOf(SkipSource.SkipDb to suspend { SourceAnswer() }, SkipSource.AniSkip to suspend { SourceAnswer(listOf(intro)) })
        }.last()
        assertEquals(listOf(intro), cache["k"])
        var asked = false
        val again = lookUp("k", cache, episode) { asked = true; emptyMap() }.toList()
        assertEquals(listOf(listOf(intro)), again)
        assertFalse(asked)
    }

    @Test fun nothingAnywhereIsCachedAsNothing() = runTest {
        val cache = mutableMapOf<String, List<SkipSegment>>()
        lookUp("k", cache, episode) { mapOf(SkipSource.SkipDb to suspend { SourceAnswer() }) }.toList()
        assertEquals(emptyList<SkipSegment>(), cache["k"])
    }

    @Test fun theChapterReadGivesUpAtItsTimeBox() = runTest {
        val got = Chapters.segments("https://example.invalid/film.mkv", episode) { awaitCancellation() }
        assertEquals(4_000L, currentTime)
        assertTrue(got.titled.failed)
        assertTrue(got.shaped.failed)
    }

    @Test fun chaptersSplitIntoTitledAndShaped() = runTest {
        val got = Chapters.segments("https://example.invalid/ep.mkv", 1_435_000) {
            listOf(Chapter(0, "Previously"), Chapter(30_000, "Chapter 2"), Chapter(119_000, "Chapter 3"), Chapter(1_320_000, "Chapter 4"), Chapter(1_410_000, "Chapter 5"))
        }
        assertEquals(listOf(SkipSegment(SkipKind.Recap, 0, 30_000)), got.titled.segments)
        assertEquals(listOf(SkipSegment(SkipKind.Intro, 30_000, 119_000), SkipSegment(SkipKind.Outro, 1_320_000, 1_410_000)), got.shaped.segments)
        assertFalse(got.titled.failed)
    }
}
