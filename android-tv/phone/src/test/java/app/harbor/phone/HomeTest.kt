package app.harbor.phone

import app.harbor.core.browse.BrowseOptions
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.TitleFilter
import app.harbor.core.browse.TitleGrid
import app.harbor.core.browse.TitleSort
import app.harbor.core.home.HomeArrangement
import app.harbor.core.home.ShelfRow
import app.harbor.phone.pages.discover.BrowseDesk
import app.harbor.phone.base.ListPage
import app.harbor.phone.base.Page
import app.harbor.phone.pages.home.HomePart
import app.harbor.phone.pages.home.allOf
import app.harbor.phone.pages.home.homeParts
import app.harbor.phone.pages.lists.FilterOffer
import app.harbor.phone.pages.lists.FilterState
import app.harbor.phone.pages.lists.filterParts
import app.harbor.phone.pages.lists.gridKey
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Test

class HomeTest {
    private val title = Meta("tt1", "movie", "One")
    private val rows = listOf(ShelfRow("b", "B", items = listOf(title)), ShelfRow("empty", "Empty"), ShelfRow("a", "A", items = listOf(title)))

    @Test fun rowsKeepTheirOrderAndAnEmptyOneIsNotShown() {
        val parts = homeParts(rows, hero = true, going = true, episodes = false, HomeArrangement())
        assertEquals(listOf("hero", "again", "b", "a"), parts.map { it.id })
    }

    @Test fun whatTheSettingsHideOrPutFirst() {
        val first = homeParts(rows, hero = true, going = true, episodes = true, HomeArrangement(continueFirst = true))
        assertEquals(listOf(HomePart.Again, HomePart.Episodes, HomePart.Hero), first.take(3))
        val hidden = homeParts(rows, hero = false, going = true, episodes = true, HomeArrangement(hidden = setOf("cw", "new-episodes")))
        assertEquals(listOf("b", "a"), hidden.map { it.id })
    }

    @Test fun theFilmSeriesComeAfterTheTopTen() {
        val ranked = listOf(rows.first(), ShelfRow("top", "Top", items = listOf(title), ranked = true), rows.last())
        fun ids(list: List<ShelfRow>, look: HomeArrangement = HomeArrangement()) = homeParts(list, hero = false, going = false, episodes = false, look, series = true).map { it.id }
        assertEquals(listOf("b", "top", "series", "a"), ids(ranked))
        assertEquals(listOf("series", "b", "a"), ids(rows))
        // Numbers the profile put on a row itself don't make it the Top 10.
        assertEquals(listOf("series", "b", "top", "a"), ids(ranked, HomeArrangement(numerals = setOf("top"))))
    }

    @Test fun aRowIsWholeWhereItComesFrom() {
        assertEquals(Page.Collection("7"), allOf(ShelfRow("collection-7", "Mine"), emptyList()))
        assertEquals(Page.Grid(ListPage.Home("b", "B")), allOf(rows.first(), emptyList()))
    }

    @Test fun theSameFilterAsksOnce() {
        var made = 0
        val desk = object : BrowseDesk() {
            override val scope = CoroutineScope(Dispatchers.Unconfined)
        }
        val filter = TitleFilter.Studio(1, "S")
        fun ask(state: FilterState) = desk.grid(gridKey(filter, state, "movie")) { made++; TitleGrid { _, _ -> emptyList() } }
        ask(FilterState())
        ask(FilterState(sort = TitleSort.NEWEST))
        ask(FilterState(sort = TitleSort.NEWEST))
        ask(FilterState())
        assertEquals(2, made)
    }

    @Test fun aKindIsChosenBesideTheRest() {
        var now = FilterState(genre = "War", service = "netflix")
        filterParts(now, FilterOffer(listOf("movie", "tv"), listOf("War"))) { now = it }.first().choose("tv")
        assertEquals(FilterState(kind = "tv", genre = "War", service = "netflix"), now)
        assertEquals("Shows · War · Netflix", now.words())
    }
}
