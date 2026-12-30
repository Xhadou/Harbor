package app.harbor.tv

import java.net.ConnectException
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** No test reaches a live service (android-tv/build.gradle.kts), whichever client it asks with. */
class NoNetworkTest {
    private fun holds(client: OkHttpClient) {
        for (scheme in listOf("https", "http")) {
            val e = assertThrows(ConnectException::class.java) { client.newCall(Request.Builder().url("$scheme://example.com/").build()).execute().close() }
            assertTrue("${e.message}", "127.0.0.1:9" in e.message.orEmpty())
        }
        MockWebServer().use { here ->
            here.enqueue(MockResponse().setBody("here"))
            client.newCall(Request.Builder().url(here.url("/")).build()).execute().use { assertEquals("here", it.body!!.string()) }
        }
    }

    @Test fun anyClient() = holds(OkHttpClient())
    @Test fun theAppsClient() = holds(Net.client)
}
