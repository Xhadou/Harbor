package app.harbor.core.playback

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Buffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.channels.Channel

class KeyCameraTest {
    @get:Rule val folder = TemporaryFolder()

    /** Its pictures are the data itself; the one of a black scene is known by being asked for third or fourth in the film. */
    internal class Plain(private val dark: Set<Int> = emptySet(), val fails: Boolean = false) : KeyDecoding {
        val closed = AtomicInteger()
        override suspend fun picture(data: ByteArray, first: Boolean): KeyDecoding.Picture {
            if (fails) throw IllegalStateException()
            return KeyDecoding.Picture(data, data.contentHashCode() in dark)
        }
        override fun close() { closed.incrementAndGet() }
    }

    private fun data(name: String, i: Int) = runBlocking { val f = Bytes(Films.bytes(name)); FilmIndex.read(f).picture(i, f, 1 shl 20) }
    private fun camera(file: FilmBytes?, decoder: KeyDecoding = Plain(), limits: KeyCamera.Limits = KeyCamera.Limits(), other: FilmCamera? = null) =
        KeyCamera(limits, reach = { file }, decoder = { decoder }, otherwise = { other })

    @Test(timeout = 30_000) fun aBlackMomentGivesThePictureBesideIt() = runBlocking {
        val dark = setOf(data("film.mkv", 2).contentHashCode(), data("film.mkv", 3).contentHashCode())
        val c = camera(Bytes(Films.bytes("film.mkv")), Plain(dark))
        c.picture(4.1)
        val p = c.taken.first()
        // Under the place that was asked for, with what is to be seen two seconds before.
        assertEquals(4.0, p.seconds, 0.01)
        assertArrayEquals(data("film.mkv", 1), p.jpeg)
        assertEquals(4.0, c.place(4.1), 0.01)
        c.stop()
    }

    private class Other : FilmCamera {
        val done = Channel<FilmPicture>(Channel.UNLIMITED)
        override val taken = done.receiveAsFlow()
        var places = emptyList<Double>(); var known = emptySet<Int>(); var asked: Double? = null; var stopped = false
        override suspend fun open(): Boolean { done.trySend(FilmPicture(3.0, byteArrayOf(9))); return true }
        override suspend fun picture(at: Double) { asked = at }
        override suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int) { this.places = places }
        override fun know(places: Set<Int>) { known = places }
        override fun stop() { stopped = true; done.close() }
    }

    @Test(timeout = 30_000) fun anotherCameraTakesOverWhereThisOneCannot() = runBlocking {
        for ((name, decoder) in listOf("pieces.mp4" to Plain(), "film.mkv" to Plain(fails = true))) {
            val other = Other()
            val c = camera(Bytes(Films.bytes(name)), decoder, other = other)
            c.know(setOf(7))
            c.prefetch(listOf(1.0, 2.0), true, 20.0, 2)
            c.picture(3.0)
            withTimeout(10_000) { c.taken.first { it.jpeg != null } }.let { assertArrayEquals(byteArrayOf(9), it.jpeg) }
            assertEquals(3.3, c.place(3.3), 0.0)
            c.prefetch(listOf(5.0), true, 20.0, 1)
            c.picture(11.0)
            assertEquals(listOf(5.0), other.places); assertEquals(setOf(7), other.known); assertEquals(11.0, other.asked!!, 0.0)
            if (name == "film.mkv") assertEquals("the decoder is given back", 1, decoder.closed.get())
            c.stop()
            assertTrue(other.stopped)
        }
    }

    @Test fun whatIsLookedAtGoesFirstAndNothingTwice() {
        val index = Films.index("film.mkv"); val limits = KeyCamera.Limits(most = 3, apart = 1.0, budget = 1000, together = 2)
        val s = KeyCamera.State(); s.index = index; s.decoder = Plain()
        fun next() = KeyCamera.next(s, limits)
        // Nothing unasked before it is said that there is time for it.
        assertNull(next())
        s.workers = 2; s.near = listOf(2.0, 2.4, 6.0); s.duration = 20.0; s.pointed = true
        s.asked = 18.0; s.going += listOf(100, 101, 102)
        assertEquals(9, next()); assertNull(next())
        s.going.clear()
        for (wanted in listOf(1, 3, 5, 2, 7)) { assertEquals(wanted, next()); s.had += wanted }
        assertNull(next())
        // One there is from an earlier time isn't taken again.
        s.known += 4; s.near = listOf(8.0)
        assertNull(next())
        // Beyond what it may cost only what is near.
        s.laid = null; s.had.clear(); s.known.clear(); s.spent = 1000; s.near = listOf(16.0)
        assertEquals(8, next())
        s.had += 8
        assertNull(next())
        // After a broken line only what somebody waits for.
        s.near = listOf(2.0); s.rests = true
        assertNull(next())
        s.asked = 2.0
        assertEquals(1, next())
    }

    @Test fun itReadsAsMuchAsMostPicturesTake() {
        assertEquals(640 shl 10, KeyCamera.guess(emptyList(), 3840))
        assertEquals(2_500_000, KeyCamera.guess(listOf(100_000, 200_000, 300_000, 400_000, 2_000_000), 3840))
        assertEquals(64 shl 10, KeyCamera.guess(listOf(1, 2, 3), 1920))
    }

    /** The film is short of its buffer: what is on its way ends at once, nothing new begins, and later all of it still comes. */
    @Test(timeout = 30_000) fun theFilmComesFirst() = runBlocking {
        val file = Bytes(Films.bytes("film.mkv")); val gate = CompletableDeferred<Unit>(); val broken = AtomicInteger(); val held = AtomicInteger()
        // The index takes two reads: the film's beginning and the list at its end.
        val slow = FilmBytes { from, count ->
            if (file.times >= 2 && !gate.isCompleted) { held.incrementAndGet(); try { gate.await() } catch (e: Throwable) { broken.incrementAndGet(); throw e } }
            file.read(from, count)
        }
        val c = camera(slow, limits = KeyCamera.Limits(most = 60, apart = 1.0, budget = 1 shl 20, together = 3))
        c.prefetch(listOf(0.0), false, 20.0, 2)
        while (held.get() < 3) delay(5)
        c.prefetch(emptyList(), false, null, 0)
        while (broken.get() < 3) delay(5)
        val before = file.times
        delay(100)
        assertEquals(before, file.times); assertEquals(3, held.get())
        gate.complete(Unit)
        c.prefetch(listOf(0.0), false, 20.0, 2)
        val places = HashSet<Long>()
        c.taken.first { places += Math.round(it.seconds); places.size == 10 }
        c.stop()
    }

    @Test(timeout = 30_000) fun aBrokenLineIsLeftAloneForAWhile() = runBlocking {
        val file = Bytes(Films.bytes("film.mkv")); val tries = AtomicInteger()
        val c = camera(FilmBytes { from, count -> if (file.times >= 2) { tries.incrementAndGet(); throw IOException() }; file.read(from, count) })
        repeat(20) { c.prefetch(listOf(0.0), false, 20.0, 2); delay(50) }
        assertTrue("${tries.get()}", tries.get() in 1..3)
        c.stop()
    }

    /** What it has cost counts every byte, also for pictures that came to nothing. */
    @Test(timeout = 30_000) fun theBudgetHolds() = runBlocking {
        val file = Bytes(Films.bytes("film.mkv"))
        val c = camera(file, limits = KeyCamera.Limits(most = 60, apart = 1.0, budget = 1, together = 1))
        c.prefetch(listOf(500.0), false, 20.0, 0)
        val all = c.taken.take(2).toList()
        delay(100)
        // The first along the film, then only the one that is near.
        assertEquals(listOf(10L, 18L), all.map { Math.round(it.seconds) })
        c.stop()
    }

    // ---- Over the network

    /** Answers parts of a file after a moment. `/there` leads to `/film`. */
    private class Host(val bytes: ByteArray, val parts: Boolean = true, val elsewhere: String? = null) : Dispatcher() {
        val led = AtomicInteger(); val asked = AtomicInteger(); val opened = AtomicInteger(); @Volatile var furthest = 0L
        val told = java.util.Collections.synchronizedList(ArrayList<RecordedRequest>())
        val server = MockWebServer().also { it.dispatcher = this; it.start() }
        override fun dispatch(request: RecordedRequest): MockResponse {
            asked.incrementAndGet(); told += request
            if (request.sequenceNumber == 0) opened.incrementAndGet()
            if (request.path == "/there") { led.incrementAndGet(); return MockResponse().setResponseCode(302).setHeader("Location", elsewhere ?: "/film") }
            if (request.path == "/gone") return MockResponse().setResponseCode(404)
            val m = Regex("bytes=(\\d+)-(\\d+)").find(request.getHeader("Range").orEmpty())
            val r = MockResponse().setHeadersDelay(30, TimeUnit.MILLISECONDS)
            if (!parts || m == null) return r.setBody(Buffer().write(bytes))
            val a = m.groupValues[1].toLong(); val z = m.groupValues[2].toLong()
            if (a >= bytes.size) return MockResponse().setResponseCode(416)
            furthest = maxOf(furthest, z)
            val part = bytes.copyOfRange(a.toInt(), minOf(z + 1, bytes.size.toLong()).toInt())
            return r.setResponseCode(206).setHeader("Content-Range", "bytes $a-${a + part.size - 1}/${bytes.size}").setBody(Buffer().write(part))
        }
        fun reach(path: String, headers: Map<String, String> = emptyMap(), connections: Int = 5) = FilmReach.of(server.url(path).toString(), headers, "Harbor test", connections)!!
    }

    @Test(timeout = 30_000) fun theWholeFilmIsTakenOverAFewConnections() = runBlocking {
        val host = Host(Films.bytes("film.mkv"))
        val c = camera(host.reach("/there"), limits = KeyCamera.Limits(most = 60, apart = 1.0, budget = 1 shl 20, together = 3))
        c.prefetch(listOf(0.0), false, 20.0, 2)
        val places = HashSet<Long>()
        c.taken.first { assertTrue(it.jpeg != null); places += Math.round(it.seconds); places.size == 10 }
        assertEquals((0L..18L step 2).toSet(), places)
        // Led to the film once, not for every picture; and no connection for each.
        assertEquals(1, host.led.get())
        assertTrue("${host.opened} ${host.asked}", host.opened.get() <= 5 && host.asked.get() >= 11)
        c.stop(); host.server.shutdown()
    }

    @Test fun nothingIsAskedForBehindTheEnd() = runBlocking {
        val host = Host(ByteArray(5000) { 7 }); val reach = host.reach("/film")
        assertEquals(100, reach.read(0, 100).size); assertEquals(100, reach.read(4900, 1 shl 20).size)
        assertEquals(0, reach.read(5000, 10).size); assertEquals(0, reach.read(-3, 10).size); assertEquals(0, reach.read(Long.MAX_VALUE - 2, 10).size)
        assertEquals(2, host.asked.get()); assertEquals(4999, host.furthest)
        reach.close(); host.server.shutdown()
    }

    @Test fun aHostThatKnowsNoPartsIsNotReadToTheEnd() = runBlocking {
        val host = Host(ByteArray(5000) { 7 }, parts = false); val reach = host.reach("/film")
        assertEquals(100, reach.read(0, 100).size)
        try { reach.read(1000, 100); fail() } catch (_: FilmReach.Refused) {}
        reach.close()
        try { reach.read(0, 100); fail() } catch (_: Exception) {}
        host.server.shutdown()
    }

    /** The source's headers go along, but its sign-in stays with the server it was given for. */
    @Test fun headersGoAlongAndSignInsStay() = runBlocking {
        val far = Host(ByteArray(5000) { 7 }); val near = Host(ByteArray(0), elsewhere = far.server.url("/film").toString())
        val reach = near.reach("/there", mapOf("Referer" to "https://example.org/", "Authorization" to "Bearer made-up", "Range" to "bytes=1-2", "User-Agent" to "Own"))
        repeat(2) { assertEquals(100, reach.read(it * 100L, 100).size) }
        assertEquals("Bearer made-up", near.told.single().getHeader("Authorization"))
        assertEquals(2, far.told.size)
        for (t in far.told) { assertNull(t.getHeader("Authorization")); assertEquals("https://example.org/", t.getHeader("Referer")); assertEquals("Own", t.getHeader("User-Agent")) }
        assertEquals("bytes=100-199", far.told[1].getHeader("Range"))
        reach.close(); near.server.shutdown(); far.server.shutdown()
    }

    @Test fun whatWentWrongIsToldWithoutTheAddress() = runBlocking {
        val host = Host(ByteArray(10)); val said = ArrayList<String>(); val port = host.server.port
        host.server.shutdown()
        for (path in listOf("/film?token=secret")) {
            val reach = FilmReach.of("http://127.0.0.1:$port$path", emptyMap(), "Harbor test")!!
            try { reach.read(0, 10); fail() } catch (e: IOException) { said += generateSequence<Throwable>(e) { it.cause }.joinToString { "$it" } }
            reach.close()
        }
        assertFalse("$said", said.any { "127" in it || "secret" in it || "$port" in it })
        assertNull(FilmReach.of("nonsense", emptyMap(), "Harbor test"))
    }

    // ---- The shelf

    @Test fun aFilmSeenBeforeHasItsPictures() {
        val shelf = PictureShelf(folder.root, most = 2); val name = PictureShelf.name("tt1", "tt1:1:1", 100.2)
        assertEquals(name, PictureShelf.name("tt1", "tt1:1:1", 100.4)); assertFalse(name == PictureShelf.name("tt1", "tt1:1:1", 101.0))
        shelf.keep(byteArrayOf(1), 5, name)
        assertArrayEquals(byteArrayOf(1), shelf.pictures(name)[5])
        folder.root.resolve(name).setLastModified(1_000)
        shelf.keep(byteArrayOf(2), 1, "b"); shelf.keep(byteArrayOf(3), 1, "c")
        assertTrue(shelf.pictures(name).isEmpty()); assertEquals(1, shelf.pictures("b").size)
    }
}
