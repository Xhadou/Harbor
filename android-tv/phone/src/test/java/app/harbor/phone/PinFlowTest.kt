package app.harbor.phone

import android.app.Application
import app.harbor.phone.pages.start.ForgotFlow
import app.harbor.phone.pages.start.PinFlow
import app.harbor.tv.AppHost
import app.harbor.tv.AppModel
import app.harbor.tv.LibItem
import app.harbor.tv.Net
import app.harbor.tv.PinAsk
import app.harbor.tv.ReleaseChannel
import app.harbor.tv.Screen
import app.harbor.tv.SecretStore
import app.harbor.tv.TvProfile
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the PIN page does with an answer, whoever gives it. */
@OptIn(ExperimentalCoroutinesApi::class)
class PinFlowTest {
    private val did = ArrayList<String>()
    private var stands = true
    private val flow = PinFlow(PinAsk.Own { did += "in" }, { stands }) { did += "back"; stands = false }

    @Test fun aFingerThenThePinOpensItOnce() = runTest(UnconfinedTestDispatcher()) {
        val finger = CompletableDeferred<Boolean>()
        var looks = 0
        backgroundScope.launch { flow.look { looks++; finger.await() } }
        // Pressed again while the phone's own sheet is up.
        flow.look { looks++; true }
        assertEquals(1, looks)
        finger.complete(true)
        runCurrent()
        assertEquals(listOf("back", "in"), did)
        // The fourth digit was typed the moment the finger was taken.
        flow.done()
        assertEquals(listOf("back", "in"), did)
    }

    @Test fun aFingerRefusedLeavesThePin() = runTest(UnconfinedTestDispatcher()) {
        flow.look { false }
        assertTrue(did.isEmpty())
        // It may be asked for again, and the digits still do.
        var looks = 0
        flow.look { looks++; false }
        assertEquals(1, looks)
        flow.done()
        assertEquals(listOf("back", "in"), did)
    }

    @Test fun aFingerThatComesAfterThePageWasLeftOpensNothing() = runTest(UnconfinedTestDispatcher()) {
        val finger = CompletableDeferred<Boolean>()
        backgroundScope.launch { flow.look { finger.await() } }
        stands = false
        finger.complete(true)
        runCurrent()
        assertTrue(did.isEmpty())
    }

    @Test fun aForgottenPinPutAwayMeanwhileOpensNothing() = runTest(UnconfinedTestDispatcher()) {
        val answer = CompletableDeferred<String?>()
        val told = ArrayList<String>()
        var sent = 0
        val forgot = ForgotFlow({ sent++; answer.await() }, { told += it }) { did += "in" }
        forgot.send()
        assertEquals("nothing typed", 0, sent)
        forgot.password = "made up"
        backgroundScope.launch { forgot.send() }
        forgot.send()
        assertEquals(1, sent)
        assertTrue(forgot.busy)
        forgot.away = true
        answer.complete(null)
        runCurrent()
        assertTrue(did.isEmpty())
        assertTrue(told.isEmpty())
        assertFalse(forgot.busy)
    }

    @Test fun whatWentWrongIsToldWhereverTheyAre() = runTest(UnconfinedTestDispatcher()) {
        val told = ArrayList<String>()
        val forgot = ForgotFlow({ "wrong" }, { told += it }) { did += "in" }
        forgot.password = "made up"
        forgot.send()
        // On the page it stands under the field, and what was typed stays.
        assertEquals("wrong", forgot.error)
        assertEquals("made up", forgot.password)
        assertTrue(told.isEmpty())
        forgot.away = true
        forgot.send()
        assertEquals(listOf("wrong"), told)
        assertTrue(did.isEmpty())
    }

    @Test fun theRightPasswordOpensItAndIsForgotten() = runTest(UnconfinedTestDispatcher()) {
        val forgot = ForgotFlow({ null }, {}) { did += "in" }
        forgot.password = "made up"
        forgot.send()
        assertEquals(listOf("in"), did)
        assertEquals("", forgot.password)
    }

    private class Host : AppHost {
        override val appName = "Harbor Test"
        override val deviceName = "Test"
        override val thisDevice = "this device"
        override val releases: ReleaseChannel? = null
        override val hasIntro = false
        override val storage = SecretStore { TitleDeskTest.Prefs() }
        override fun publishContinue(items: List<LibItem>) {}
    }

    /** On the real model: the parent's PIN out of a child's profile, then the grown-up's own. */
    @Test fun aChildsWayOutAsksForBothPins() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        val real = Net.client
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("offline") }.build()
        val app = AppModel(Application(), Host())
        try {
            val grown = TvProfile("a", "A", null, "#888888", isPrimary = true)
            val child = TvProfile("k", "K", null, "#888888", isPrimary = false, kid = true, age = 6)
            app.profilePins.set(child, "1234")
            app.profilePins.set(grown, "5678")
            app.active = child
            app.switchProfile()
            app.choose(grown)
            val out = app.screen as Screen.Pin
            assertTrue(out.ask is PinAsk.Parent && out.profile == child)
            assertFalse(app.pinRight(out, "5678"))
            assertTrue(app.pinRight(out, "1234"))
            PinFlow(out.ask, { app.screen == out }) { app.back() }.done()
            // The next question stands in its place, and nobody is in yet.
            val own = app.screen as Screen.Pin
            assertTrue(own.ask is PinAsk.Own && own.profile == grown)
            assertEquals(child, app.active)
            // Back from there is the choice of profiles, not the child's question again.
            app.back()
            assertEquals(Screen.Who, app.screen)
        } finally {
            runBlocking { withTimeout(10_000) { app.viewModelScope.coroutineContext.job.cancelAndJoin() } }
            Net.client = real
            Dispatchers.resetMain()
        }
    }
}
