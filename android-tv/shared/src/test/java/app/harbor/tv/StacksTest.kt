package app.harbor.tv

import android.app.Application
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Two tabs, each with its own history, swapped by [AppModel.showStack]. Nothing asked of the network runs: the clock stands still. */
@OptIn(ExperimentalCoroutinesApi::class)
class StacksTest {
    private lateinit var model: AppModel

    @Before fun standStill() {
        Dispatchers.setMain(StandardTestDispatcher())
        model = AppModel(Application(), FakeHost())
    }

    @After fun moveOn() = Dispatchers.resetMain()

    private fun title(id: String) = Screen.Detail("movie", id, "Film $id", null)
    private fun loaded(id: String) = Meta(id = id, type = "movie", name = "Film $id")

    /** Opens a title and has it load, as the page would. */
    private fun open(id: String, page: Meta = loaded(id)): AppModel.Page {
        model.openDetail(title(id))
        val kept = AppModel.Page(page, TitleExtras(emptyList(), emptyList()))
        model.pages[id] = kept
        model.meta = page
        return kept
    }

    private fun swap(to: List<Screen>): List<Screen> = model.stack.toList().also { model.showStack(to) }

    @Test fun eachHistoryBringsItsOwnTitleBack() {
        model.showStack(listOf(Screen.Home))
        val a = open("tt1")
        var other = swap(listOf(Screen.Home))
        assertNull("no title is open there", model.meta)
        assertNull(model.extras)
        val b = open("tmdb:2", loaded("tt2"))
        model.streams = emptyList()
        model.streamsFor = "tt2"

        other = swap(other)
        assertEquals(title("tt1"), model.screen)
        assertSame(a.meta, model.meta)
        assertSame(a.extras, model.extras)
        assertNull("the other title's sources stay behind", model.streams)
        assertNull(model.streamsFor)

        other = swap(other)
        assertEquals(title("tmdb:2"), model.screen)
        assertSame(b.meta, model.meta)
        assertSame(b.extras, model.extras)

        swap(other)
        assertSame(a.meta, model.meta)
    }

    @Test fun backInOneLeavesTheOtherAlone() {
        model.showStack(listOf(Screen.Home))
        val a = open("tt1")
        val b = open("tt2")
        val films = swap(listOf(Screen.Home))
        // Titles opened here don't push the other history's pages out.
        open("tt3")
        open("tt4")
        assertTrue(model.back())
        assertEquals("tt3", model.meta?.id)
        assertTrue(model.back())
        assertFalse("the first screen stays", model.back())
        assertEquals(listOf(Screen.Home, title("tt1"), title("tt2")), films)

        val here = swap(films)
        assertEquals(films, model.stack.toList())
        assertSame(b.meta, model.meta)
        assertTrue(model.back())
        assertSame(a.meta, model.meta)
        assertSame(a.extras, model.extras)
        assertEquals(listOf<Screen>(Screen.Home), here)
    }

    @Test fun aTitleLeftBeforeItLoadedShowsNothingOfAnother() {
        model.showStack(listOf(Screen.Home))
        model.openDetail(title("tt1"))
        val waiting = swap(listOf(Screen.Home))
        open("tt2")
        swap(waiting)
        assertNull(model.meta)
        assertNull(model.extras)
        assertNull(model.titleTrouble)
    }

    @Test fun theSameTitleInBothKeepsItsPage() {
        model.showStack(listOf(Screen.Home))
        val a = open("tt1")
        val first = swap(listOf(Screen.Home, title("tt1")))
        assertSame(a.meta, model.meta)
        model.back()
        swap(first)
        assertSame(a.meta, model.meta)
    }

    @Test fun pagesNobodyCanGoBackToAreLetGo() {
        model.showStack(listOf(Screen.Home))
        open("tt1")
        model.back()
        open("tt2")
        assertEquals(setOf("tt2"), model.pages.keys)
    }

    @Test fun theOpeningIsTheAppsChoice() {
        assertFalse(model.introShowing)
        assertTrue(AppModel(Application(), FakeHost(hasIntro = true)).introShowing)
    }
}
