package app.harbor.tv

import java.io.IOException
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** How Harbor's answer to a token renewal is read, with the HTTP call stood in for. */
class RenewRequestTest {
    private suspend fun answer(code: Int, body: String = "") = requestRenewal("r0") { code to body }

    private suspend fun failure(block: suspend () -> Any?): HarborException =
        runCatching { block() }.exceptionOrNull() as HarborException

    @Test fun aNewSecretReplacesTokenAndRefresh() = runTest {
        val r = answer(200, """{"token":"t1","refresh":"r1"}""")!!
        assertEquals("t1", r.token)
        assertEquals("r1", r.refresh)
    }

    @Test fun anAnswerWithoutANewSecretKeepsTheOldOne() = runTest {
        val r = answer(200, """{"token":"t1"}""")!!
        assertEquals("t1", r.token)
        assertEquals("r0", r.refresh)
    }

    @Test fun anAnswerWithoutATokenIsNotARefusal() = runTest {
        assertTrue(failure { answer(200, """{"refresh":"r1"}""") }.retryable)
        assertTrue(failure { answer(200, "<html>") }.retryable)
    }

    @Test fun aDefinitiveRefusalEndsTheSession() = runTest {
        for (code in listOf(400, 401, 403)) assertNull("$code", answer(code, """{"error":"refresh_invalid"}"""))
        assertNull(answer(401, "<html>denied</html>"))
    }

    @Test fun aPassingTroubleIsRetryableNotARefusal() = runTest {
        for (code in listOf(408, 409, 429, 500, 502, 503)) {
            assertTrue("$code", failure { answer(code) }.retryable)
        }
    }

    @Test fun noConnectionIsRetryableNotARefusal() = runTest {
        val e = failure { requestRenewal("r0") { throw IOException("down") } }
        assertTrue(e.retryable)
        assertEquals(0, e.status)
    }

    @Test fun theSecretIsSentInTheBody() = runTest {
        var sent = ""
        requestRenewal("r0") { sent = it; 200 to """{"token":"t"}""" }
        assertEquals("""{"refresh":"r0"}""", sent)
    }

    // The two ways through Renewals: a refusal is remembered and ends the session, a trouble is not.

    @Test fun aRefusalIsRememberedAndATroubleIsNot() = runTest {
        var code = 401
        var calls = 0
        val renewals = Renewals(now = { 1_000L }) { calls++; requestRenewal("r0") { code to "" } != null }
        assertFalse(renewals.after401(renewals.generation))
        assertFalse(renewals.after401(renewals.generation))
        assertEquals(1, calls)

        renewals.reset()
        code = 503
        repeat(2) { assertTrue(failure { renewals.after401(renewals.generation) }.retryable) }
        assertEquals(3, calls)
        code = 200
        assertNotNull(requestRenewal("r0") { 200 to """{"token":"t"}""" })
    }
}
