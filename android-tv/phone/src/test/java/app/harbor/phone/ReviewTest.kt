package app.harbor.phone

import app.harbor.core.home.Because
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.ListPage
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.Way
import app.harbor.phone.base.Feed
import app.harbor.phone.pages.lists.continueFeed
import app.harbor.phone.pages.lists.wallHead
import app.harbor.phone.pages.title.PullBack
import app.harbor.tv.Meta
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReviewTest {
    private fun film(id: String) = Meta(id = id, type = "movie", name = id)

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test fun titlesThatArriveWhileTheCardsAreUpAreNoticed() = runTest(UnconfinedTestDispatcher()) {
        val held = MutableStateFlow(listOf(film("a")))
        val seen = mutableListOf<Int>()
        val watch = launch { DeckSource("r", { held.value }, changes = held).latest().collect { seen.add(it.size) } }
        held.value = listOf(film("a"), film("b"))
        watch.cancel()
        assertEquals(listOf(1, 2), seen)
    }

    @Test fun onlyAPullThatBeganAtTheTopGoesBack() {
        val pull = PullBack(110f)
        // Down the page, then back up past its top in one drag.
        assertFalse(pull.scrolled(consumed = 200f, left = 0f))
        assertFalse(pull.scrolled(consumed = 0f, left = 150f))
        pull.ended()
        assertFalse(pull.scrolled(consumed = 0f, left = 60f))
        assertTrue(pull.scrolled(consumed = 0f, left = 60f))
        assertFalse(pull.scrolled(consumed = 0f, left = 60f))
    }

    @Test fun aRowsHeadingOpensThatFeedsContinueWatching() {
        assertEquals(Feed.Shows, continueFeed("continue-shows"))
        assertEquals(Feed.Anime, continueFeed("continue-anime"))
        assertNull(continueFeed("continue-titles"))
    }

    @Test fun aChildGetsNoLargeFirstTitle() {
        val all = listOf("a", "b", "c", "d").map(::film)
        assertNull(wallHead(all, child = true).first)
        assertEquals(4, wallHead(all, child = true).second.size)
    }

    @Test fun aLockLeavesTheWholeOfTheRowAboutWhatWasWatched() {
        val way = Way()
        way.open(Page.Grid(ListPage.Home(Because.KEY, "Because you watched a")))
        way.leave { false }
        assertTrue(way.way(PhoneTab.Home).isEmpty())
    }
}
