package app.harbor.tv

import android.app.Application
import android.content.SharedPreferences
import androidx.compose.ui.text.AnnotatedString
import androidx.lifecycle.viewModelScope
import app.harbor.tv.GateDesk.Ask
import app.harbor.tv.GateDesk.Form
import app.harbor.tv.GateDesk.Place
import java.lang.reflect.Proxy
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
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

/** The TV's sign-in page around the desk both apps share (GateDeskTest): the code first, the questions beside it, and where Back leads. */
@OptIn(ExperimentalCoroutinesApi::class)
class SignInGateTest {
    private val real = Net.client
    private val kept = mutableMapOf<String, Any?>()
    private lateinit var model: AppModel
    /** What the service refuses with; null: it lets in. */
    @Volatile private var refuses: String? = null
    /** Set: the service answers nothing until it is counted down. */
    @Volatile private var holds: CountDownLatch? = null

    private inner class Host : AppHost {
        override val appName = "Harbor Test"
        override val deviceName = "Test"
        override val thisDevice = "this TV"
        override val releases: ReleaseChannel? = null
        override val hasIntro = false
        override val storage = SecretStore { notes(kept) }
        override fun publishContinue(items: List<LibItem>) {}
    }

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val (code, body) = when {
                !chain.request().url.encodedPath.startsWith("/identity/api/") -> 404 to "{}"
                else -> {
                    holds?.await(60, TimeUnit.SECONDS)
                    refuses?.let { 401 to """{"error":"$it"}""" } ?: (200 to """{"token":"t","refresh":"r","user":{"id":"u1","username":"sam"},"recoveryCode":"AAAAA-BBBBB-CCCCC-DDDDD"}""")
                }
            }
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("").body(body.toResponseBody("application/json".toMediaType())).build()
        }.build()
        model = AppModel(Application(), Host())
    }

    @After fun end() {
        holds?.countDown()
        runBlocking { model.viewModelScope.coroutineContext.job.cancelAndJoin() }
        Dispatchers.resetMain()
        Net.client = real
    }

    private fun until(ok: () -> Boolean) = runBlocking { withTimeout(120_000) { while (!ok()) delay(5) } }
    private fun at(form: Form, ask: Ask) = SignInStep.Ask(Place(form, ask))

    @Test fun theCodeIsFirstAndBackFromTheQuestionsLeadsToIt() {
        val gate = SignInGate(model)
        assertEquals(SignInStep.Phone, gate.step); assertTrue(gate.listens); assertFalse("back leaves the app", gate.takesBack)

        gate.type()
        assertEquals(at(Form.SignIn, Ask.Name), gate.step); assertFalse("no phone is listened to while somebody types", gate.listens)
        val depth = gate.depth
        gate.typed { gate.desk.username = "sam" }
        gate.desk.next()
        assertEquals(at(Form.SignIn, Ask.Password), gate.step); assertTrue(gate.depth > depth)
        gate.typed { gate.desk.password = "guess" }

        gate.back()
        assertEquals(at(Form.SignIn, Ask.Name), gate.step); assertTrue(gate.takesBack)
        gate.back()
        assertEquals(SignInStep.Phone, gate.step); assertTrue(gate.listens); assertFalse(gate.takesBack)

        // The name stands, the password doesn't.
        gate.type()
        assertEquals("sam", gate.desk.username); assertEquals("", gate.desk.password)
    }

    @Test fun makingAnAccountIsAWayOnOfItsOwn() {
        val gate = SignInGate(model)
        gate.create()
        assertEquals(at(Form.Create, Ask.Name), gate.step)
        gate.back()
        assertEquals(SignInStep.Phone, gate.step)
        // Asked for from the questions, it leads back to them.
        gate.type()
        gate.desk.turn(Form.Create)
        gate.back()
        assertEquals(at(Form.SignIn, Ask.Name), gate.step)
    }

    @Test fun withoutACodeTheQuestionsAreThereWithNothingBehindThem() {
        val gate = SignInGate(model)
        gate.noCode()
        assertEquals(at(Form.SignIn, Ask.Name), gate.step); assertNull("nobody asked for one", gate.trouble); assertFalse(gate.takesBack)
        gate.back()
        assertEquals(at(Form.SignIn, Ask.Name), gate.step)
        gate.desk.turn(Form.Create)
        assertTrue(gate.takesBack)
        gate.back()

        // Asked for, and none comes: it says so, till somebody types.
        gate.toPhone()
        assertEquals(SignInStep.Phone, gate.step)
        gate.noCode()
        assertEquals("Couldn't get a code for your phone. Check the connection, or sign in here.", gate.trouble); assertFalse(gate.takesBack)
        gate.typed { gate.desk.username = "s" }
        assertNull(gate.trouble)
        // What didn't come while somebody had gone on typing changes nothing.
        gate.noCode()
        assertEquals("s", gate.desk.username); assertNull(gate.trouble)
    }

    @Test fun backInTheAppTheCodeIsTriedAgainUnlessTheQuestionsWereChosen() {
        val gate = SignInGate(model)
        gate.noCode()
        gate.toPhone()
        gate.noCode()
        gate.returned()
        assertEquals(SignInStep.Phone, gate.step); assertNull("what went wrong is gone with it", model.error)

        // A refusal stands on the code's page.
        model.error = "That username and password don't match. Check both and try again."
        gate.returned()
        assertEquals("That username and password don't match. Check both and try again.", model.error)

        gate.type()
        gate.returned()
        assertEquals(at(Form.SignIn, Ask.Name), gate.step)
        gate.toPhone(); gate.noCode()
        gate.desk.turn(Form.Create)
        gate.returned()
        assertEquals("an account is being made", at(Form.Create, Ask.Name), gate.step)
    }

    @Test fun whileAPhoneSignsInNothingElseDoes() {
        val gate = SignInGate(model)
        holds = CountDownLatch(1)
        model.setUpFromPhone(mapOf("kind" to "password", "username" to "sam", "password" to "guess"))
        assertTrue(gate.working); assertFalse(gate.listens)
        gate.type(); gate.create()
        assertEquals("the presses are ignored", SignInStep.Phone, gate.step)

        refuses = "bad_credentials"
        holds!!.countDown()
        until { !model.busy }
        assertEquals(SignInStep.Phone, gate.step); assertTrue("a fresh code", gate.listens)
        assertEquals("That username and password don't match. Check both and try again.", model.error)
        // On to the questions, it is not said there.
        gate.type()
        assertNull(gate.trouble)
    }

    @Test fun whileHarborIsAskedBackLeadsNowhere() {
        val gate = SignInGate(model)
        gate.type()
        gate.desk.username = "sam"; gate.desk.next(); gate.desk.password = "guess"
        holds = CountDownLatch(1); refuses = "bad_credentials"
        gate.desk.next()
        assertTrue(gate.desk.busy); assertTrue(gate.takesBack); assertFalse("it is not the phone that signs in", gate.working)
        gate.back(); gate.toPhone(); gate.returned()
        assertEquals(at(Form.SignIn, Ask.Password), gate.step)
        holds!!.countDown()
        until { !gate.desk.busy }
        assertEquals("That username and password don't match. Check both and try again.", gate.trouble)
        assertNull("the desk says it, and nobody else later", model.error)
    }

    @Test fun anAccountsKeyIsShownBeforeItsProfiles() {
        val gate = SignInGate(model)
        gate.create()
        gate.desk.username = "sam"; gate.desk.password = "long enough"; gate.desk.again = "long enough"
        repeat(4) { gate.desk.next() }
        until { !gate.desk.busy }
        assertEquals(SignInStep.Key("AAAAA-BBBBB-CCCCC-DDDDD"), gate.step); assertTrue(gate.takesBack)
        gate.back()
        assertEquals("leaving would lose it", SignInStep.Key("AAAAA-BBBBB-CCCCC-DDDDD"), gate.step)
        gate.proceed()
        assertEquals(listOf(Screen.Who), model.stack.toList())
    }

    @Test fun signedOutByHarborOnlyThePasswordIsAskedFor() {
        end()
        kept["harborUserId"] = "u1"; kept["harborUser"] = "sam"; kept["harborToken"] = "old"; kept["harborEnded"] = true
        begin()
        val gate = SignInGate(model)
        assertEquals(SignInStep.Phone, gate.step)
        gate.type()
        assertEquals(at(Form.SignIn, Ask.Password), gate.step); assertEquals("sam", gate.desk.name)
        gate.back()
        assertEquals("it may be somebody else's TV by now", at(Form.SignIn, Ask.Name), gate.step)
        gate.back()
        gate.create()
        assertEquals("a new account has a name of its own", "", gate.desk.username)
    }

    @Test fun aKeysDashesAreOnlyDrawn() {
        val drawn = KeyBlocks(5).filter(AnnotatedString("haxrbrtuvwx"))
        assertEquals("HAXRB-RTUVW-X", drawn.text.text)
        assertEquals((0..11).toList(), (0..11).map { drawn.offsetMapping.transformedToOriginal(drawn.offsetMapping.originalToTransformed(it)) })
        // Typed with them, as it is written down.
        val dashed = KeyBlocks(5).filter(AnnotatedString("haxrb-rtuvw-x"))
        assertEquals("HAXRB-RTUVW-X", dashed.text.text)
        assertEquals("the caret stays at the end", 13, dashed.offsetMapping.originalToTransformed(13))
        assertTrue((0..13).map(dashed.offsetMapping::transformedToOriginal).zipWithNext().all { (a, b) -> a <= b })
    }
}

/** Preferences in memory, over `held`. */
private fun notes(held: MutableMap<String, Any?>): SharedPreferences {
    lateinit var editor: SharedPreferences.Editor
    editor = Proxy.newProxyInstance(SharedPreferences::class.java.classLoader, arrayOf(SharedPreferences.Editor::class.java)) { _, m, a ->
        when {
            m.name.startsWith("put") -> { held[a[0] as String] = a[1]; editor }
            m.name == "remove" -> { held.remove(a[0]); editor }
            m.name == "clear" -> { held.clear(); editor }
            m.name == "commit" -> true
            else -> null
        }
    } as SharedPreferences.Editor
    return Proxy.newProxyInstance(SharedPreferences::class.java.classLoader, arrayOf(SharedPreferences::class.java)) { _, m, a ->
        when (m.name) {
            "edit" -> editor
            "getAll" -> held.toMap()
            "contains" -> a[0] in held
            else -> if (m.name.startsWith("get")) held[a[0]] ?: a[1] else null
        }
    } as SharedPreferences
}
