package app.harbor.phone

import android.content.ContextWrapper
import app.harbor.core.downloads.Brought
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadHost
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadNet
import app.harbor.core.downloads.DownloadPlace
import app.harbor.core.downloads.DownloadRoom
import app.harbor.core.downloads.DownloadSource
import app.harbor.core.downloads.FetchRequest
import app.harbor.core.downloads.FetchStep
import app.harbor.core.downloads.FetchTrouble
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.StreamParser
import app.harbor.phone.downloads.DownloadAccount
import app.harbor.phone.downloads.OkHttpFetcher
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.downloads.Standing
import app.harbor.phone.downloads.untilDone
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.job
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
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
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
            MockResponse().setResponseCode(206).setHeader("Content-Range", "bytes 34464-199999/200000").setBody(Buffer().write(film, 34_464, 165_536)),
        )
        // What the first answer left is cut to where the second one goes on from, less the end it has to agree with.
        val steps = mutableListOf<FetchStep>()
        val part = File(tmp.root, "a.mkv.part")
        val fetch = OkHttpFetcher({ DownloadNet.Way.wifi }, { false }, { 10_000_000_000 }, rest = {
            if (part.length() > 0) java.io.RandomAccessFile(part, "rw").use { it.write(film, 0, 100_000); it.setLength(100_000) }
        })
        withTimeout(20_000) { fetch.start(request("a")).toList(steps) }
        assertEquals(FetchStep.Finished(200_000), steps.last())
        assertArrayEquals(film, File(tmp.root, "a.mkv").readBytes())
        server.takeRequest()
        assertEquals("bytes=34464-", server.takeRequest().getHeader("Range"))
    }

    /** One file at any address, by ranges and tags as a server gives it. */
    private inner class Serves(var bytes: ByteArray, var tag: String? = null, val length: Boolean = true) : Dispatcher() {
        val ranges = CopyOnWriteArrayList<String?>()
        override fun dispatch(request: RecordedRequest): MockResponse {
            val range = request.getHeader("Range"); val asked = request.getHeader("If-Range")
            ranges += range
            val from = range?.takeIf { asked == null || asked == tag }?.substringAfter('=')?.substringBefore('-')?.toInt()
            val r = MockResponse().setHeader("Content-Type", "video/x-matroska").setHeader("Accept-Ranges", "bytes")
            tag?.let { r.setHeader("ETag", it) }
            return when {
                from == null -> if (length) r.setBody(Buffer().write(bytes)) else r.setChunkedBody(Buffer().write(bytes), 20_000)
                from >= bytes.size -> r.setResponseCode(416).setHeader("Content-Range", "bytes */${bytes.size}")
                else -> r.setResponseCode(206).setHeader("Content-Range", "bytes $from-${bytes.size - 1}/${bytes.size}").setBody(Buffer().write(bytes, from, bytes.size - from))
            }
        }
    }

    private suspend fun part(serves: Serves, before: Brought?, have: ByteArray = film.copyOf(120_000)): List<FetchStep> {
        server.dispatcher = serves
        val at = File(tmp.root, "a.mkv").apply { delete() }
        File("$at.part").writeBytes(have)
        val steps = withTimeout(20_000) { fetcher().start(FetchRequest("a", server.url("/f.mkv").toString(), at.path, before = before)).toList() }
        assertArrayEquals(serves.bytes, at.readBytes())
        return steps
    }

    private val here get() = server.url("/f.mkv").toString()

    @Test fun afterARestartItGoesOnFromItsPart() = runBlocking {
        val serves = Serves(film, "\"one\"")
        assertEquals(120_000L, (part(serves, Brought(here, 200_000, "\"one\"")).first() as FetchStep.Started).resumed)
        // A new link to the same file: its tag may be another.
        assertEquals(120_000L, (part(serves, Brought("https://old.example/f.mkv", 200_000, "\"two\"")).first() as FetchStep.Started).resumed)
        // All of it was there already.
        part(serves, Brought(here, 200_000, "\"one\""), film)
        assertEquals(listOf("bytes=54464-", "bytes=54464-", "bytes=134464-"), serves.ranges)
    }

    @Test fun twoFilesAreNeverJoined() = runBlocking {
        val other = ByteArray(200_000) { (it % 241).toByte() }
        val longer = film + ByteArray(50_000)
        fun begins(steps: List<FetchStep>) = assertEquals(0L, (steps.filterIsInstance<FetchStep.Started>().last()).resumed)
        // The server says so by its tag.
        begins(part(Serves(longer, "\"two\""), Brought(here, 200_000, "\"one\"")))
        // It has no tag, but the length is another.
        begins(part(Serves(longer), Brought(here, 200_000)))
        begins(part(Serves(film.copyOf(100_000)), Brought(here, 200_000)))
        // As long as the first, with other bytes.
        begins(part(Serves(other), Brought(here, 200_000)))
        // Nobody knows any more what the part is of.
        begins(part(Serves(film), null))
        begins(part(Serves(film, length = false), Brought(here)))
    }

    private val made = mutableListOf<PhoneDownloads>()

    /** Android ended the process, or the phone was started again, and nobody has opened Harbor since. */
    private fun restarted(link: String?): PhoneDownloads {
        val files = tmp.newFolder()
        val d = DownloadItem(
            id = "a", titleId = "tt1", type = "movie", name = "Film", videoId = "tt1", source = DownloadSource(infoHash = "ab".repeat(20), addon = "Addon"),
            path = "Film.mkv", startedAt = 1, received = 120_000, total = 200_000, owner = "me", brought = link?.let { Brought(it, 200_000) },
        )
        DownloadPlace(File(files, "downloads")).keep(listOf(d))
        File(files, "downloads/Film.mkv.part").writeBytes(film.copyOf(120_000))
        val prefs = MemoryNotes(linkedMapOf("owner" to "me"))
        return PhoneDownloads(object : ContextWrapper(null) {
            override fun getSharedPreferences(name: String?, mode: Int) = prefs
            override fun getFilesDir() = files
        }).apply { way.value = DownloadNet.Way.wifi; made += this }
    }

    @Test fun aServicesDownloadGoesOnByItselfAfterARestart() = main {
        server.dispatcher = Serves(film)
        val downloads = restarted(here)
        assertEquals(Standing.Nothing, withTimeout(20_000) { untilDone(downloads) })
        val d = downloads.center.items().single()
        assertEquals(DownloadItem.Status.done, d.status)
        assertArrayEquals(film, File(d.path).readBytes())
        assertNull("the link isn't kept longer than it is needed", d.brought)
    }

    @Test fun orItWaitsForTheAppWithoutHoldingAnythingAwake() = main {
        server.dispatcher = object : Dispatcher() { override fun dispatch(request: RecordedRequest) = MockResponse().setResponseCode(410) }
        for (link in listOf(null, here)) {
            val downloads = restarted(link)
            assertEquals(Standing.NeedsApp, withTimeout(20_000) { untilDone(downloads) })
            assertEquals("it isn't failed", DownloadItem.Status.downloading, downloads.center.items().single().status)
            // Asked once more by the system it doesn't go round in circles.
            assertEquals(Standing.NeedsApp, withTimeout(20_000) { untilDone(downloads) })
        }
        val downloads = restarted(null)
        untilDone(downloads)
        server.dispatcher = Serves(film)
        val account = object : DownloadAccount {
            override suspend fun link(item: DownloadItem) = here
            override suspend fun forgetLink(item: DownloadItem) {}
            override suspend fun sources(item: DownloadItem) = emptyList<AddonStream>()
        }
        downloads.follow(account, "me", signedIn = true, roster = setOf("me"))
        assertEquals(Standing.Nothing, withTimeout(20_000) { untilDone(downloads) })
        assertEquals(DownloadItem.Status.done, downloads.center.items().single().status)
    }

    @Test fun withoutWifiItIsLetGoAfterAWhile() = main {
        val downloads = restarted(here).apply { way.value = DownloadNet.Way.mobile }
        assertEquals(Standing.NeedsNetwork, withTimeout(20_000) { untilDone(downloads, patience = 1_000) })
        downloads.center.pause("a")
        assertEquals(Standing.Nothing, downloads.standing)
    }

    /** The downloads live on the main thread, which a test hasn't got. */
    private fun main(work: suspend CoroutineScope.() -> Unit) {
        val one = Executors.newSingleThreadExecutor()
        Dispatchers.setMain(one.asCoroutineDispatcher())
        try { runBlocking(Dispatchers.Main, work) } finally {
            runBlocking { withTimeout(10_000) { made.forEach { it.scope.coroutineContext.job.cancelAndJoin() } } }
            Dispatchers.resetMain()
            one.shutdownNow()
        }
    }

    @Test fun aFilmThatCameWholeIsNotFetchedAgain() {
        val place = DownloadPlace(tmp.newFolder())
        val d = DownloadItem("a", "tt1", "movie", "Film", "tt1", DownloadSource(url = here), "Film.mkv", 1, received = 100, total = 200_000, owner = "me")
        place.keep(listOf(d))
        File(place.folder, "Film.mkv").writeBytes(film)
        assertEquals(DownloadItem.Status.done, place.kept().single().status)
        File(place.folder, "Film.mkv").writeBytes(film.copyOf(1_000))
        assertEquals(DownloadItem.Status.downloading, place.kept().single().status)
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

    @Test fun atTheMobileLimitWhatBeganByItselfWaitsForWifi() = runBlocking {
        server.dispatcher = Serves(film)
        var way = DownloadNet.Way.mobile
        val fetch = OkHttpFetcher({ way }, { true }, { 10_000_000_000 }, rest = { delay(5) }, spares = { it.auto && way == DownloadNet.Way.mobile })
        val auto = async { fetch.start(FetchRequest("a", here, File(tmp.root, "a.mkv").path, auto = true)).toList().last() }
        assertEquals(FetchStep.Finished(200_000), withTimeout(20_000) { fetch.start(request("b")).toList().last() })
        delay(100)
        assertEquals(1, server.requestCount)
        way = DownloadNet.Way.wifi
        assertEquals(FetchStep.Finished(200_000), withTimeout(20_000) { auto.await() })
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
