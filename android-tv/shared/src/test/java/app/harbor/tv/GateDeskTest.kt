package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import app.harbor.tv.GateDesk.Ask
import app.harbor.tv.GateDesk.Form
import app.harbor.tv.GateDesk.Place
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** The sign-in page's questions one after another: which follows, where back leads, and where a refusal is said (the Mac's GateStepsTests). */
@OptIn(ExperimentalCoroutinesApi::class)
class GateDeskTest {
    private val real = Net.client
    private lateinit var model: AppModel
    /** What the service refuses with; null: it lets in. */
    private var refuses: Pair<Int, String>? = null

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val no = refuses
            val (code, body) = when {
                !chain.request().url.encodedPath.startsWith("/identity/api/") -> 404 to "{}"
                no != null -> no.first to """{"error":"${no.second}"}"""
                else -> 200 to """{"token":"t","refresh":"r","user":{"id":"u1","username":"sam"},"recoveryCode":"AAAAA-BBBBB-CCCCC-DDDDD"}"""
            }
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("").body(body.toResponseBody("application/json".toMediaType())).build()
        }.build()
        model = AppModel(Application(), FakeHost(prefs = FakePrefs()))
    }

    @After fun end() {
        runBlocking { model.viewModelScope.coroutineContext.job.cancelAndJoin() }
        Dispatchers.resetMain()
        Net.client = real
    }

    private fun gate(known: Boolean = true, last: String? = null) = GateDesk(known, last) { d, answer -> model.signIn(d, answer) }

    private fun fill(d: GateDesk, name: String = "sam", password: String = "long enough") {
        d.username = name
        d.password = password
        d.again = password
        d.pasteKey("AAAAA-BBBBB-CCCCC-DDDDD")
    }

    private fun sent(d: GateDesk) = runBlocking { withTimeout(120_000) { while (d.busy) delay(5) } }

    @Test fun aFormIsAskedOneThingAtATime() {
        val d = gate()
        assertEquals(Place(Form.SignIn, Ask.Name), d.place); assertFalse(d.canGoBack)
        d.next()
        assertEquals("nothing was typed", Ask.Name, d.ask)
        d.username = " sam "
        d.next()
        assertEquals(Ask.Password, d.ask); assertEquals(listOf(Ask.Name), d.trail.map { it.ask }); assertTrue(d.canGoBack)

        d.rename()
        d.turn(Form.Create)
        fill(d)
        val seen = mutableListOf(d.ask)
        repeat(3) { d.next(); seen += d.ask }
        assertEquals(listOf(Ask.Name, Ask.Password, Ask.Again, Ask.Agree), seen)
        assertFalse("the last one is sent by its own press", d.busy)
    }

    @Test fun aWrongAnswerIsSaidWhereItIsAndGoesAsItIsTyped() {
        val d = gate(known = false)
        assertEquals(Form.Create, d.form)
        d.username = "a b"
        assertNull("not before one goes on", d.trouble)
        d.next()
        assertEquals(Ask.Name, d.ask); assertEquals("3 to 24 letters, numbers, or underscores.", d.trouble)
        d.username = "sam"
        d.touched()
        assertNull(d.trouble)
        d.next()
        d.password = "short"
        d.next()
        assertEquals(Ask.Password, d.ask); assertEquals("At least 8 characters", d.trouble)
        d.password = "long enough"
        d.next()
        d.again = "long enougj"
        d.next()
        assertEquals(Ask.Again, d.ask); assertEquals("Passwords don't match.", d.trouble)
        d.back()
        assertEquals(Ask.Password, d.ask); assertNull(d.trouble); assertEquals("long enough", d.password)
    }

    @Test fun backLeadsTheWayOneCame() {
        val d = gate()
        d.username = "sam"
        d.next()
        d.password = "guess"
        d.turn(Form.Reset)
        // The name is known already.
        assertEquals(Place(Form.Reset, Ask.Key), d.place); assertTrue(d.password.isEmpty())
        d.back()
        assertEquals(Place(Form.Reset, Ask.Name), d.place)
        d.back()
        assertEquals(Place(Form.SignIn, Ask.Password), d.place)
        d.back()
        assertEquals(Place(Form.SignIn, Ask.Name), d.place); assertFalse(d.canGoBack)
        d.back()
        assertEquals(Ask.Name, d.ask)

        // From one form to the other and back again is not a longer and longer way.
        repeat(3) { d.turn(Form.Create); d.turn(Form.SignIn) }
        assertTrue(d.trail.isEmpty())
    }

    @Test fun aResetWithoutANameAsksForItFirst() {
        val d = gate()
        d.turn(Form.Reset)
        assertEquals(Ask.Name, d.ask)
        fill(d)
        val seen = mutableListOf(d.ask)
        repeat(3) { d.next(); seen += d.ask }
        assertEquals(listOf(Ask.Name, Ask.Key, Ask.Password, Ask.Again), seen)
    }

    @Test fun signingInAndUpShareWhatWasTypedAndAResetDoesNot() {
        val d = gate()
        fill(d)
        d.turn(Form.Create)
        assertEquals("long enough", d.password)
        d.turn(Form.Reset)
        assertEquals(listOf("sam", "", "", ""), listOf(d.username, d.password, d.again, d.key))
        fill(d)
        d.turn(Form.SignIn)
        assertEquals(listOf("sam", "", "", ""), listOf(d.username, d.password, d.again, d.key))
    }

    @Test fun aTakenNameLeadsBackToItAndTheRestStands() {
        refuses = 409 to "username_taken"
        val d = gate(known = false)
        fill(d)
        repeat(4) { d.next() }
        assertTrue(d.busy)
        d.back()
        assertEquals("not while it is asked", Ask.Agree, d.ask)
        sent(d)
        assertEquals(Ask.Name, d.ask); assertTrue(d.trail.isEmpty())
        assertEquals("That username is already taken. Try a different one.", d.trouble)
        d.username = "sam2"
        d.touched()
        d.next()
        assertEquals(Ask.Agree, d.ask); assertEquals(listOf(Ask.Name, Ask.Password, Ask.Again), d.trail.map { it.ask }); assertEquals("long enough", d.password)

        // Back by hand, everything is asked again.
        d.rename()
        d.next()
        assertEquals(Ask.Password, d.ask)
    }

    @Test fun aWrongRecoveryKeyLeadsBackToItAndIsSentAgainFromThere() {
        refuses = 401 to "recovery_invalid"
        val d = gate()
        d.turn(Form.Reset)
        fill(d)
        repeat(4) { d.next() }
        sent(d)
        assertEquals(Ask.Key, d.ask); assertEquals("That username and recovery key don't match.", d.trouble)
        d.pasteKey("AAAAA-BBBBB-CCCCC-EEEEE")
        d.next()
        assertTrue(d.busy); assertEquals(Ask.Key, d.ask)
        sent(d)
        assertEquals(Ask.Key, d.ask); assertTrue(d.trouble != null)
    }

    @Test fun aRefusalAboutNoOneAnswerIsSaidWhereItWasSent() {
        refuses = 401 to "bad_credentials"
        val d = gate()
        fill(d)
        d.next()
        d.next()
        sent(d)
        assertEquals(Ask.Password, d.ask); assertEquals("That username and password don't match. Check both and try again.", d.trouble)

        refuses = 429 to "rate_limited"
        val made = gate(known = false)
        fill(made)
        repeat(4) { made.next() }
        sent(made)
        assertEquals(Ask.Agree, made.ask); assertEquals("Too many attempts in a row. Wait a minute, then try again.", made.trouble)
    }

    @Test fun anEndedSignInAsksOnlyForThePassword() {
        val d = gate(last = "sam")
        assertEquals(Place(Form.SignIn, Ask.Password), d.place); assertEquals(d.start, d.place); assertEquals("sam", d.name)
        d.back()
        assertEquals(Ask.Name, d.ask); assertFalse(d.canGoBack)
    }

    @Test fun aNewAccountForgetsWhatWasTypedAndHasItsKeyShown() {
        val d = gate(known = false)
        fill(d)
        repeat(4) { d.next() }
        sent(d)
        assertEquals("AAAAA-BBBBB-CCCCC-DDDDD", model.accountEdits.recovery)
        assertEquals(listOf("", "", ""), listOf(d.password, d.again, d.key)); assertNull(d.trouble)
    }

    @Test fun oneThatWasNotAskedStaysWhereItIs() {
        val d = GateDesk(true) { _, answer -> answer(GateAnswer.Ignored) }
        fill(d)
        d.next()
        d.next()
        assertFalse(d.busy); assertEquals(Ask.Password, d.ask); assertNull(d.trouble); assertEquals("long enough", d.password)
    }

    @Test fun theKeyIsPutIntoItsBlocksWhileItGrows() {
        val d = gate()
        d.typeKey("abcdef")
        assertEquals("ABCDE-F", d.key)
        d.typeKey("ABCDE-")
        assertEquals("a letter taken off leaves the rest alone", "ABCDE-", d.key)
        d.pasteKey(" aaaaa bbbbb ccccc ddddd extra")
        assertEquals("AAAAA-BBBBB-CCCCC-DDDDD", d.key); assertEquals("AAAAABBBBBCCCCCDDDDD", d.keyLetters)
    }
}
