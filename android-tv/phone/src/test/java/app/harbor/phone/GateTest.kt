package app.harbor.phone

import app.harbor.phone.pages.start.Gate
import app.harbor.phone.pages.start.KeyBlocks
import app.harbor.phone.pages.start.Steps
import app.harbor.tv.AppHost
import app.harbor.tv.AppModel
import app.harbor.tv.GateDesk.Ask
import app.harbor.tv.GateDesk.Form
import app.harbor.tv.GateDesk.Place
import app.harbor.tv.LibItem
import app.harbor.tv.Net
import app.harbor.tv.ReleaseChannel
import app.harbor.tv.Screen
import app.harbor.tv.SecretStore
import android.app.Application
import androidx.compose.ui.text.AnnotatedString
import androidx.lifecycle.viewModelScope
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

/** The phone's sign-in page around the desk both apps share (GateDeskTest), and how one step gives way to the next. */
@OptIn(ExperimentalCoroutinesApi::class)
class GateTest {
    private class Host : AppHost {
        override val appName = "Harbor Test"
        override val deviceName = "Test"
        override val thisDevice = "this device"
        override val releases: ReleaseChannel? = null
        override val hasIntro = false
        override val storage = SecretStore { MemoryNotes() }
        override fun publishContinue(items: List<LibItem>) {}
    }

    private val real = Net.client
    private lateinit var app: AppModel
    private var refuses: String? = null

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val (code, body) = when {
                !chain.request().url.encodedPath.startsWith("/identity/api/") -> 404 to "{}"
                refuses != null -> 409 to """{"error":"$refuses"}"""
                else -> 200 to """{"token":"t","refresh":"r","user":{"id":"u1","username":"sam"},"recoveryCode":"AAAAA-BBBBB-CCCCC-DDDDD"}"""
            }
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(code).message("").body(body.toResponseBody("application/json".toMediaType())).build()
        }.build()
        app = AppModel(Application(), Host())
    }

    @After fun end() {
        runBlocking { app.viewModelScope.coroutineContext.job.cancelAndJoin() }
        Dispatchers.resetMain()
        Net.client = real
    }

    @Test fun `a new account's key is kept till it is said to be saved`() = runBlocking {
        var kept = 0
        val gate = Gate(app, known = false) { kept++ }
        val desk = gate.desk
        assertEquals(Place(Form.Create, Ask.Name), desk.place); assertFalse(gate.ended)
        desk.username = "sam"; desk.password = "long enough"; desk.again = "long enough"

        refuses = "username_taken"
        repeat(4) { desk.next() }
        withTimeout(120_000) { while (desk.busy) delay(5) }
        assertEquals(Ask.Name, desk.ask); assertEquals("That username is already taken. Try a different one.", desk.trouble)
        // Said by the desk, and by nobody else later.
        assertNull(app.accountEdits.note); assertNull(app.error); assertNull(gate.code)

        refuses = null
        desk.next(); desk.next()
        withTimeout(120_000) { while (desk.busy) delay(5) }
        assertEquals("AAAAA-BBBBB-CCCCC-DDDDD", gate.code); assertEquals(listOf(Screen.HarborLogin), app.stack.toList()); assertEquals(0, kept)
        gate.proceed()
        assertEquals(1, kept); assertNull(gate.code); assertEquals(listOf(Screen.Who), app.stack.toList())
    }

    @Test fun `a key's dashes are only drawn, and the caret finds its letter on either side of them`() {
        val drawn = KeyBlocks(5).filter(AnnotatedString("haxrbrtuvwx"))
        assertEquals("HAXRB-RTUVW-X", drawn.text.text)
        val map = drawn.offsetMapping
        assertEquals(listOf(0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 13), (0..11).map(map::originalToTransformed))
        assertEquals((0..11).toList(), (0..11).map { map.transformedToOriginal(map.originalToTransformed(it)) })
        assertEquals(listOf(5, 5, 6), (5..7).map(map::transformedToOriginal))
        // Not a dash before there is a letter for the next block.
        assertEquals(listOf("", "HAXRB"), listOf("", "HAXRB").map { KeyBlocks(5).filter(AnnotatedString(it)).text.text })
    }

    @Test fun `a step leaves to the side it was read from, and turns round where it is`() {
        val steps = Steps("name", 0)
        assertFalse(steps.moved)
        steps.turn("password", 1)
        fun at() = steps.up.associate { it.page to it.at }
        assertEquals(mapOf<Any, Float>("name" to -1f, "password" to 0f), at()); assertEquals(1f, steps.up.last().from); assertTrue(steps.moved)
        // Back before it was through: the same one comes back, no second one.
        steps.turn("name", 0)
        assertEquals(mapOf<Any, Float>("name" to 0f, "password" to 1f), at())
        steps.turn("name", 0)
        steps.settle()
        assertEquals(mapOf<Any, Float>("name" to 0f), at())
        // A way back to one that is long gone comes from the other side.
        steps.turn("key", 3); steps.settle(); steps.turn("password", 1)
        assertEquals(-1f, steps.up.last().from); assertEquals(1f, at()["key"])
    }
}
