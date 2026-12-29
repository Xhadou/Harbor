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
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/*
 * Going back and forth between the sidebar and the pages with real key presses, at the speed a
 * remote sends them. The pages are filled here and no account is signed in: run it where the app
 * has none (a test build with an id of its own).
 */
@RunWith(AndroidJUnit4::class)
class SidebarTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var activity: MainActivity
    private lateinit var model: AppModel

    private fun films(row: String, n: Int) = Row(row, List(n) { Meta(id = "$row-$it", type = "movie", name = "$row $it") })

    @Before fun open() {
        activity = instrumentation.startActivitySync(
            android.content.Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as MainActivity
        instrumentation.runOnMainSync {
            model = ViewModelProvider(activity)[AppModel::class.java]
            model.introShowing = false
            model.introArrived = true
            model.rows = listOf(films("Popular", 12), films("Drama", 12), films("Crime", 12))
            activity.setContent { HarborTheme { BrowseScreen(model) } }
        }
        until("Home takes the focus") { place() == "page" }
    }

    @After fun close() = instrumentation.runOnMainSync { activity.finish() }

    /** Search's results as a search leaves them. */
    private fun found(vararg rows: Row) = instrumentation.runOnMainSync { model.search.results = Found(rows.toList()) }

    private fun press(code: Int, thenMs: Long = 220) {
        val now = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            instrumentation.uiAutomation.injectInputEvent(KeyEvent(now, SystemClock.uptimeMillis(), action, code, 0, 0, -1, 0, 0, InputDevice.SOURCE_DPAD), false)
        }
        SystemClock.sleep(thenMs)
    }

    /** The element that has the focus, asked of Compose itself: the accessibility tree lags behind it. */
    private fun focus(): SemanticsNode? {
        fun root(v: View): RootForTest? = v as? RootForTest ?: (v as? ViewGroup)?.children?.firstNotNullOfOrNull(::root)
        var found: SemanticsNode? = null
        instrumentation.runOnMainSync {
            found = root(activity.window.decorView)?.semanticsOwner?.getAllSemanticsNodes(mergingEnabled = true)?.firstOrNull { it.config.getOrNull(SemanticsProperties.Focused) == true }
        }
        return found
    }
    private fun words(n: SemanticsNode?): String =
        n?.config?.let { c -> c.getOrNull(SemanticsProperties.Text)?.firstOrNull()?.text ?: c.getOrNull(SemanticsProperties.ContentDescription)?.firstOrNull() }.orEmpty()

    /** Where the remote is: "rail", "page", or "nowhere". */
    private fun place(): String = focus()?.let { if (it.positionInRoot.x <= 0f) "rail" else "page" } ?: "nowhere"

    private fun until(what: String, ms: Long = 4_000, ok: () -> Boolean) {
        val end = SystemClock.uptimeMillis() + ms
        while (!ok()) {
            assertTrue("$what: the remote is in ${place()} on “${words(focus())}”, ${model.place} open", SystemClock.uptimeMillis() < end)
            SystemClock.sleep(50)
        }
    }

    /** Left until the sidebar opens, then to `to` and OK. */
    private fun go(to: Place) {
        repeat(12) { if (place() != "rail") press(KeyEvent.KEYCODE_DPAD_LEFT) }
        until("Left opens the sidebar") { place() == "rail" }
        val order = listOf(Place.Search, Place.Home, Place.Movies, Place.Shows, Place.Discover, Place.Anime, Place.Library, Place.Settings)
        val by = order.indexOf(to) - order.indexOf(model.place)
        repeat(kotlin.math.abs(by)) { press(if (by > 0) KeyEvent.KEYCODE_DPAD_DOWN else KeyEvent.KEYCODE_DPAD_UP) }
        press(KeyEvent.KEYCODE_DPAD_CENTER)
        until("$to opens") { model.place == to }
    }

    @Test fun searchTakesTheRemoteAgainAfterAResultFarDown() {
        found(films("Films", 40))
        go(Place.Search)
        until("Search takes the focus") { place() == "page" }
        repeat(6) { press(KeyEvent.KEYCODE_DPAD_RIGHT) }
        repeat(6) { press(KeyEvent.KEYCODE_DPAD_DOWN) }
        val left = words(focus())
        assertTrue("on a result: “$left”", left.startsWith("Films "))
        go(Place.Home)
        until("Home takes the focus") { place() == "page" }
        go(Place.Search)
        until("Search takes the focus again") { place() == "page" }
    }

    @Test fun theSidebarStaysOpenWhenLeftComesRightAfterRight() {
        press(KeyEvent.KEYCODE_DPAD_LEFT, 600)
        val shut = (0 until 30).filter { i ->
            if (place() != "rail") press(KeyEvent.KEYCODE_DPAD_LEFT, 600)
            press(KeyEvent.KEYCODE_DPAD_RIGHT, 16L + i * 5)
            press(KeyEvent.KEYCODE_DPAD_LEFT, 600)
            place() != "rail"
        }
        assertEquals("gaps (ms) after which the sidebar shut itself", emptyList<Long>(), shut.map { 16L + it * 5 })
    }

    @Test fun everyPlaceTakesTheRemoteHoweverFastTheyArePicked() {
        found(films("Films", 40))
        val walk = listOf(Place.Search, Place.Home, Place.Search, Place.Settings, Place.Search, Place.Home, Place.Settings, Place.Search)
        walk.forEach { p ->
            go(p)
            until("$p takes the focus") { place() == "page" }
        }
    }

    @Test fun whatAGenreFindsTakesTheRemoteAndTheSidebarStaysShut() {
        go(Place.Search)
        until("Search takes the focus") { place() == "page" }
        repeat(6) { press(KeyEvent.KEYCODE_DPAD_RIGHT) }
        assertEquals("Action", words(focus()))
        press(KeyEvent.KEYCODE_DPAD_CENTER, 0)
        // Whatever Cinemeta answers, or without a network nothing: the remote stays in the page.
        until("the search ends", 30_000) { model.search.results != null && !model.search.loading }
        until("the page has the focus after the genre") { place() == "page" && words(focus()) != "Action" }
        found(films("Drama", 40))
        SystemClock.sleep(600)
        assertEquals("page", place())
    }

    @Test fun aCardThatGoesAwayDoesNotOpenTheSidebar() {
        press(KeyEvent.KEYCODE_DPAD_RIGHT)
        assertEquals("Popular 1", words(focus()))
        instrumentation.runOnMainSync { model.rows = listOf(films("Comedy", 12), films("Drama", 12)) }
        SystemClock.sleep(900)
        assertEquals("page", place())
        // And a press right after goes on from there.
        press(KeyEvent.KEYCODE_DPAD_RIGHT, 400)
        assertEquals("page", place())
    }

    @Test fun backOpensTheSidebarAndGoesHome() {
        go(Place.Settings)
        until("Settings takes the focus") { place() == "page" }
        repeat(4) { if (place() == "page") press(KeyEvent.KEYCODE_BACK, 400) }
        assertEquals("rail" to Place.Settings, place() to model.place)
        press(KeyEvent.KEYCODE_BACK, 500)
        until("Back on the sidebar goes Home") { place() == "rail" && model.place == Place.Home }
        press(KeyEvent.KEYCODE_DPAD_RIGHT)
        until("Right goes back into the page") { place() == "page" }
    }

    @Test fun aPageThatFillsLateLeavesTheRemoteWhereItWent() {
        go(Place.Library)
        SystemClock.sleep(300)
        assertEquals("nothing to land on in an empty library", "rail", place())
        press(KeyEvent.KEYCODE_DPAD_UP)
        val at = words(focus())
        instrumentation.runOnMainSync { put("saved", films("Saved", 20).items) }
        SystemClock.sleep(700)
        assertEquals("rail" to at, place() to words(focus()))
    }

    /** A page that couldn't load, then did, as the model leaves them: nothing of its own comes in between. */
    private fun movies(note: String?, vararg rows: Row) = instrumentation.runOnMainSync {
        put("placeRows", mapOf(Place.Movies to rows.toList()))
        put("placeNote", if (note == null) emptyMap() else mapOf(Place.Movies to note))
    }

    private fun put(name: String, value: Any) {
        val field = AppModel::class.java.getDeclaredField("$name\$delegate").apply { isAccessible = true }
        @Suppress("UNCHECKED_CAST")
        (field.get(model) as androidx.compose.runtime.MutableState<Any>).value = value
    }

    /** What the page asks for by itself is there, or has failed. */
    private fun settled() {
        var before = -1
        until("Movies has loaded", 40_000) {
            val now = model.placeRows[Place.Movies].orEmpty().size
            (now == before && (now > 0 || model.placeNote[Place.Movies] != null)).also { before = now; SystemClock.sleep(2_500) }
        }
    }

    @Test fun aPageThatCouldNotLoadTakesTheRemoteAndSoDoWhatComesInstead() {
        go(Place.Movies)
        settled()
        movies("Couldn't load the titles.")
        until("Try again has the focus") { place() == "page" && words(focus()) == "Try again" }
        movies(null, films("Late", 12), films("Later", 12))
        until("a card takes over from Try again") { place() == "page" && words(focus()) != "Try again" }
        SystemClock.sleep(600)
        assertEquals("page", place())
    }

    @Test fun aNoteOrTitlesThatComeLateDoNotCloseTheSidebar() {
        go(Place.Movies)
        settled()
        repeat(12) { if (place() != "rail") press(KeyEvent.KEYCODE_DPAD_LEFT) }
        assertEquals("rail", place())
        movies("Couldn't load the titles.")
        SystemClock.sleep(900)
        assertEquals("with a note", "rail", place())
        movies(null, films("Late", 12))
        SystemClock.sleep(900)
        assertEquals("with titles", "rail", place())
    }
}
