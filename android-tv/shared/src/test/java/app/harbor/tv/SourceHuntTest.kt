package app.harbor.tv

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.TimeUnit

/** Sources come addon by addon: when one starts by itself, and what is listed meanwhile. */
@OptIn(ExperimentalCoroutinesApi::class)
class SourceHuntTest {
    private fun stream(url: String?, addon: String, group: String? = null) = Stream("1080p", "file", url, null, addon, group)

    /** Lists as they come, each at its moment (ms). */
    private fun TestScope.coming(vararg steps: Pair<Long, FoundStreams>): Flow<FoundStreams> {
        val found = MutableStateFlow<FoundStreams?>(null)
        launch { for ((at, f) in steps) { delay(at - currentTime); found.value = f } }
        return found.filterNotNull()
    }

    private val best = { l: List<Stream> -> l.firstOrNull { it.playable } }
    private val last = LastSource("tt1", "b2", "B", "g")

    /** What starts, and when. */
    private fun started(from: LastSource?, best: ((List<Stream>) -> Stream?)?, vararg steps: Pair<Long, FoundStreams>): Pair<String?, Long> {
        var out: Pair<String?, Long>? = null
        runTest {
            val pick = async { coming(*steps).firstToStart(from?.addon, { resumePick(it.list, from) }, best).let { it?.url to currentTime } }
            out = pick.await()
        }
        return out!!
    }

    private val a = stream("a1", "A")
    private val b = stream("b2", "B", "g")

    @Test fun `the source of last time starts as its addon answers, whoever is still asked`() {
        assertEquals("b2" to 800L, started(last, null, 300L to FoundStreams(listOf(a), listOf("B", "Dead")), 800L to FoundStreams(listOf(a, b), listOf("Dead")), 25_000L to FoundStreams(listOf(a, b))))
    }

    @Test fun `gone from its addon, the list comes up at once`() {
        assertEquals(null to 800L, started(last, null, 800L to FoundStreams(listOf(a), listOf("Dead")), 25_000L to FoundStreams(listOf(a))))
    }

    @Test fun `its addon is waited for ten seconds past the first source, not for ever`() {
        assertEquals(null to 10_300L, started(last, null, 300L to FoundStreams(listOf(a), listOf("B")), 25_000L to FoundStreams(listOf(a, b))))
    }

    @Test fun `with nothing else to choose from it is waited for`() {
        assertEquals("b2" to 20_000L, started(last, null, 300L to FoundStreams(emptyList(), listOf("B")), 20_000L to FoundStreams(listOf(b))))
    }

    @Test fun `the best one waits a moment for a better`() {
        val better = stream("c", "C")
        assertEquals("c" to 1_800L, started(null, best, 300L to FoundStreams(listOf(a), listOf("C", "Dead")), 900L to FoundStreams(listOf(better, a), listOf("Dead")), 25_000L to FoundStreams(listOf(better, a))))
    }

    @Test fun `once all have answered nothing is waited for`() {
        assertEquals("a1" to 300L, started(null, best, 300L to FoundStreams(listOf(a))))
        assertEquals(null to 300L, started(null, best, 300L to FoundStreams(emptyList())))
    }

    @Test fun `what can't play doesn't start the clock`() {
        val torrent = stream(null, "T")
        assertEquals("a1" to 6_500L, started(null, best, 300L to FoundStreams(listOf(torrent), listOf("A", "Dead")), 5_000L to FoundStreams(listOf(a, torrent), listOf("Dead")), 25_000L to FoundStreams(listOf(a, torrent))))
    }

    @Test fun `the next episode keeps the release, then the addon once it has answered`() {
        val other = stream("b9", "B", "h")
        assertEquals("b2", sameSource(FoundStreams(listOf(a, other, b), listOf("B")), "B", "g")?.url)
        assertNull(sameSource(FoundStreams(listOf(a, other), listOf("B")), "B", "g"))
        assertEquals("b9", sameSource(FoundStreams(listOf(a, other), listOf("Dead")), "B", "g")?.url)
        assertNull(sameSource(FoundStreams(listOf(a), listOf("Dead")), "B", "g"))
    }

    @Test fun `a source keeps its key as others come in, and no two are one`() {
        val before = streamKeys(listOf(a, b))
        val after = streamKeys(listOf(stream("new", "C"), a, b, a))
        assertEquals(before, after.subList(1, 3))
        assertEquals(after.size, after.toSet().size)
    }

    private val tv = DeviceProfile(
        tier = Tier.STANDARD, ramMb = 2048, cores = 4, sdk = 30, glEs = 0x30002, displayHeight = 1080, refreshHz = 60, maxVideoHeight = 1080,
        hevc = true, hevc10 = true, av1 = false, dolbyVision = false, displayHdr10 = false, displayDolbyVision = false,
        passthroughEac3 = false, passthroughAc3 = false, passthroughDts = false, passthroughTrueHd = false,
    )

    @Test fun `the fast addons are listed while a slow one and a broken one are asked`() {
        val server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                fun one(name: String) = MockResponse().setBody("""{"streams":[{"name":"$name 1080p","title":"file","url":"https://x/$name"}]}""")
                val path = request.path.orEmpty()
                return when {
                    "/slow/" in path -> one("slow").setHeadersDelay(1_200, TimeUnit.MILLISECONDS)
                    "/broken/" in path -> MockResponse().setResponseCode(500)
                    else -> one("fast")
                }
            }
        }
        server.start()
        try {
            val addons = listOf("slow", "broken", "fast").map { Addon(server.url("/$it").toString(), it, listOf(Addon.Resource("stream", null, null))) }
            val begun = System.nanoTime()
            val times = mutableListOf<Long>()
            val all = runBlocking {
                Stremio.finding(addons, "movie", "tt1", tv).onEach { times += (System.nanoTime() - begun) / 1_000_000 }.toList()
            }
            val listed = all.indexOfFirst { it.list.isNotEmpty() }
            assertEquals(listOf("https://x/fast"), all[listed].list.map { it.url })
            assertTrue("the fast one after ${times[listed]} ms", times[listed] < 1_000)
            assertTrue("slow" in all[listed].waiting)
            // The end is what one list of all would be: like is kept in the addons' order.
            assertTrue(all.last().done && all.count { it.done } == 1)
            assertEquals(listOf("https://x/slow", "https://x/fast"), all.last().list.map { it.url })
            assertEquals(all.last().list, runBlocking { Stremio.streams(addons, "movie", "tt1", tv) })
        } finally { server.shutdown() }
    }

    @Test fun `with nobody to ask it is done at once`() = runBlocking {
        assertEquals(listOf(true), Stremio.finding(emptyList(), "movie", "tt1", tv).toList().map { it.done })
    }
}
