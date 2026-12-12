package app.harbor.tv

import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RenewalsTest {
    @Test fun concurrentRefusalsRenewOnce() = runTest {
        var calls = 0
        val renewals = Renewals { calls++; delay(100); true }
        val began = renewals.generation
        val results = (1..5).map { async { renewals.after401(began) } }.awaitAll()
        assertEquals(1, calls)
        assertTrue(results.all { it })
    }

    @Test fun aRefusalOfARequestSentBeforeTheLastRenewalReusesIt() = runTest {
        var calls = 0
        val renewals = Renewals { calls++; true }
        val old = renewals.generation
        assertTrue(renewals.after401(old))
        assertTrue(renewals.after401(old))
        assertEquals(1, calls)
    }

    @Test fun aRequestSentAfterARenewalMayRenewAgain() = runTest {
        var calls = 0
        val renewals = Renewals { calls++; true }
        renewals.after401(renewals.generation)
        renewals.after401(renewals.generation)
        assertEquals(2, calls)
    }

    @Test fun aFailedRenewalIsReportedAndNotRemembered() = runTest {
        var ok = false
        var calls = 0
        val renewals = Renewals { calls++; ok }
        val began = renewals.generation
        assertFalse(renewals.after401(began))
        ok = true
        assertTrue(renewals.after401(began))
        assertEquals(2, calls)
    }
}
