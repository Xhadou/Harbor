package app.harbor.tv

import java.util.Base64
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** A token that has run out is renewed before it is sent, whatever the device's clock says. */
class EarlyRenewalTest {
    private val asked = mutableListOf<String>()
    private var renewalStatus = 200
    private val server = MockWebServer().apply {
        dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty()
                synchronized(asked) { asked += path.substringAfterLast('/') }
                return if (path.endsWith("/refresh")) MockResponse().setResponseCode(renewalStatus).setBody("""{"token":"${token(HOUR * 100)}","refresh":"r1"}""")
                else MockResponse().setBody("""{"docs":[]}""")
            }
        }
    }
    private val prefs = FakePrefs()
    private var clock = 10 * HOUR

    private fun token(ends: Long) = "v1." + Base64.getUrlEncoder().withoutPadding().encodeToString("""{"a":"u","s":"s","e":$ends}""".toByteArray()) + ".sig"
    private fun account() = HarborAccount(prefs, server.url("/").toString().trimEnd('/')) { clock }

    @After fun close() = server.shutdown()

    @Test fun `an hour after the token came it is renewed first, once`() = runBlocking {
        val account = account()
        account.adopt(token(clock + HOUR), "r0", "u", "name")
        clock += HOUR
        account.state()
        account.state()
        assertEquals(listOf("refresh", "state", "state"), asked)
    }

    @Test fun `a clock far ahead asks for no renewal`() = runBlocking {
        clock = 1_000 * HOUR
        val account = account()
        account.adopt(token(11 * HOUR), "r0", "u", "name")
        repeat(3) { account.state() }
        assertEquals(listOf("state", "state", "state"), asked)
    }

    @Test fun `a token kept without its time goes by its end, and only once`() = runBlocking {
        prefs.map["harborToken"] = token(HOUR)
        prefs.map["harborRefresh"] = "r0"
        // A clock so far ahead that the new one looks ended too: the time it came counts from then on.
        clock = 1_000 * HOUR
        val account = account()
        account.state()
        clock += 1_000
        account.state()
        assertEquals(listOf("refresh", "state", "state"), asked)
    }

    @Test fun `a renewal that can't be had leaves the request as it was`() = runBlocking {
        renewalStatus = 503
        val account = account()
        account.adopt(token(clock + HOUR), "r0", "u", "name")
        clock += HOUR
        account.state()
        account.state()
        assertEquals(listOf("refresh", "state", "state"), asked)
        assertEquals("r0", prefs.map["harborRefresh"])
    }

    @Test fun `only the service's tokens say when they end`() {
        assertEquals(5L, tokenEnds(token(5)))
        assertNull(tokenEnds("t1"))
        assertNull(tokenEnds("a.b.c"))
    }

    private companion object { const val HOUR = 3_600_000L }
}
