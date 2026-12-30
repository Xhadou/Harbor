package app.harbor.tv

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.ConcurrentHashMap

/** Asking the trackers beside the row: each profile and each service on its own. */
@OptIn(ExperimentalCoroutinesApi::class)
class PlacesElsewhereTest {
    private val kept = ConcurrentHashMap<Pair<String, String>, List<TrackerPlace>>()
    private val askedAt = ConcurrentHashMap<Pair<String, String>, Long>()
    private val asked = ArrayList<String>()
    private val news = ArrayList<String>()
    private fun place(id: String) = listOf(TrackerPlace(LibItem(id), Tracker.Trakt))

    private fun TestScope.places(answer: suspend (String, String) -> List<TrackerPlace>?) = PlacesElsewhere(
        backgroundScope, kept, askedAt, now = { 1_000_000 + currentTime },
        ask = { p, s -> asked += "$p $s"; answer(p, s) }, news = { news += it },
    )

    @Test fun anotherProfilesTrackersAreAskedWhileTheFirstAnswers() = runTest {
        val slow = CompletableDeferred<List<TrackerPlace>?>()
        val places = places { p, _ -> if (p == "a") slow.await() else place("tt2") }
        places.of("a", listOf("trakt"))
        runCurrent()
        places.of("b", listOf("trakt"))
        runCurrent()
        assertEquals(listOf("b"), news)
        assertEquals(place("tt2"), places.of("b", listOf("trakt")))
        slow.complete(place("tt1"))
        runCurrent()
        assertEquals(listOf("b", "a"), news)
        assertEquals("each asked once", listOf("a trakt", "b trakt"), asked)
    }

    @Test fun aSlowServiceHoldsUpNoOther() = runTest {
        val places = places { _, s -> if (s == "trakt") CompletableDeferred<Nothing>().await() else place("tt2") }
        places.of("a", listOf("trakt", "simkl"))
        runCurrent()
        assertEquals(place("tt2"), places.of("a", listOf("trakt", "simkl")))
    }

    @Test fun aFailedFirstAskIsRepeated() = runTest {
        val places = places { _, _ -> if (asked.size < 3) null else place("tt1") }
        places.of("a", listOf("trakt"))
        advanceTimeBy(PlacesElsewhere.ASK_AGAIN_MS.take(2).sum() + 1)
        assertEquals(3, asked.size)
        assertEquals(listOf("a"), news)
        // From then on it is asked every five minutes at most.
        places.of("a", listOf("trakt"))
        runCurrent()
        assertEquals(3, asked.size)
    }

    @Test fun oneThatNeverAnswersIsAskedAgainWithTheNextRow() = runTest {
        val places = places { _, _ -> null }
        places.of("a", listOf("trakt"))
        advanceTimeBy(PlacesElsewhere.ASK_AGAIN_MS.sum() + 1)
        assertEquals("the first and its repeats", 4, asked.size)
        advanceTimeBy(3_600_000)
        assertEquals("nothing by itself after that", 4, asked.size)
        places.of("a", listOf("trakt"))
        runCurrent()
        assertEquals(5, asked.size)
    }

    @Test fun whatItLastSaidStandsInWhereItCantBeAsked() = runTest {
        val places = places { _, _ -> if (asked.size == 1) place("tt1") else null }
        places.of("a", listOf("trakt"))
        runCurrent()
        advanceTimeBy(PlacesElsewhere.PLACES_LAST_MS)
        assertEquals(place("tt1"), places.of("a", listOf("trakt")))
        advanceTimeBy(PlacesElsewhere.ASK_AGAIN_MS.sum() + 1)
        assertEquals("asked once more, and not again and again", 2, asked.size)
        assertEquals(place("tt1"), kept["a" to "trakt"])
    }

    @Test fun aChangedSettingAsksAnew() = runTest {
        val places = places { _, _ -> place("tt1") }
        places.of("a", listOf("trakt"))
        runCurrent()
        askedAt.clear()
        places.of("a", listOf("trakt"))
        runCurrent()
        assertTrue(asked.size == 2 && news.size == 1)
    }
}
