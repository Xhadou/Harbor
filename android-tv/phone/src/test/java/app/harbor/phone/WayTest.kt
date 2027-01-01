package app.harbor.phone

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import app.harbor.phone.base.Feed
import app.harbor.phone.base.ListPage
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.SagaRef
import app.harbor.phone.base.SearchPress
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.base.followLocks
import app.harbor.tv.Meta
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WayTest {
    private val film = Meta(id = "tt1", type = "movie", name = "One")
    private val way = Way()

    @Test fun `each tab keeps its history`() {
        way.open(film, "popular|tt1")
        way.press(PhoneTab.Library)
        way.open(Page.Calendar)
        way.press(PhoneTab.Home)
        assertEquals(Page.Title(film), way.front?.page)
        assertEquals("popular|tt1", way.front?.from)
        way.press(PhoneTab.Library)
        assertEquals(Page.Calendar, way.front?.page)
    }

    @Test fun `a second press goes to the first page, then to its top`() {
        way.open(film, null); way.open(Page.People())
        way.press(PhoneTab.Home)
        assertNull(way.front)
        assertNull(way.tops[PhoneTab.Home])
        way.press(PhoneTab.Home)
        assertEquals(1, way.tops[PhoneTab.Home])
    }

    @Test fun `back closes the sheet, the page, the tab, then the app`() {
        way.press(PhoneTab.Discover)
        way.open(film, null)
        way.sources = SourcesRequest(film, "tt1")
        assertTrue(way.back()); assertNull(way.sources); assertEquals(1, way.way(PhoneTab.Discover).size)
        assertTrue(way.back()); assertTrue(way.way(PhoneTab.Discover).isEmpty()); assertEquals(PhoneTab.Discover, way.tab)
        assertTrue(way.back()); assertEquals(PhoneTab.Home, way.tab)
        assertFalse(way.canGoBack)
        assertFalse(way.back())
    }

    @Test fun `search opens as it was left, and its field when pressed again or from a shrunk bar`() {
        assertEquals(SearchPress.Page, SearchPress.of(PhoneTab.Home, deep = false, shrunk = false))
        assertEquals(SearchPress.Field, SearchPress.of(PhoneTab.Home, deep = false, shrunk = true))
        assertEquals(SearchPress.Field, SearchPress.of(PhoneTab.Search, deep = false, shrunk = false))
        assertEquals(SearchPress.Page, SearchPress.of(PhoneTab.Search, deep = true, shrunk = false))
        way.press(PhoneTab.Search)
        assertFalse(way.wantsKeys)
        way.open(film, null)
        way.press(PhoneTab.Search)
        assertNull(way.front); assertFalse(way.wantsKeys)
        way.press(PhoneTab.Search)
        assertTrue(way.wantsKeys)
    }

    @Test fun `opening a page closes Settings, and the history in use is told`() {
        val told = mutableListOf<Pair<PhoneTab, Int>>()
        way.follows = { tab, steps -> told += tab to steps.size }
        way.settings = SettingsOpening("addons")
        way.open(film, null)
        assertNull(way.settings)
        way.turn(PhoneTab.Library, Page.Downloads)
        way.back()
        way.startOver()
        assertEquals(listOf(PhoneTab.Home to 1, PhoneTab.Library to 1, PhoneTab.Library to 0, PhoneTab.Home to 0), told)
    }

    @Test fun `what a PIN holds from now on closes, with all that was opened from there`() = runBlocking {
        var held by mutableStateOf(emptySet<String>())
        val follows = launch(Dispatchers.Unconfined) { followLocks(way) { it in held } }
        suspend fun lock(vararg keys: String) { held = keys.toSet(); Snapshot.sendApplyNotifications(); yield() }
        way.press(PhoneTab.Discover)
        way.open(Page.OfFeed(Feed.Movies)); way.open(film, null); way.open(Page.People())
        way.press(PhoneTab.Library)
        way.open(Page.Calendar)
        way.press(PhoneTab.Home)
        way.open(film, null); way.open(Page.Saga(SagaRef(1, "Series")))
        lock("shows")
        assertEquals(listOf(2, 3, 1), listOf(PhoneTab.Home, PhoneTab.Discover, PhoneTab.Library).map { way.way(it).size })
        lock("shows", "movies")
        assertEquals(listOf(Page.Title(film)), way.way(PhoneTab.Home).map { it.page })
        assertTrue(way.way(PhoneTab.Discover).isEmpty())
        assertEquals(1, way.way(PhoneTab.Library).size)
        lock("calendar")
        assertTrue(way.way(PhoneTab.Library).isEmpty())
        // Opened with the PIN, and locked again as Settings closes.
        lock(); way.open(Page.Grid(ListPage.Row(Feed.Anime, "k", "Row"))); way.open(Page.Catalogues)
        lock("catalogs"); assertEquals(2, way.way(PhoneTab.Home).size)
        lock("anime"); assertEquals(1, way.way(PhoneTab.Home).size)
        follows.cancel()
    }

    @Test fun `a page is only turned or left where it is in front`() {
        way.open(Page.Collection("a"))
        assertFalse(way.turn(Page.People(), Page.Calendar))
        assertTrue(way.turn(Page.Collection("a"), Page.Collection("b")))
        way.leave(Page.Collection("a"))
        assertEquals(Page.Collection("b"), way.front?.page)
        way.open(film, null)
        way.leave { it is Page.Collection }
        assertNull(way.front)
    }

    @Test fun backAndStartingOverCloseOnlySettings() {
        val way = Way()
        way.turn(PhoneTab.Library)
        way.settings = SettingsOpening()
        way.back()
        assertNull(way.settings)
        assertEquals(PhoneTab.Library, way.tab)
        way.settings = SettingsOpening()
        way.startOver()
        assertNull(way.settings)
    }
}
