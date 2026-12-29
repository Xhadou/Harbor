package app.harbor.phone

import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.SearchPress
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.tv.Meta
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
        way.open(film, null); way.open(Page.People)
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

    @Test fun `a page is only turned or left where it is in front`() {
        way.open(Page.Collection("a"))
        assertFalse(way.turn(Page.People, Page.Calendar))
        assertTrue(way.turn(Page.Collection("a"), Page.Collection("b")))
        way.leave(Page.Collection("a"))
        assertEquals(Page.Collection("b"), way.front?.page)
        way.open(film, null)
        way.leave { it is Page.Collection }
        assertNull(way.front)
    }
}
