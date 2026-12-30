package app.harbor.core.usage

import app.harbor.core.usage.UsageBook.Kind
import app.harbor.core.usage.UsageBook.Network
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import okio.Buffer
import okio.GzipSink
import okio.buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId

class MeterTest {
    private val server = MockWebServer()
    private var at = 1_798_655_400_000
    private val meter = Meter { at }.apply { on = true }
    private lateinit var client: OkHttpClient
    private val heads = 400L

    @Before fun open() {
        server.start()
        meter.near = setOf(server.hostName)
        client = OkHttpClient.Builder().counted(Kind.other, meter).build()
    }

    @After fun close() = server.close()

    private fun ask(path: String = "/", label: Meter.Label? = null) = Request.Builder().url(server.url(path)).tag(Meter.Label::class.java, label).build()
    private fun whole(r: Request) = client.newCall(r).execute().use { it.body!!.bytes().size.toLong() }
    private fun film(bytes: Int) = MockResponse().setBody(Buffer().write(ByteArray(bytes) { it.toByte() }))

    @Test fun aWholeAnswerWithItsHeads() {
        server.enqueue(film(3_000_000))
        val use = Meter.Use("tt1", "Film A", "poster", "p1", "1080p")
        assertEquals(3_000_000, whole(ask(label = Meter.Label(Kind.film, use))))
        val (line, named) = meter.take().single()
        assertEquals(listOf("2026-12", Kind.film, Network.wifi, "tt1", "p1", "1080p"), listOf(line.day.take(7), line.kind, line.network, line.title, line.profile, line.quality))
        assertEquals(UsageBook.Title("Film A", "poster"), named)
        assertTrue("${line.received}", line.received in 3_000_001..3_000_000 + heads)
        assertTrue("${line.sent}", line.sent in 1..heads)
        assertTrue(meter.take().isEmpty())
    }

    @Test fun oneThatIsLeftCountsForWhatWasReadOfIt() {
        server.enqueue(film(20_000_000).throttleBody(1 shl 20, 20, java.util.concurrent.TimeUnit.MILLISECONDS))
        val call = client.newCall(ask())
        call.execute().use { it.body!!.source().readByteArray(2_000_000); call.cancel() }
        val came = meter.take().single().first.received
        assertTrue("$came", came in 2_000_000..2_000_000 + 2 * 8192 + heads)
    }

    @Test fun oneThatBreaksOffCountsForWhatCame() {
        server.enqueue(film(4_000_000).setSocketPolicy(SocketPolicy.DISCONNECT_DURING_RESPONSE_BODY))
        assertTrue(runCatching { whole(ask()) }.isFailure)
        val came = meter.take().single().first.received
        assertTrue("$came", came in 100_000..2_100_000)
    }

    @Test fun everyStepOfARedirectCounts() {
        server.enqueue(film(500).setResponseCode(302).setHeader("Location", "/there"))
        server.enqueue(film(100_000))
        whole(ask(label = Meter.Label(Kind.download)))
        val line = meter.take().single().first
        assertEquals(Kind.download, line.kind)
        assertTrue("${line.received}", line.received in 100_100..100_500 + 2 * heads)
    }

    @Test fun whatIsPackedCountsAsItCame() {
        val packed = Buffer().also { b -> GzipSink(b).buffer().use { it.writeUtf8("a".repeat(1_000_000)) } }
        val small = packed.size
        server.enqueue(MockResponse().setBody(packed).setHeader("Content-Encoding", "gzip"))
        assertEquals(1_000_000, whole(ask()))
        assertTrue(meter.take().single().first.received in small..small + heads)
    }

    @Test fun whatIsSentCounts() {
        server.enqueue(MockResponse())
        client.newCall(ask().newBuilder().post(ByteArray(50_000).toRequestBody("text/plain".toMediaType())).build()).execute().close()
        assertTrue(meter.take().single().first.sent in 50_001..50_000 + heads)
    }

    @Test fun aRefusalCountsToo() {
        server.enqueue(film(2_000).setResponseCode(403))
        client.newCall(ask()).execute().use { it.body!!.bytes() }
        assertTrue(meter.take().single().first.received > 2_000)
    }

    @Test fun byTheNetworkTheConnectionIsOn() {
        meter.isMobile = { it != null }
        server.enqueue(film(10))
        whole(ask())
        assertEquals(Network.mobile, meter.take().single().first.network)
    }

    @Test fun nothingFromHomeAndNothingWhileOff() {
        meter.near = emptySet()
        server.enqueue(film(10)); whole(ask())
        meter.near = setOf(server.hostName); meter.on = false
        server.enqueue(film(10)); whole(ask())
        assertTrue(meter.take().isEmpty())
    }

    @Test fun midnightDividesAFilm() {
        val zone = ZoneId.systemDefault()
        val midnight = LocalDate.of(2026, 12, 31).atStartOfDay(zone).toInstant().toEpochMilli()
        val film = Meter.Label(Kind.film)
        for (t in listOf(midnight - 5_000, midnight - 1, midnight, midnight + 1)) { at = t; meter.add(film, received = 1, mobile = false) }
        assertEquals(listOf("2026-12-30" to 2L, "2026-12-31" to 2L), meter.take().map { it.first.day to it.first.received })
    }

    @Test fun homeAndHere() {
        for (h in listOf("127.0.0.1", "[::1]", "localhost", "a.localhost", "tv.local", "10.0.2.2", "172.16.0.9", "172.31.0.1", "192.168.1.5", "169.254.1.1", "fd00::1", "fc00::1", "fe80::1", "::ffff:192.168.1.5", "192-168-1-5.abc.plex.direct"))
            assertFalse(h, Meter.counts(h))
        for (h in listOf("8.8.8.8", "172.15.0.1", "172.32.0.1", "11.0.0.1", "192.169.0.1", "2606:4700::1111", "example.com", "10.example.com", "local.example", "85-10-1-5.abc.plex.direct"))
            assertTrue(h, Meter.counts(h))
    }
}
