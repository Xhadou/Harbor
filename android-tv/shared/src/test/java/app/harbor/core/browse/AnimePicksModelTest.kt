package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** "Top Picks for You" on the Anime page, from one opening of it to the next. */
@OptIn(ExperimentalCoroutinesApi::class)
class AnimePicksModelTest {
    private var time = 1_798_000_000_000L
    private val asked = ArrayList<String>()
    private var up = true
    private val store = MemoryStore()

    /** Every list has shows of its own, forty of them. */
    private val fetch = Fetch { url, _, _ ->
        asked += url
        if (!up) throw java.io.IOException("offline")
        if ("kitsu.io" in url) return@Fetch Answer(200, """{"data":[{"attributes":{"role":"sequel"},"relationships":{"destination":{"data":{"id":"99"}}}}],
            "included":[{"id":"99","type":"anime","attributes":{"canonicalTitle":"What Follows","posterImage":{"large":"p"},"titles":{"en":"What Follows"}}}]}""")
        if ("jikan" !in url && "tenrai" !in url) return@Fetch Answer(200, """{"data":{}}""")
        val list = url.substringAfter("/anime").replace(Regex("&(limit|sfw)=[a-z0-9]+"), "")
        val at = (list.hashCode() and 0xFFFFF) * 100
        Answer(200, """{"data":[${(1..25).joinToString(",") { """{"mal_id":${at + it},"title":"Show ${word(at + it)}","title_english":"Show ${word(at + it)}","images":{"jpg":{"large_image_url":"https://x.test/$it.jpg"}}}""" }}]}""")
    }

    /** No digits, which would be taken for a season's number. */
    private fun word(n: Int) = n.toString().map { 'a' + (it - '0') }.joinToString("")

    private fun TestScope.model(watched: (Meta) -> Boolean = { false }): AnimePicksModel {
        val clock = BrowseClock(now = { time })
        return AnimePicksModel(AnimePicker(BrowseOptions(), AnimeCatalogs(true, clock = clock, fetch = fetch, sleep = {}), AniListBrowse(clock = clock, fetch = fetch), clock, fetch), store, "p", backgroundScope, { time }, watched)
    }

    private val usual = AnimeTuning()
    private fun TestScope.opens(m: AnimePicksModel, visit: String, tuning: AnimeTuning = usual, finished: List<Meta> = emptyList(), seen: (Meta) -> Boolean = { false }) {
        m.load(tuning, visit, emptyList(), finished, emptyList(), seen)
        runCurrent()
    }

    private val AnimePicksModel.names get() = items.value.map { it.name }

    @Test fun eachVisitHasOthersAndTheyStandAtOnce() = runTest(UnconfinedTestDispatcher()) {
        val m = model()
        opens(m, "a")
        val first = m.names
        assertEquals(24, first.size)
        val asks = asked.size
        // Back on the page from a title: nothing moves and nobody is asked.
        opens(m, "a")
        assertEquals(first, m.names)
        assertEquals(asks, asked.size)
        // The next opening has the set that was made meanwhile, before anything is asked.
        m.load(usual, "b", emptyList(), emptyList(), emptyList()) { false }
        val second = m.names
        assertTrue(second.isNotEmpty() && second.none { it in first })
        runCurrent()
        assertEquals(second, m.names)
    }

    @Test fun whatWasShownIsKnownAfterTheAppWasClosed() = runTest(UnconfinedTestDispatcher()) {
        val before = model()
        opens(before, "a")
        up = false
        val after = model()
        val stood = after.names
        assertTrue("the row is there with no network", stood.isNotEmpty() && stood.none { it in before.names })
        opens(after, "b")
        assertEquals(stood, after.names)
        assertEquals("another profile has its own", 0, AnimePicksModel(AnimePicker(BrowseOptions(), AnimeCatalogs(true, fetch = fetch), AniListBrowse(fetch = fetch)), store, "q", backgroundScope).items.value.size)
    }

    @Test fun aFailedTryIsMadeAgain() = runTest(UnconfinedTestDispatcher()) {
        up = false
        val m = model()
        opens(m, "a")
        assertTrue(m.names.isEmpty())
        up = true
        time += 120_000
        opens(m, "a")
        assertEquals(24, m.names.size)
    }

    @Test fun otherGenresMakeOtherPicks() = runTest(UnconfinedTestDispatcher()) {
        val m = model()
        opens(m, "a")
        val first = m.names
        asked.clear()
        opens(m, "a", usual.copy(genres = listOf(18)))
        assertTrue(asked.any { "genres=18" in it })
        assertTrue(m.names.isNotEmpty() && m.names != first)
    }

    @Test fun whatWasWatchedStaysWhereItIsNotToBeHidden() = runTest(UnconfinedTestDispatcher()) {
        val m = model()
        opens(m, "a", seen = { true })
        assertTrue(m.names.isEmpty())
        opens(m, "a", usual.copy(hideWatched = false), seen = { true })
        assertEquals(24, m.names.size)
    }

    @Test fun whatFollowsAFinishedShowComesFirst() = runTest(UnconfinedTestDispatcher()) {
        val m = model()
        opens(m, "a", finished = listOf(Meta(id = "kitsu:5", type = "series", name = "What Came")))
        assertTrue(asked.any { "kitsu.io/api/edge/anime/5/" in it })
        assertEquals("What Follows", m.names.first())
        assertFalse("What Came" in m.names)
    }
}
