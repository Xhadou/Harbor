package app.harbor.tv

import java.io.IOException
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

/** What is asked of the service's near address, and when the service itself is. */
class NearDoorTest {
    private val json = "application/json"
    private fun said(code: Int, body: String, type: String) = MockResponse().setResponseCode(code).setBody(body).setHeader("Content-Type", type)

    @Test fun thePublicOnesGoNearAndNothingElse() {
        val d = NearDoor("https://far.test", "https://near.test")
        fun ask(url: String, vararg headers: String) = d.request(Request.Builder().url(url).headers(okhttp3.Headers.headersOf(*headers)).build())?.url?.toString()
        for (path in listOf(
            "/rank/manifest.json", "/api/imdb/title/tt0111161", "/api/imdb/episodes/tt0903747", "/api/tvdb/v4/search/remoteid/tt0903747",
            "/api/tvdb/v4/series/81189/extended?short=true", "/api/tvdb/v4/series/81189/episodes/default?page=0",
            "/api/tvdb/v4/series/81189/episodes/default/eng?page=12", "/api/tvdb/v4/seasons/30272/extended", "/api/tvdb/v4/seasons/30272/translations/eng",
        )) assertEquals("https://near.test$path", ask("https://far.test$path", "Accept", json))
        for (path in listOf(
            "/sync/v1/state", "/sync/v1/state?since=1", "/identity/api/me", "/themes/api/friends", "/api/simkl/ratings?ids=imdb%3Att1", "/titles/meta/movie/tt1.json",
            "/api/tvdb/v4/search?query=what%20was%20typed", "/api/tvdb/v4/login", "/rank/../sync/v1/state", "/tv/abc", "/api/tvdb/v4/series/81189/extended?short=true&x=1",
        )) assertNull(path, ask("https://far.test$path"))
        assertNull(ask("https://far.test/api/imdb/title/tt1", "Authorization", "Bearer x"))
        assertNull(ask("https://elsewhere.test/api/imdb/title/tt1"))
        assertNull(ask("http://far.test/api/imdb/title/tt1"))
    }

    private fun both(test: (far: MockWebServer, near: MockWebServer, clock: LongArray, ask: () -> Pair<Int, String>) -> Unit) {
        val far = MockWebServer().apply { start() }
        val near = MockWebServer().apply { start() }
        try {
            val clock = longArrayOf(0)
            val client = OkHttpClient.Builder().addInterceptor(NearDoor(far.url("/").toString(), near.url("/").toString()) { clock[0] }).build()
            test(far, near, clock) { client.newCall(Request.Builder().url(far.url("/api/imdb/title/tt1")).build()).execute().use { it.code to it.body!!.string() } }
        } finally { far.shutdown(); near.shutdown() }
    }

    @Test fun itsJsonIsTheAnswer() = both { far, near, _, ask ->
        near.enqueue(said(200, "{}", json)); near.enqueue(said(404, "{}", "$json; charset=utf-8"))
        assertEquals(200 to "{}", ask())
        assertEquals(404 to "{}", ask())
        assertEquals(0, far.requestCount)
    }

    @Test fun otherwiseTheServiceIsAskedAndTheNearOneRests() {
        for (bad in listOf(said(404, "Not passed on", "text/plain"), said(503, "no", "text/plain"), MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST))) both { far, near, clock, ask ->
            near.enqueue(bad); repeat(3) { far.enqueue(said(200, "{}", json)) }
            repeat(3) { assertEquals(200 to "{}", ask()) }
            assertEquals(3, far.requestCount)
            val had = near.requestCount
            clock[0] = 10 * 60_000L
            near.enqueue(said(200, "[]", json))
            assertEquals(200 to "[]", ask())
            assertEquals(had + 1, near.requestCount)
        }
    }

    @Test fun withoutAConnectionTheNearOneIsNotBlamed() = both { far, near, _, ask ->
        far.shutdown(); near.shutdown()
        repeat(2) { assertThrows(IOException::class.java) { ask() } }
    }
}
