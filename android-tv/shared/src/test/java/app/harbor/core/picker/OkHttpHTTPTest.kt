package app.harbor.core.picker

import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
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
import org.junit.Test
import java.util.concurrent.TimeUnit

class OkHttpHTTPTest {
    private val server = MockWebServer().apply { start() }
    private val http = OkHttpHTTP(OkHttpClient())
    private val url get() = server.url("/secret/stream/movie/tt1.json").toString()

    @After fun stop() = server.shutdown()

    private fun failure(address: String = url, patience: Double? = null): Exception? = runBlocking {
        try { http.send(HTTPRequest(address, patience)); null } catch (e: Exception) { e }
    }

    @Test fun anyStatusIsAnAnswer() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"a":"進"}"""))
        server.enqueue(MockResponse().setResponseCode(503).setBody("<html>"))
        assertEquals("""{"a":"進"}""", http.send(HTTPRequest(url)).json.toString())
        val refused = http.send(HTTPRequest(url, post = "{}"))
        assertEquals(listOf("GET" to "", "POST" to "{}"), List(2) { server.takeRequest() }.map { it.method to it.body.readUtf8() })
        assertEquals(503, refused.status)
        assertFalse(refused.ok)
        assertEquals(null, refused.json)
    }

    @Test fun whatCantBeReachedNeverNamesItsAddress() {
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AT_START))
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
        for (e in listOf(failure(), failure(patience = 0.3), failure("not an address/secret"))) {
            assertTrue("$e", e is Unreachable)
            assertFalse("secret" in e!!.stackTraceToString())
        }
    }

    /** Any addon may send one; packed it is small on the way and fills the memory here. */
    @Test fun anAnswerWithoutEndIsNone() = runBlocking {
        val long = Buffer().also { b -> GzipSink(b).buffer().use { out -> repeat(9) { out.write(ByteArray(1024 * 1024) { ' '.code.toByte() }) } } }
        server.enqueue(MockResponse().setHeader("Content-Encoding", "gzip").setBody(long))
        server.enqueue(MockResponse().setBody("{}"))
        assertTrue(failure() is Unreachable)
        assertEquals("{}", http.send(HTTPRequest(url)).text)
    }

    @Test fun leavingStopsTheRequest() = runBlocking {
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
        val client = OkHttpClient()
        val work = launch { OkHttpHTTP(client).send(HTTPRequest(url)) }
        while (client.dispatcher.runningCallsCount() == 0) delay(5)
        server.takeRequest(5, TimeUnit.SECONDS)
        work.cancel()
        work.join()
        for (i in 0 until 200) if (client.dispatcher.runningCallsCount() > 0) delay(10)
        assertEquals(0, client.dispatcher.runningCallsCount())
    }
}
