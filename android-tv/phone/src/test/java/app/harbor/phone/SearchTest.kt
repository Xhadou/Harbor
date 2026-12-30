package app.harbor.phone

import app.harbor.core.library.PeopleStore
import app.harbor.core.library.PersonHit
import app.harbor.core.library.RecentSearches
import app.harbor.core.library.TitleCollection
import app.harbor.phone.base.SagaRef
import app.harbor.phone.pages.search.Duotone
import app.harbor.phone.pages.search.Found
import app.harbor.phone.pages.search.Held
import app.harbor.phone.pages.search.Pixels
import app.harbor.phone.pages.search.SearchKinds
import app.harbor.phone.pages.search.SearchList
import app.harbor.phone.pages.search.SearchScope
import app.harbor.tv.Meta
import app.harbor.tv.Row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SearchTest {
    private fun film(id: String) = Meta(id = id, type = "movie", name = id)
    private fun show(id: String) = Meta(id = id, type = "series", name = id)

    private val rows = listOf(
        Row("Movies", listOf(film("tt1"), film("tt2"), Meta(id = "live1", type = "tv", name = "A channel"))),
        Row("Shows", listOf(show("tt3"))),
        Row("Anime", listOf(show("kitsu:1"))),
        Row("Extra", listOf(film("tt9"), Meta(id = "s1", type = "events", name = "A match")), addon = "Extra"),
    )
    private val people = listOf(PersonHit(5, "Someone"))
    private val own = listOf(TitleCollection("c", "Mine"))

    private fun list(scope: SearchScope = SearchScope.all, held: Set<Held> = emptySet()) =
        SearchList.of(rows, people, null, listOf(SagaRef(7, "Saga")), own, scope, held)

    @Test fun groupsStandInOrderWithoutLiveOrSports() {
        val l = list()
        assertEquals("tt1", l.best?.id)
        assertEquals(listOf("movies", "shows", "anime", "people", "collections", "addon Extra Extra"), l.parts.map { it.id })
        assertEquals(listOf("tt2"), l.parts[0].items.map { it.id })
        assertTrue(l.parts.flatMap { it.items }.none { it.id == "live1" || it.id == "s1" })
    }

    @Test fun whatAPinHoldsIsNotFound() {
        val l = list(held = setOf(Held.movies, Held.anime))
        // The first result is held, so there is no best match; the rest is found as ever.
        assertNull(l.best)
        assertEquals(listOf("tt3"), l.parts.first { it.id == "shows" }.items.map { it.id })
        assertTrue(l.parts.flatMap { it.items }.none { it is Found.Saga || (it is Found.Title && it.title.type == "movie") || it.id == "kitsu:1" })
    }

    @Test fun aScopeHasAllOfOneKind() {
        assertEquals(listOf("tt1", "tt2", "tt9"), list(SearchScope.movies).parts.single().items.map { it.id })
        assertEquals(listOf("tt3", "kitsu:1"), list(SearchScope.shows).parts.single().items.map { it.id })
        assertEquals(listOf(SearchScope.all, SearchScope.movies, SearchScope.shows), SearchScope.offered(false, false, kid = true, people = true))
    }

    @Test fun recentSearchesAreEachProfilesOwn() {
        val kept = HashMap<String, String>()
        val store = object : PeopleStore {
            override fun string(key: String) = kept[key]
            override fun set(value: String, key: String) { kept[key] = value }
        }
        RecentSearches(store, "a").add("dune")
        assertEquals(listOf("dune"), RecentSearches(store, "a").list)
        assertEquals(emptyList<String>(), RecentSearches(store, "b").list)
    }

    @Test fun tilesOfAKindKeepApartAndFollowTheProfile() {
        val all = SearchKinds.offered(movies = true, anime = true, catalogs = true, held = emptySet(), kid = false, key = true, shelves = emptyList())
        assertTrue(all.indices.drop(1).none { it % 12 != 0 && all[it].tones.isLike(all[it - 1].tones) })
        val keyless = SearchKinds.offered(true, true, true, emptySet(), kid = false, key = false, shelves = emptyList())
        assertTrue(keyless.none { it.id == "bollywood" } && keyless.any { it.id == "catalogs" })
        val noFilms = SearchKinds.offered(true, true, true, setOf(Held.movies), kid = false, key = true, shelves = emptyList())
        assertTrue(noFilms.none { it.id == "Horror" || it.id == "black-and-white" })
        assertEquals("tv", noFilms.first { it.id == "Comedy" }.of)
        assertEquals(listOf("kids-adventures"), SearchKinds.offered(true, true, true, emptySet(), kid = true, key = true, shelves = listOf("kids-adventures" to "Adventures")).map { it.id })
    }

    @Test fun aFlatPictureMakesNoTile() {
        assertNull(Duotone.make(Pixels(IntArray(100 * 150) { 0xFF808080.toInt() }, 100, 150), 0x1268C8, 0xD8D3CB))
        val stripes = Pixels(IntArray(300 * 150) { if ((it % 300) / 10 % 2 == 0) -1 else 0xFF202020.toInt() }, 300, 150)
        val made = Duotone.make(stripes, 0x1268C8, 0xD8D3CB)
        assertNotNull(made)
        assertEquals(Duotone.WIDTH * Duotone.HEIGHT, made!!.argb.size)
    }
}
