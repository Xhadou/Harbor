package app.harbor.phone

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import app.harbor.phone.base.TvDesk
import app.harbor.phone.base.TvPlace
import app.harbor.phone.base.TvStep
import app.harbor.tv.TvAsk
import app.harbor.tv.TvCode
import app.harbor.tv.TvLook
import app.harbor.tv.TvSent
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** When a TV's code is asked about, and what is sent when. */
@OptIn(ExperimentalCoroutinesApi::class)
class TvDeskTest {
    private val link = "harbor://tv/ABCDEFGH23.K7QX4MD2"
    private val other = "harbor://tv/ABCDEFGH24.K7QX4MD2"

    private class Tv : TvAsk {
        override val device = "Living room TV"
        override var ended = false
        val answers = ArrayDeque<TvSent>()
        var hold: CompletableDeferred<Unit>? = null
        var sends = 0
        var givenUp = 0
        override suspend fun send(): TvSent { sends++; hold?.await(); return answers.removeFirstOrNull() ?: TvSent.Done }
        override suspend fun giveUp() { givenUp++ }
    }

    private inner class Room(scope: TestScope) {
        var place by mutableStateOf(TvPlace.In)
        var signedIn = true
        val tv = Tv()
        var found: TvLook = TvLook.Ready(tv)
        var hold: CompletableDeferred<Unit>? = null
        val looked = mutableListOf<TvCode>()
        val pages = mutableListOf<String>()
        var asides = 0
        val refusals = mutableListOf<TvPlace>()
        val refused get() = refusals.size
        val desk = TvDesk(scope.backgroundScope, { looked += it; hold?.await(); found }, { place }, { signedIn }, { pages += it }, { refusals += it }, { asides++ }, { scope.currentTime })
        fun goes(to: TvPlace) { place = to; settle() }
        fun came(l: String = link) { desk.came(l); settle() }
        fun scans(text: String) { desk.scan(); desk.scanned(text); settle() }
        fun settle() = Snapshot.sendApplyNotifications()
        val at get() = desk.sheet?.at
    }

    private fun tried(go: suspend TestScope.(Room) -> Unit) = runTest(UnconfinedTestDispatcher()) { go(Room(this)) }

    @Test fun `nothing is sent before it is pressed`() = tried { r ->
        r.came()
        assertEquals(TvStep.Asking, r.at)
        assertEquals("Living room TV", r.desk.sheet?.tv?.device)
        assertEquals(0, r.tv.sends)
        r.desk.send()
        assertEquals(TvStep.Done, r.at)
        r.desk.send()
        assertEquals(1, r.tv.sends)
    }

    @Test fun `scanned signed out, it is asked about right after the sign-in`() = tried { r ->
        r.place = TvPlace.SignedOut
        r.scans(link)
        assertFalse(r.desk.scanning)
        assertTrue(r.desk.waitsForSignIn)
        assertNull(r.desk.sheet)
        // The recovery key is shown, the first pull runs.
        r.goes(TvPlace.Busy)
        assertNull(r.desk.sheet)
        // Before anybody has said who is watching.
        r.goes(TvPlace.Who)
        assertEquals(TvStep.Asking, r.at)
        assertFalse(r.desk.waitsForSignIn)
        assertEquals("looked for once", 1, r.looked.size)
        assertEquals(0, r.tv.sends)
    }

    @Test fun `a link that finds nobody signed in waits the same way`() = tried { r ->
        r.place = TvPlace.SignedOut
        r.came()
        assertTrue(r.desk.waitsForSignIn)
        assertEquals("nothing is looked for yet", 0, r.looked.size)
        r.goes(TvPlace.Child)
        assertEquals(TvStep.Asking, r.at)
        assertEquals(0, r.refused)
    }

    @Test fun `a link waits until a profile is open`() = tried { r ->
        r.place = TvPlace.Who
        r.came()
        assertNull(r.desk.sheet)
        assertFalse(r.desk.waitsForSignIn)
        assertEquals(0, r.asides)
        r.goes(TvPlace.In)
        assertEquals(TvStep.Asking, r.at)
        assertEquals("Settings give way to it", 1, r.asides)
        r.desk.close()
        r.scans(other)
        assertEquals("but not to a code scanned from there", 1, r.asides)
    }

    @Test fun `a child's profile can't, and the link is dropped`() = tried { r ->
        r.place = TvPlace.Who
        r.came()
        r.goes(TvPlace.Child)
        assertEquals(1, r.refused)
        r.goes(TvPlace.In)
        assertNull(r.desk.sheet)
        assertEquals(0, r.looked.size)
        r.goes(TvPlace.Child)
        r.came()
        assertEquals(2, r.refused)
    }

    @Test fun `nor a profile that may not manage the account`() = tried { r ->
        r.place = TvPlace.Barred
        r.came()
        assertEquals(listOf(TvPlace.Barred), r.refusals)
        assertNull(r.desk.sheet)
        assertEquals(0, r.looked.size)
        // Unless the account's password has just been typed.
        r.place = TvPlace.SignedOut
        r.came()
        r.goes(TvPlace.Barred)
        assertEquals(TvStep.Asking, r.at)
    }

    @Test fun `a waiting code is dropped after ten minutes`() = tried { r ->
        r.place = TvPlace.SignedOut
        r.scans(link)
        advanceTimeBy(9 * 60_000L); r.settle()
        assertTrue(r.desk.waitsForSignIn)
        advanceTimeBy(65_000); r.settle()
        assertFalse(r.desk.waitsForSignIn)
        r.goes(TvPlace.Who)
        assertNull(r.desk.sheet)
    }

    @Test fun `one that ended on its TV meanwhile says so`() = tried { r ->
        r.place = TvPlace.SignedOut
        r.scans(link)
        r.tv.ended = true
        r.goes(TvPlace.Who)
        assertEquals(TvStep.Ended, r.at)
        r.desk.send()
        assertEquals(0, r.tv.sends)
    }

    @Test fun `the last link counts`() = tried { r ->
        r.came()
        r.came(other)
        assertEquals("ABCDEFGH24", r.desk.sheet?.code?.id)
        assertEquals(1, r.tv.givenUp)
        r.came("harbor://tv/nonsense")
        assertEquals("ABCDEFGH24", r.desk.sheet?.code?.id)
    }

    @Test fun `a wrong code keeps the scanner open`() = tried { r ->
        r.scans("https://example.com")
        assertTrue(r.desk.scanning && r.desk.wrong)
        advanceTimeBy(3_000)
        assertFalse(r.desk.wrong)
        assertEquals(0, r.looked.size)
        // One no TV has signed is asked for once, however often it is seen.
        r.found = TvLook.Foreign
        repeat(3) { r.desk.scanned(link) }
        assertTrue(r.desk.scanning && r.desk.wrong)
        assertEquals(1, r.looked.size)
        r.found = TvLook.Ready(r.tv)
        r.desk.scanned(other)
        assertFalse(r.desk.scanning)
        assertEquals(TvStep.Asking, r.at)
    }

    @Test fun `a code is taken once`() = tried { r ->
        r.hold = CompletableDeferred()
        r.desk.scan()
        repeat(5) { r.desk.scanned(link) }
        assertTrue(r.desk.looking)
        assertEquals(1, r.looked.size)
        // Closed before the answer: nothing comes up after it.
        r.desk.stopScan()
        r.hold!!.complete(Unit)
        assertNull(r.desk.sheet)
        r.desk.scanned(link)
        assertEquals(1, r.looked.size)
    }

    @Test fun `what a TV asks for besides opens in the browser`() = tried { r ->
        r.found = TvLook.Page("https://x/tv#1.2")
        r.scans(link)
        assertEquals(listOf("https://x/tv#1.2"), r.pages)
        assertFalse(r.desk.scanning)
        assertNull(r.desk.sheet)
        r.came()
        assertEquals(2, r.pages.size)
        assertNull(r.desk.sheet)
    }

    @Test fun `without a connection it is tried again, looking or sending`() = tried { r ->
        r.found = TvLook.Unreachable
        r.scans(link)
        assertEquals(TvStep.Unreachable, r.at)
        r.found = TvLook.Ready(r.tv)
        r.desk.again()
        assertEquals(TvStep.Asking, r.at)
        r.tv.answers += TvSent.Unreachable
        r.desk.send()
        assertEquals(TvStep.Unreachable, r.at)
        r.desk.again()
        assertEquals(TvStep.Done, r.at)
        assertEquals(2, r.tv.sends)
    }

    @Test fun `every other way it can go`() = tried { r ->
        for ((look, step) in listOf(TvLook.Ended to TvStep.Ended, TvLook.Refused to TvStep.Refused, TvLook.Foreign to TvStep.Foreign)) {
            r.found = look
            r.came()
            assertEquals(step, r.at)
        }
        r.found = TvLook.Ready(r.tv)
        for ((sent, step) in listOf(TvSent.Ended to TvStep.Ended, TvSent.Refused to TvStep.Refused)) {
            r.came()
            r.tv.answers += sent
            r.desk.send()
            assertEquals(step, r.at)
        }
    }

    @Test fun `put away, a TV is given up, but not while it is being set up`() = tried { r ->
        r.tv.hold = CompletableDeferred()
        r.came()
        r.desk.send()
        r.desk.close(); r.came(other); r.desk.scan()
        assertEquals(TvStep.Sending, r.at)
        assertEquals("ABCDEFGH23", r.desk.sheet?.code?.id)
        assertEquals(0, r.tv.givenUp)
        assertFalse(r.desk.scanning)
        r.tv.answers += TvSent.Unreachable
        r.tv.hold!!.complete(Unit)
        r.desk.close()
        assertNull(r.desk.sheet)
        assertEquals(1, r.tv.givenUp)
    }

    @Test fun `scanning another code leaves the last one`() = tried { r ->
        r.found = TvLook.Ended
        r.came()
        r.desk.scan()
        assertNull(r.desk.sheet)
        assertTrue(r.desk.scanning)
    }

    @Test fun `signed out by Harbor while sending, it waits for the sign-in`() = tried { r ->
        r.came()
        r.tv.answers += TvSent.Refused
        r.signedIn = false
        r.desk.send(); r.settle()
        assertNull("the page may still be the old one", r.desk.sheet)
        r.goes(TvPlace.SignedOut)
        assertNull(r.desk.sheet)
        assertTrue(r.desk.waitsForSignIn)
        r.signedIn = true
        r.goes(TvPlace.Who)
        assertNotNull(r.desk.sheet)
        assertEquals(TvStep.Asking, r.at)
        assertEquals("only once more when it is pressed", 1, r.tv.sends)
    }
}
