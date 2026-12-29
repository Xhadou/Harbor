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

    @Test fun aDefinitiveFailureIsRememberedForAWhile() = runTest {
        var clock = 1_000L
        var calls = 0
        val renewals = Renewals(now = { clock }) { calls++; false }
        assertFalse(renewals.after401(renewals.generation))
        clock += 5_000
        // the next saves against the same dead session do not each try to renew it
        assertFalse(renewals.after401(renewals.generation))
        assertFalse(renewals.after401(renewals.generation))
        assertEquals(1, calls)
    }

    @Test fun aRememberedFailureIsTriedAgainOnceItHasAged() = runTest {
        var clock = 1_000L
        var ok = false
        var calls = 0
        val renewals = Renewals(now = { clock }) { calls++; ok }
        assertFalse(renewals.after401(renewals.generation))
        clock += Renewals.REMEMBER_FAILURE_MS + 1
        ok = true
        assertTrue(renewals.after401(renewals.generation))
        assertEquals(2, calls)
    }

    @Test fun aSignInForgetsAFailedRenewal() = runTest {
        var ok = false
        var calls = 0
        val renewals = Renewals(now = { 1_000L }) { calls++; ok }
        assertFalse(renewals.after401(renewals.generation))
        renewals.reset()
        ok = true
        assertTrue(renewals.after401(renewals.generation))
        assertEquals(2, calls)
    }

    @Test fun aNetworkFailureWhileRenewingPassesOnAndIsNotRemembered() = runTest {
        var down = true
        var calls = 0
        val renewals = Renewals(now = { 1_000L }) { calls++; if (down) throw networkFailure(); true }
        val began = renewals.generation
        val e = runCatching { renewals.after401(began) }.exceptionOrNull() as HarborException
        assertTrue(e.retryable)
        down = false
        assertTrue(renewals.after401(began))
        assertEquals(2, calls)
    }

    // A renewal started before a sign-in or sign-out belongs to a session that is gone.

    @Test fun aRenewalFinishingAfterAResetStoresNothing() = runTest {
        var stored = "old"
        lateinit var renewals: Renewals
        renewals = Renewals(now = { 1_000L }) { epoch ->
            delay(100)
            renewals.commitIf(epoch) { stored = "renewed" }
        }
        val began = renewals.generation
        val result = async { renewals.after401(began) }
        delay(50)
        renewals.reset()
        assertFalse(result.await())
        assertEquals("old", stored)
        assertEquals(began, renewals.generation)
    }

    @Test fun aRefusalFinishingAfterAResetIsNotRemembered() = runTest {
        var calls = 0
        val renewals = Renewals(now = { 1_000L }) { calls++; delay(100); false }
        val result = async { renewals.after401(renewals.generation) }
        delay(50)
        renewals.reset()
        assertFalse(result.await())
        // the new session is not held to the old one's refusal: a renewal is tried at once
        assertFalse(renewals.after401(renewals.generation))
        assertEquals(2, calls)
    }

    @Test fun aRenewalStartedAfterAResetStores() = runTest {
        var stored = "old"
        lateinit var renewals: Renewals
        renewals = Renewals(now = { 1_000L }) { epoch -> renewals.commitIf(epoch) { stored = "renewed" } }
        renewals.reset()
        assertTrue(renewals.after401(renewals.generation))
        assertEquals("renewed", stored)
        assertEquals(1L, renewals.generation)
    }
}
