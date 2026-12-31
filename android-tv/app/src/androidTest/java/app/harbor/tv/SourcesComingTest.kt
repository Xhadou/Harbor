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
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/*
 * A title's sources while addons are still asked: what is listed, where the remote is, and what starts by
 * itself. The addons answer when the test says so. No account is signed in: run it where the app has none
 * (a test build with an id of its own).
 */
@RunWith(AndroidJUnit4::class)
class SourcesComingTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val kept = Net.client
    private lateinit var activity: MainActivity
    private lateinit var model: AppModel

    private val gates = ConcurrentHashMap<String, CountDownLatch>()
    private fun gate(addon: String) = gates.getOrPut(addon) { CountDownLatch(1) }
    private fun answers(addon: String) = gate(addon).countDown()

    /** What each addon has: name to how many, all of one kind. */
    private fun sources(addon: String): String {
        val (kind, n) = when (addon) { "plain" -> "720p x264" to 12; "better" -> "1080p x264" to 3; "between" -> "1080p x264" to 2; "small" -> "480p x264" to 2; else -> "720p x264" to 0 }
        return """{"streams":[${List(n) { """{"name":"$addon $kind","title":"$addon file $it","url":"https://x.example/$addon/$it"}""" }.joinToString(",")}]}"""
    }

    @Before fun open() {
        Net.client = OkHttpClient.Builder().addInterceptor { c ->
            val url = c.request().url
            val addon = url.host.takeIf { it.endsWith(".addon.example") }?.substringBefore('.')
            if (addon != null) gate(addon).await(40, TimeUnit.SECONDS)
            Response.Builder().request(c.request()).protocol(Protocol.HTTP_1_1).code(if (addon == null) 503 else 200).message("")
                .body((addon?.let(::sources) ?: "").toResponseBody("application/json".toMediaType())).build()
        }.build()
        activity = instrumentation.startActivitySync(
            android.content.Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as MainActivity
        instrumentation.runOnMainSync {
            model = ViewModelProvider(activity)[AppModel::class.java]
            model.introShowing = false
            model.introArrived = true
            val addons = listOf("small", "plain", "better", "between", "dead").map { Addon("https://$it.addon.example", it, listOf(Addon.Resource("stream", null, null))) }
            AppModel::class.java.getDeclaredMethod("setAddons", List::class.java).apply { isAccessible = true }.invoke(model, addons)
            model.stack.clear()
            model.stack.add(Screen.Home)
            model.stack.add(Screen.Detail("movie", "tt1", "A film", null))
            model.meta = Meta(id = "tt1", type = "movie", name = "A film")
            activity.setContent { HarborTheme { (model.screen as? Screen.Detail)?.let { DetailScreen(model, it) } } }
        }
        SystemClock.sleep(1_200)
    }

    @After fun close() {
        gates.values.forEach { it.countDown() }
        instrumentation.runOnMainSync { activity.finish() }
        Net.client = kept
    }

    private fun press(code: Int) {
        val now = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            instrumentation.uiAutomation.injectInputEvent(KeyEvent(now, SystemClock.uptimeMillis(), action, code, 0, 0, -1, 0, 0, InputDevice.SOURCE_DPAD), false)
        }
        SystemClock.sleep(450)
    }

    private fun <T> onScreen(read: (List<SemanticsNode>) -> T): T {
        fun root(v: View): RootForTest? = v as? RootForTest ?: (v as? ViewGroup)?.children?.firstNotNullOfOrNull(::root)
        var out: T? = null
        instrumentation.runOnMainSync { out = read(root(activity.window.decorView)?.semanticsOwner?.getAllSemanticsNodes(mergingEnabled = true).orEmpty()) }
        @Suppress("UNCHECKED_CAST") return out as T
    }
    private fun words(n: SemanticsNode) = n.config.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text }.orEmpty()
    /** The row with the focus: its words, and how far down the screen it is. */
    private fun focus(): Pair<String, Float> =
        onScreen { all -> all.firstOrNull { it.config.getOrNull(SemanticsProperties.Focused) == true }?.let { words(it) to it.positionInRoot.y } ?: ("nothing" to -1f) }

    private fun until(what: String, ms: Long = 6_000, ok: () -> Boolean): Long {
        val begun = SystemClock.uptimeMillis()
        while (!ok()) {
            assertTrue("$what: the remote is on “${focus()}”, ${model.streams?.size} sources", SystemClock.uptimeMillis() < begun + ms)
            SystemClock.sleep(30)
        }
        return SystemClock.uptimeMillis() - begun
    }

    private fun load() = instrumentation.runOnMainSync { model.loadStreams("movie", "tt1") }

    @Test fun theBestSoFarHasTheRemoteUntilItIsUsed() {
        load()
        answers("plain")
        until("the first answer") { "plain file 0" in focus().first && "BEST" in focus().first }
        val top = focus().second
        answers("better")
        until("a better one takes the top, and the remote") { "better file 0" in focus().first && "BEST" in focus().first }
        SystemClock.sleep(700)
        assertEquals("at the top", top, focus().second, 2f)
        assertTrue("still asking", model.streamsComing)
        answers("small"); answers("between"); answers("dead")
        until("all have answered") { !model.streamsComing }
        SystemClock.sleep(500)
        assertTrue(focus().first, "better file 0" in focus().first)
        assertEquals(19, model.streams!!.size)
    }

    @Test fun theRowChosenStaysWhereItIsAsOthersComeIn() {
        load()
        answers("plain")
        until("the first answer") { "plain file 0" in focus().first }
        for (down in listOf(1, 4)) {
            repeat(down) { press(KeyEvent.KEYCODE_DPAD_DOWN) }
            SystemClock.sleep(500)
            val (row, y) = focus()
            assertTrue(row, "plain file" in row)
            val before = model.streams!!.size
            answers(if (down == 1) "better" else "small")
            until("more come in") { model.streams!!.size > before }
            repeat(12) {
                SystemClock.sleep(60)
                assertEquals("the same row", row, focus().first)
                assertEquals("at the same height, $it", y, focus().second, 2f)
            }
        }
        // It goes on from there as from any row.
        press(KeyEvent.KEYCODE_DPAD_DOWN)
        assertTrue(focus().first, "plain file 6" in focus().first)
        repeat(10) { press(KeyEvent.KEYCODE_DPAD_UP) }
        assertTrue("up to the best: ${focus().first}", "better file 0" in focus().first && "BEST" in focus().first)
    }

    @Test fun othersComeInBetweenTheTopAndTheRowChosen() {
        load()
        answers("better"); answers("plain")
        until("two answers") { model.streams?.size == 15 && "better file 0" in focus().first }
        SystemClock.sleep(500)
        repeat(4) { press(KeyEvent.KEYCODE_DPAD_DOWN) }
        SystemClock.sleep(500)
        val (row, y) = focus()
        assertTrue(row, "plain file 1" in row)
        assertTrue("a better one is still on screen", onScreen { all -> all.any { "better file 2" in words(it) } })
        answers("between")
        until("more come in") { model.streams!!.size == 17 }
        repeat(12) {
            SystemClock.sleep(60)
            assertEquals("the same row", row, focus().first)
            assertEquals("at the same height, $it", y, focus().second, 2f)
        }
        press(KeyEvent.KEYCODE_DPAD_UP)
        press(KeyEvent.KEYCODE_DPAD_UP)
        assertTrue(focus().first, "between file 1" in focus().first)
    }

    @Test fun theSourceOfLastTimeStartsWhileADeadAddonIsAsked() {
        instrumentation.runOnMainSync {
            model.rememberSource(Screen.Play("https://x.example/plain/3", "A film", "movie", model.playIdOf(model.screen as Screen.Detail, "tt1"), "A film", null, "tt1", "plain", null))
            model.play("movie", "tt1", carryOn = true)
        }
        answers("better")
        SystemClock.sleep(1_000)
        assertTrue("its addon is waited for", model.resuming != null)
        answers("plain")
        val ms = until("it starts") { model.screen is Screen.Play }
        assertEquals("https://x.example/plain/3", (model.screen as Screen.Play).url)
        assertTrue("after $ms ms", ms < 1_000)
        until("the player has the list") { model.streams?.size == 15 }
        answers("small")
        until("and what comes later") { model.streams?.size == 17 && model.streamsComing }
    }

    @Test fun backStopsTheSearch() {
        load()
        answers("plain")
        until("the first answer") { "plain file 0" in focus().first }
        press(KeyEvent.KEYCODE_BACK)
        until("the sheet goes") { model.streamsFor == null }
        answers("better")
        SystemClock.sleep(800)
        assertEquals(null, model.streams)
    }
}
