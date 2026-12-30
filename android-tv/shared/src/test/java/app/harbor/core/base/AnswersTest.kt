package app.harbor.core.base

import app.harbor.core.browse.fetching
import app.harbor.core.browse.get
import app.harbor.core.titles.HttpAsk
import app.harbor.core.titles.getJson
import app.harbor.core.titles.sending
import app.harbor.core.tracking.call
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Long answers are read away from the thread that draws, and nobody goes on asking for someone who has left. */
class AnswersTest {
    private val client = OkHttpClient()
    private val main = OwnThread()
    private val rows = 5_000
    private val long = """{"data":[${(1..rows).joinToString(",") { """{"id":$it,"title":"The name of number $it","overview":"What it is about, in a sentence of the usual length.","year":2010}""" }}]}"""
    private val server = MockWebServer().apply {
        dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest) =
                if (request.path == "/never") MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE) else MockResponse().setBody(long)
        }
        start()
    }
    private val url = server.url("/long").toString()

    @After fun end() { main.close(); server.shutdown() }

    /** Reading it takes some eight times its size; to be handed it, next to nothing. */
    private fun reads(ask: suspend () -> Any?) {
        ask.let { main.run(it) } // the classes' own cost, once
        val (got, cost) = main.run(ask)
        assertEquals(rows, ((got as JsonObject)["data"] as JsonArray).size)
        assertTrue("${cost.bytes / 1024} KB of reading on the thread that draws", cost.bytes < long.length / 2)
    }

    @Test fun aPagesAnswerIsReadElsewhere() = reads { fetching { client }.get(url).json }

    @Test fun aTitlesAnswerIsReadElsewhere() = reads { sending { client }(HttpAsk("GET", url))!!.json }

    @Test fun aTrackersAnswerIsReadElsewhere() {
        val send: app.harbor.core.tracking.Send = { r -> client.newCall(r).execute().use { it.code to it.body!!.string() } }
        reads { send.call("GET", url).json }
    }

    @Test fun textFromAnywhereIsReadElsewhere() {
        reads { getJson({ long }, url) }
        reads { readJson(long) }
    }

    @Test fun aRequestEndsWithItsAsker() {
        val never = server.url("/never").toString()
        val started = System.nanoTime()
        main.run {
            assertNull(withTimeoutOrNull(300) { sending { client }(HttpAsk("GET", never)) ?: "answered" })
            assertNull(withTimeoutOrNull(300) { fetching { client }.get(never) })
        }
        assertTrue("it was waited for", (System.nanoTime() - started) / 1e9 < 5)
        val until = System.nanoTime() + 5_000_000_000
        while (client.dispatcher.runningCallsCount() > 0 && System.nanoTime() < until) Thread.sleep(10)
        assertEquals(0, client.dispatcher.runningCallsCount())
    }
}
