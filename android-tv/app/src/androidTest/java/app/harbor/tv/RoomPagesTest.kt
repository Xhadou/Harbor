package app.harbor.tv

import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.view.children
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import java.io.File
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/*
 * Storage and Data usage with real key presses: where the remote is after each, what goes and what
 * stays, and that a child gets to neither. Nothing is asked of anybody. Run it where the app has no
 * account (a test build with an id of its own): it clears that app's caches and its count.
 */
@RunWith(AndroidJUnit4::class)
class RoomPagesTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var activity: MainActivity
    private lateinit var model: AppModel
    private val app get() = activity.application as TvApp
    private val nav get() = model.settingsNav

    @Before fun open() {
        activity = instrumentation.startActivitySync(
            android.content.Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as MainActivity
        File(activity.cacheDir, "image_cache").mkdirs()
        File(activity.cacheDir, "left.tmp").writeBytes(ByteArray(3_000_000))
        activity.getSharedPreferences("addon-directory", 0).edit().putString("/pages", "x".repeat(200_000)).commit()
        activity.getSharedPreferences("harbor", 0).edit().putString("test.kept", "yes").commit()
        instrumentation.runOnMainSync {
            model = ViewModelProvider(activity)[AppModel::class.java]
            model.introShowing = false
            model.introArrived = true
            model.active = me
            UsageView.period = UsageBook.Period.month
            app.usage.reset()
            activity.setContent { HarborTheme { BrowseScreen(model) } }
        }
    }

    private val me = TvProfile("me", "Sam", null, "#5a8dee", isPrimary = true)

    @After fun close() = instrumentation.runOnMainSync { activity.finish() }

    private fun played(n: Int, profile: String = "me") = instrumentation.runOnMainSync {
        repeat(n) { i ->
            Meter.shared.add(Meter.Label(UsageBook.Kind.film, Meter.Use("$profile$i", "$profile film $i", null, profile, "1080p")), received = 2_000_000_000L - i * 10_000_000L, seconds = 3_600.0, mobile = false)
        }
        app.usage.look()
    }

    /** Settings first, then the page in it: the remote follows a page that is opened, not one that was. */
    private fun goTo(vararg path: SettingsStep) {
        instrumentation.runOnMainSync { nav.choose(SettingsTopic.ThisTv); model.go(Place.Settings) }
        until("Settings takes the remote") { at() == "This TV" }
        instrumentation.runOnMainSync { if (path.isEmpty()) nav.enter() else path.forEach { nav.open(it, from = it.key) } }
    }
    private val storage = SettingsStep("storage", "Storage")
    private val usage = SettingsStep("usage", "Data usage")

    private fun press(code: Int, thenMs: Long = 260) {
        val now = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            instrumentation.uiAutomation.injectInputEvent(KeyEvent(now, SystemClock.uptimeMillis(), action, code, 0, 0, -1, 0, 0, InputDevice.SOURCE_DPAD), false)
        }
        SystemClock.sleep(thenMs)
    }
    private fun down() = press(KeyEvent.KEYCODE_DPAD_DOWN)
    private fun up() = press(KeyEvent.KEYCODE_DPAD_UP)
    private fun left() = press(KeyEvent.KEYCODE_DPAD_LEFT)
    private fun right() = press(KeyEvent.KEYCODE_DPAD_RIGHT)
    private fun ok() = press(KeyEvent.KEYCODE_DPAD_CENTER)

    private fun nodes(): List<SemanticsNode> {
        fun root(v: View): RootForTest? = v as? RootForTest ?: (v as? ViewGroup)?.children?.firstNotNullOfOrNull(::root)
        var all = emptyList<SemanticsNode>()
        instrumentation.runOnMainSync { all = root(activity.window.decorView)?.semanticsOwner?.getAllSemanticsNodes(mergingEnabled = true).orEmpty() }
        return all
    }
    private fun words(n: SemanticsNode?): String = n?.config?.let { c -> c.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text } ?: c.getOrNull(SemanticsProperties.ContentDescription)?.firstOrNull() }.orEmpty()
    private fun focus() = nodes().firstOrNull { it.config.getOrNull(SemanticsProperties.Focused) == true }
    private fun at() = words(focus())
    private fun seen() = nodes().map(::words)

    private fun until(what: String, ms: Long = 5_000, ok: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + ms
        while (!ok()) {
            assertTrue("$what: the remote is on “${at()}”, page ${nav.pageId()}", SystemClock.uptimeMillis() < end)
            SystemClock.sleep(50)
        }
    }

    @Test fun storageIsWalkedTickedAndClearedWithoutLosingTheRemote() {
        goTo(storage)
        until("the first part has the remote") { at().startsWith("Pictures") }
        up()
        assertTrue("Up ends at the first control: ${at()}", at().startsWith("Pictures"))
        down(); assertTrue(at(), at().startsWith("Lists and pages"))
        down(); assertTrue(at(), at().startsWith("Temporary files"))
        until("it is measured") { at().contains("MB") }
        ok()
        assertEquals(ToggleableState.Off, focus()!!.config.getOrNull(SemanticsProperties.ToggleableState))
        down(); assertTrue(at(), at().startsWith("Clear"))
        down(); assertTrue("Down ends at the last control: ${at()}", at().startsWith("Clear"))
        ok()
        until("said") { seen().any { it == "Cleared" } }
        assertTrue("the remote stays: ${at()}", at().startsWith("Clear"))
        assertTrue("what was not ticked stays", File(activity.cacheDir, "left.tmp").exists())
        assertFalse(activity.getSharedPreferences("addon-directory", 0).contains("/pages"))
        up(); ok(); down(); ok()
        until("temporary files go when they are ticked") { !File(activity.cacheDir, "left.tmp").exists() }
        assertEquals("yes", activity.getSharedPreferences("harbor", 0).getString("test.kept", null))
        press(KeyEvent.KEYCODE_BACK)
        until("Back goes to the row it was opened from") { at().startsWith("Storage") }
    }

    @Test fun usageIsWalkedByPeriodAndByTitle() {
        played(12); played(3, "you")
        goTo()
        until("the topic's page has the remote") { at().startsWith("Look") }
        repeat(4) { if (!at().startsWith("Data usage")) down() }
        ok()
        until("it starts on the time chosen") { at() == "This month" }
        right(); assertEquals("All time", at())
        ok()
        SystemClock.sleep(900)
        assertEquals("choosing keeps the remote", "All time" to UsageBook.Period.all, at() to UsageView.period)
        left(); left(); assertEquals("Today", at())
        ok(); SystemClock.sleep(900)
        down(); assertTrue(at(), at().startsWith("me film 0"))
        assertTrue(at(), at().contains("1080p") && at().contains("an hour"))
        repeat(5) { down() }
        assertTrue(at(), at().startsWith("me film 5"))
        down(); assertTrue(at(), at().startsWith("See all"))
        assertTrue("another profile's titles are nowhere", seen().none { it.contains("you film") })
        ok()
        until("the whole list") { at().startsWith("me film 0") }
        repeat(11) { down() }
        assertTrue(at(), at().startsWith("me film 11"))
        press(KeyEvent.KEYCODE_BACK)
        until("back on See all") { at().startsWith("See all") }
        press(KeyEvent.KEYCODE_BACK)
        until("back on the row") { at().startsWith("Data usage") }
    }

    @Test fun aLongListGrowsUnderTheRemote() {
        played(75)
        goTo(usage, SettingsStep("usage-titles", "What used the most"))
        until("the list has the remote") { at().startsWith("me film 0") }
        repeat(74) { press(KeyEvent.KEYCODE_DPAD_DOWN, 90) }
        until("to its end") { at().startsWith("me film 74") }
    }

    @Test fun fromTheRightAPageOpenedKeepsTheRemoteToo() {
        instrumentation.runOnMainSync {
            activity.setContent { CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) { HarborTheme { BrowseScreen(model) } } }
        }
        played(12)
        goTo(usage)
        until("in") { at() == "Today" }
        repeat(9) { if (!at().startsWith("See all")) down() }
        ok()
        until("the whole list") { at().startsWith("me film 0") && nav.path.lastOrNull()?.key == "usage-titles" }
        press(KeyEvent.KEYCODE_BACK)
        until("back on See all") { at().startsWith("See all") }
    }

    @Test fun resetAsksAndCancelIsFirst() {
        played(2)
        goTo(usage)
        until("in") { at().isNotEmpty() && nav.inPage }
        repeat(6) { if (!at().startsWith("Reset")) down() }
        ok()
        until("Cancel has the remote") { at() == "Cancel" }
        press(KeyEvent.KEYCODE_BACK)
        until("Back changes nothing") { at().startsWith("Reset") }
        assertTrue(app.usage.book.lines.isNotEmpty())
        ok()
        until("asked again") { at() == "Cancel" }
        down(); ok()
        until("the page keeps the remote") { nav.path.lastOrNull()?.key == "usage" && at() == "Today" }
        assertTrue(app.usage.book.titles.isEmpty())
        down()
        assertEquals("nothing below: the remote stays in the page", "Today", at())
        assertTrue(seen().any { it.contains("Nothing counted yet") })
    }

    @Test fun aChildHasNoWayIn() {
        for (step in listOf(storage, usage, SettingsStep("usage-titles", "What used the most"), SettingsStep("usage-reset", "Reset data usage?"))) {
            instrumentation.runOnMainSync { model.active = me }
            goTo(step)
            until("${step.key} is open") { nav.path.lastOrNull() == step && seen().any { it.contains(step.title) } }
            instrumentation.runOnMainSync { model.active = TvProfile("kid", "Mia", null, "#5a8dee", isPrimary = false, kid = true) }
            SystemClock.sleep(1_200)
            fun none(where: String) = seen().let { all -> for (word in listOf("Storage", "Data usage", "What used the most", "Reset", "Clear", "This TV")) assertTrue("${step.key}, $where: $word in $all", all.none { it.contains(word) }) }
            none("as the profile changes")
            instrumentation.runOnMainSync { model.go(Place.Home); nav.goTo(SettingsTopic.ThisTv, step); model.go(Place.Settings) }
            SystemClock.sleep(1_200)
            none("sent there")
            instrumentation.runOnMainSync { model.go(Place.Home) }
        }
    }
}
