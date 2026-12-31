package app.harbor.tv

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.ResponseBody.Companion.asResponseBody
import okhttp3.ResponseBody.Companion.toResponseBody
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException

class NetTest {
    @Test fun anAnswerLongerThanIsTakenCountsAsNone() {
        assertEquals("12345", "12345".toResponseBody().text(5))
        assertEquals("123456", "123456".toResponseBody().text(null))
        // One that doesn't say how long it is, too; and it isn't read to its end.
        val long = Buffer().writeUtf8("1".repeat(100_000))
        assertTrue(runCatching { long.asResponseBody(null, -1).text(5) }.exceptionOrNull() is IOException)
    }

    @get:Rule val folder = TemporaryFolder()

    @Test fun onlyWhatIsOpenToAnybodyIsKept() {
        MockWebServer().use { server ->
            repeat(3) { server.enqueue(MockResponse().setHeader("Cache-Control", "public, max-age=600").setBody("x")) }
            val client = Net.keeping(OkHttpClient(), folder.root) { it.url.encodedPath == "/open" }
            fun ask(path: String) = client.newCall(Request.Builder().url(server.url(path)).build()).execute().use { it.body!!.string() }
            repeat(2) { ask("/open") }
            assertEquals(1, server.requestCount)
            repeat(2) { ask("/shut") }
            assertEquals(3, server.requestCount)
            client.cache!!.close()
        }
    }

    @Test fun whichAnswersAreAnybodys() {
        fun of(url: String, header: String? = null) = Net.anybodys(Request.Builder().url(url).apply { header?.let { header(it, "x") } }.build())
        assertTrue(of("https://v3-cinemeta.strem.io/meta/movie/tt1.json"))
        assertTrue(of("https://cinemeta-catalogs.strem.io/top/catalog/movie/top.json"))
        assertTrue(of("$HARBOR_TITLES/titles/meta/movie/tt1.json"))
        assertTrue(of("$HARBOR_SERVICE/titles/catalog/movie/top.json"))
        assertFalse(of("$HARBOR_SERVICE/sync/v1/state"))
        assertFalse(of("$HARBOR_SERVICE/identity/api/session"))
        assertFalse(of("https://v3-cinemeta.strem.io/catalog/movie/top/search=heat.json"))
        assertFalse(of("https://v3-cinemeta.strem.io/catalog/series/last-videos/lastVideosIds=tt1,tt2.json"))
        assertFalse(of("https://api.themoviedb.org/3/movie/550?api_key=k"))
        assertFalse(of("https://addon.example/key/stream/movie/tt1.json"))
        assertFalse(of("https://api.strem.io/api/getUser"))
        assertFalse(of("https://v3-cinemeta.strem.io/meta/movie/tt1.json", "Authorization"))
    }
}
