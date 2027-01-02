package app.harbor.phone

import app.harbor.core.library.LocalStore
import app.harbor.phone.pages.search.Held
import app.harbor.phone.pages.search.SearchScope
import app.harbor.phone.pages.search.SearchTrending
import app.harbor.phone.pages.search.after
import app.harbor.phone.pages.search.within
import app.harbor.phone.base.PROFILE_STORES
import app.harbor.phone.pages.settings.RecentChanges
import app.harbor.phone.pages.settings.SettingsChips
import app.harbor.tv.Meta
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SearchStartTest {
    private fun film(id: String) = Meta(id = id, type = "movie", name = id)
    private fun show(id: String) = Meta(id = id, type = "series", name = id)
    private fun ids(list: List<Meta>) = list.map { it.id }

    @Test fun trendingTakesTurnsAndStopsAtTen() {
        val films = (1..8).map { film("f$it") }
        val shows = (1..8).map { show("s$it") }
        assertEquals(listOf("f1", "s1", "f2", "s2", "f3", "s3", "f4", "s4", "f5", "s5"), ids(SearchTrending.mix(films, shows, SearchScope.all, emptySet())))
        assertEquals(ids(films), ids(SearchTrending.mix(films, shows, SearchScope.movies, emptySet())))
        assertEquals(ids(shows), ids(SearchTrending.mix(films, shows, SearchScope.shows, emptySet())))
    }

    @Test fun trendingLeavesOutWhatIsLockedAndRepeated() {
        assertEquals(listOf("a", "b"), ids(SearchTrending.mix(listOf(film("a"), film("a"), film("b")), listOf(show("c")), SearchScope.all, setOf(Held.shows))))
        assertTrue(SearchTrending.mix(emptyList(), emptyList(), SearchScope.all, emptySet()).isEmpty())
    }

    @Test fun noPillsWhereThereIsNothingToNarrow() {
        val offered = listOf(SearchScope.all, SearchScope.movies, SearchScope.shows, SearchScope.people)
        assertTrue(SearchTrending.pills(offered, emptyList(), emptyList(), emptySet()).isEmpty())
        assertTrue(SearchTrending.pills(offered, emptyList(), listOf(show("s")), setOf(Held.shows)).isEmpty())
        assertEquals(listOf(SearchScope.all, SearchScope.movies, SearchScope.shows), SearchTrending.pills(offered, listOf(film("f")), emptyList(), emptySet()))
    }

    @Test fun aPickedPillOutlivesTyping() {
        assertEquals(SearchScope.people, SearchScope.people.after("d"))
        assertEquals(SearchScope.all, SearchScope.people.after("  "))
    }

    @Test fun aPillThatIsNoLongerOfferedFallsBackToAll() {
        assertEquals(SearchScope.all, SearchScope.shows.within(listOf(SearchScope.all, SearchScope.movies)))
        assertEquals(SearchScope.movies, SearchScope.movies.within(listOf(SearchScope.all, SearchScope.movies)))
    }

    @Test fun trendingIsNeverShownUnderOtherRules() {
        val kept = SearchTrending.Lists().taking(listOf(film("f")), listOf(show("s")), "open")
        assertEquals(listOf("f"), ids(kept.under("open").movies))
        assertTrue(kept.under("anime locked").movies.isEmpty())
        assertTrue(kept.under("anime locked").shows.isEmpty())
        // A fetch that fails keeps what is shown, but only what was fetched under the same rules.
        assertEquals(kept, kept.taking(emptyList(), emptyList(), "open"))
        assertTrue(kept.taking(emptyList(), emptyList(), "anime locked").movies.isEmpty())
    }

    @Test fun aRemovedProfilesChangesAreForgottenWithTheRest() {
        assertTrue(RecentChanges.STORE in PROFILE_STORES)
    }

    private class Kept : LocalStore {
        val values = HashMap<String, String>()
        override fun string(key: String) = values[key]
        override fun set(value: String, key: String) { values[key] = value }
        override fun remove(key: String) { values.remove(key) }
    }

    @Test fun changesAreKeptNewestFirstAndPerProfile() {
        val store = Kept()
        val mine = RecentChanges(store, "a")
        mine.record(listOf("one")); mine.record(listOf("two")); mine.record(listOf("one"))
        assertEquals(listOf("one", "two"), mine.ids)
        for (i in 0..8) mine.record(listOf("r$i"))
        assertEquals(listOf("r8", "r7", "r6", "r5", "r4"), mine.ids)
        assertTrue(RecentChanges(store, "b").ids.isEmpty())
        assertEquals(mine.ids, RecentChanges(store, "a").ids)
    }

    @Test fun onlyWordsThatFindSomethingAreOffered() {
        assertEquals(listOf("a", "c"), SettingsChips.offered(listOf("a", "b", "c")) { it != "b" })
    }
}
