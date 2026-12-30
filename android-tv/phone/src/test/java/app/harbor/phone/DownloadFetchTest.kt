package app.harbor.phone

import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadHost
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadNet
import app.harbor.core.downloads.DownloadPlace
import app.harbor.core.downloads.DownloadRoom
import app.harbor.core.downloads.FetchRequest
import app.harbor.core.downloads.FetchStep
import app.harbor.core.downloads.FetchTrouble
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.StreamParser
import app.harbor.phone.downloads.OkHttpFetcher
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.atomic.AtomicInteger

class DownloadFetchTest {
    @get:Rule val tmp = TemporaryFolder()
    private val server = MockWebServer()
    private val film = ByteArray(200_000) { (it % 251).toByte() }

    @After fun end() = server.shutdown()

    private fun whole(bytes: ByteArray = film) = MockResponse().setHeader("Content-Type", "video/x-matroska").setHeader("Accept-Ranges", "bytes").setBody(Buffer().write(bytes))

    private fun fetcher(free: Long = 10_000_000_000, way: () -> DownloadNet.Way = { DownloadNet.Way.wifi }) =
        OkHttpFetcher(way, { false }, { free }, rest = { delay(5) })

    private fun request(id: String, path: String = "/f.mkv") = FetchRequest(id, server.url(path).toString(), File(tmp.root, "$id.mkv").path)

    @Test fun goesOnFromWhereItBrokeOff() = runBlocking {
        server.enqueue(whole().setSocketPolicy(SocketPolicy.DISCONNECT_DURING_RESPONSE_BODY))
        server.enqueue(
            MockResponse().setResponseCode(206).setHeader("Content-Range", "bytes 100000-199999/200000").setBody(Buffer().write(film, 100_000, 100_000)),
        )
        // What the first answer left is cut to where the second one starts.
        val steps = mutableListOf<FetchStep>()
        val part = File(tmp.root, "a.mkv.part")
        val fetch = OkHttpFetcher({ DownloadNet.Way.wifi }, { false }, { 10_000_000_000 }, rest = {
            if (part.length() > 0) java.io.RandomAccessFile(part, "rw").use { it.write(film, 0, 100_000); it.setLength(100_000) }
        })
        withTimeout(20_000) { fetch.start(request("a")).toList(steps) }
        assertEquals(FetchStep.Finished(200_000), steps.last())
        assertArrayEquals(film, File(tmp.root, "a.mkv").readBytes())
    }

    @Test fun leavesThePhoneItsRoomAndRefusesPieces() = runBlocking {
        server.enqueue(whole())
        val full = runCatching { fetcher(free = DownloadRoom.RESERVE + 199_999).start(request("a")).toList() }
        assertTrue(full.exceptionOrNull() is FetchTrouble.NoRoom)
        server.enqueue(MockResponse().setHeader("Content-Type", "application/vnd.apple.mpegurl").setBody("#EXTM3U\n"))
        val pieces = runCatching { fetcher().start(request("b")).toList() }
        assertTrue(pieces.exceptionOrNull() is FetchTrouble.Pieces)
    }

    @Test fun waitsForWifiAndTakesThreeFromAServer() = runBlocking {
        val now = AtomicInteger()
        val most = AtomicInteger()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                most.accumulateAndGet(now.incrementAndGet(), ::maxOf)
                Thread.sleep(200)
                now.decrementAndGet()
                return whole()
            }
        }
        var way = DownloadNet.Way.mobile
        val fetch = fetcher(way = { way })
        val all = (1..5).map { async { fetch.start(request("f$it")).toList().last() } }
        delay(100)
        assertEquals(0, server.requestCount)
        way = DownloadNet.Way.wifi
        withTimeout(20_000) { all.awaitAll() }.forEach { assertEquals(FetchStep.Finished(200_000), it) }
        assertEquals(3, most.get())
    }

    @Test fun anExpiredLinkIsAskedForAgain() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(410))
        server.enqueue(whole())
        val scope = CoroutineScope(coroutineContext + SupervisorJob())
        fun stream(path: String) = AddonStream("x", "Addon", url = server.url(path).toString(), behaviorHints = AddonStream.BehaviorHints(filename = "Film.mkv"))
        val fetch = fetcher()
        val host = object : DownloadHost {
            override val owner = "a"
            override val place = DownloadPlace(tmp.newFolder())
            override val fetcher = fetch
            override val way = MutableStateFlow(DownloadNet.Way.wifi)
            override fun free() = 10_000_000_000
            override suspend fun sources(item: DownloadItem) = listOf(stream("/new"))
        }
        val center = DownloadCenter(host, scope)
        center.save(Meta(id = "tt1", type = "movie", name = "Film"), null, "tt1", StreamParser.parse(stream("/old")))
        withTimeout(20_000) { while (center.items().single().status == DownloadItem.Status.downloading) delay(10) }
        assertEquals(DownloadItem.Status.done, center.items().single().status)
        assertEquals(listOf("/old", "/new"), listOf(server.takeRequest().path, server.takeRequest().path))
        scope.cancel()
    }
}
