package app.harbor.tv

import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import androidx.activity.compose.setContent
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.core.view.children
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/*
 * Where the remote is while a source is added from a title that has none. No account is signed in and
 * every answer is made here: run it where the app has none (a test build with an id of its own).
 */
@RunWith(AndroidJUnit4::class)
class SourceOfferTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val kept = Net.client
    private lateinit var activity: MainActivity
    private lateinit var model: AppModel
    @Volatile private var directory = true

    private fun addon(i: Int) = """{"id":"a.$i","name":"Addon $i","resources":["stream"],"types":["movie"],"behaviorHints":{"configurable":${i == 1}}}"""

    private fun answer(url: String): String? = when {
        !directory -> null
        "addon_catalog" in url -> """{"addons":[""" + (1..9).joinToString(",") { """{"transportUrl":"https://c$it.example/manifest.json","transportName":"http","manifest":${addon(it)}}""" } + "]}"
        "stremio-addons" in url -> """{"addons":[${(1..9).joinToString(",") { """{"uuid":"$it","slug":"a-$it","stars":${20 - it},"manifestUrl":"https://a$it.example/manifest.json","categories":[],"manifest":${addon(it)}}""" }}],"pagination":{"hasNextPage":false}}"""
        else -> null
    }

    @Before fun open() {
        instrumentation.targetContext.getSharedPreferences("addon-directory", 0).edit().clear().commit()
        Net.client = OkHttpClient.Builder().addInterceptor { c ->
            val said = answer(c.request().url.toString())
            Response.Builder().request(c.request()).protocol(Protocol.HTTP_1_1).code(if (said == null) 503 else 200).message("")
                .body((said ?: "").toResponseBody("application/json".toMediaType())).build()
        }.build()
        activity = instrumentation.startActivitySync(
            android.content.Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as MainActivity
        instrumentation.runOnMainSync {
            model = ViewModelProvider(activity)[AppModel::class.java]
            model.introShowing = false
            model.introArrived = true
            model.stack.clear()
            model.stack.add(Screen.Home)
        }
    }

    private fun show() = instrumentation.runOnMainSync {
        model.stack.add(Screen.Detail("movie", "tt1", "A film", null))
        activity.setContent {
            androidx.activity.compose.BackHandler { model.back() }
            HarborTheme {
                when (val s = model.screen) {
                    is Screen.AddSource -> AddSourceScreen(model, s)
                    is Screen.Detail -> SourceOffer(model)
                    else -> BrowseScreen(model)
                }
            }
        }
    }

    @After fun close() {
        instrumentation.runOnMainSync { activity.finish() }
        Net.client = kept
    }

    private fun press(code: Int) {
        val now = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            instrumentation.uiAutomation.injectInputEvent(KeyEvent(now, SystemClock.uptimeMillis(), action, code, 0, 0, -1, 0, 0, InputDevice.SOURCE_DPAD), false)
        }
        SystemClock.sleep(400)
    }

    /** What the focus is on, by all its words. */
    private fun focus(): String {
        fun root(v: View): RootForTest? = v as? RootForTest ?: (v as? ViewGroup)?.children?.firstNotNullOfOrNull(::root)
        fun words(n: SemanticsNode): String = n.config.let { c ->
            c.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text } ?: c.getOrNull(SemanticsProperties.EditableText)?.let { "a field" }
        }.orEmpty()
        var found = "nothing"
        instrumentation.runOnMainSync {
            root(activity.window.decorView)?.semanticsOwner?.getAllSemanticsNodes(mergingEnabled = true)
                ?.firstOrNull { it.config.getOrNull(SemanticsProperties.Focused) == true }?.let { found = words(it) }
        }
        return found
    }

    private fun until(what: String, ms: Long = 6_000, ok: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + ms
        while (!ok()) {
            assertTrue("$what: the remote is on “${focus()}”, ${model.screen} open", SystemClock.uptimeMillis() < end)
            SystemClock.sleep(50)
        }
    }

    @Test fun theFirstAddonTakesTheRemoteAndGetsItBack() {
        show()
        until("the first addon") { "Addon 1" in focus() }
        repeat(5) { press(KeyEvent.KEYCODE_DPAD_DOWN) }
        assertTrue(focus(), "Addon 6" in focus())
        press(KeyEvent.KEYCODE_DPAD_DOWN)
        assertTrue(focus(), "aste an addon" in focus())
        press(KeyEvent.KEYCODE_DPAD_DOWN)
        assertTrue(focus(), "Browse" in focus())
        repeat(7) { press(KeyEvent.KEYCODE_DPAD_UP) }
        press(KeyEvent.KEYCODE_DPAD_CENTER)
        until("its options") { model.screen is Screen.AddSource && focus().let { "nothing" !in it && "Addon" !in it } }
        val on = focus()
        SystemClock.sleep(1_000)
        assertEquals("stays there", on, focus())
        press(KeyEvent.KEYCODE_BACK)
        until("the sheet again") { model.screen is Screen.Detail && "Addon 1" in focus() }
    }

    @Test fun withoutTheDirectoryTheLinkIsThere() {
        directory = false
        show()
        until("the link") { "aste an addon" in focus() }
        press(KeyEvent.KEYCODE_DPAD_DOWN)
        assertTrue(focus(), "Browse" in focus())
    }

    @Test fun browsingLandsInTheCatalogue() {
        for (known in listOf(false, true)) {
            show()
            until("the sheet") { "Addon 1" in focus() }
            repeat(7) { press(KeyEvent.KEYCODE_DPAD_DOWN) }
            press(KeyEvent.KEYCODE_DPAD_CENTER)
            until("the catalogue, read before: $known") { model.place == Place.Settings && "Addon 1" in focus() }
            SystemClock.sleep(1_000)
            assertTrue(focus(), "Addon 1" in focus())
            press(KeyEvent.KEYCODE_BACK)
            until("the page it was opened from") { "Stremio's catalogue" in focus() }
        }
    }
}
