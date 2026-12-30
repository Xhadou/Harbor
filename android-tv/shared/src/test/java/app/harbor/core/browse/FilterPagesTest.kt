package app.harbor.core.browse

import app.harbor.core.home.HomeContent
import app.harbor.tv.Meta
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FilterPagesTest {
    @Test fun `a wish is asked as discover takes it, and a kind without the genre not at all`() {
        val wish = TitleWish(genre = "Horror", decade = 1990, service = StreamingService.all.first { it.key == "netflix" })
        val film = wish.params("movie", null, "IN")!!
        assertEquals("27", film["with_genres"])
        assertEquals("1999-12-31", film["primary_release_date.lte"])
        assertEquals("IN", film["watch_region"])
        assertEquals("8", film["with_watch_providers"])
        assertNull(wish.params("tv", null, "IN"))
        val anime = TitleWish(anime = true).params("tv", TitleFilter.Network(1, "A"), "")!!
        assertEquals("16", anime["with_genres"])
        assertEquals("ja", anime["with_original_language"])
        assertEquals("1", anime["with_networks"])
    }

    @Test fun `what a PIN holds leaves kinds and titles out`() {
        assertEquals(listOf("tv"), setOf("movies").leaves(listOf("movie", "tv")))
        assertTrue(Meta(id = "kitsu:1", type = "series").heldBy(setOf("anime")))
        assertTrue(Meta(id = "tt1", type = "movie").heldBy(setOf("movies")))
        assertTrue(!Meta(id = "tt1", type = "series").heldBy(setOf("movies", "anime")))
    }

    @Test fun `a genre is asked of the kinds that have it, by each one's number`() {
        assertEquals(listOf("movie", "tv"), TitleFilter.Genre(35, "Comedy").kinds)
        assertEquals(listOf("movie"), TitleFilter.Genre(27, "Horror").kinds)
        assertEquals(listOf("tv"), TitleFilter.Network(1, "A").kinds)
    }

    @Test fun `the day a title comes out is read, kept with Home and tells a later one of this year`() {
        val m = titleMeta(Json.parseToJsonElement("""{"id":1,"title":"A","release_date":"2026-12-30"}""") as JsonObject, "movie")!!
        assertEquals("2026-12-30", m.released)
        val back = HomeContent.read(HomeContent(hero = listOf(m)).text())!!.hero.single()
        assertEquals("2026-12-30", back.released)
        val june = dateMs("2026-06-01")!!
        assertTrue(comesLater(m.released, m.releaseInfo, june))
    }

    @Test fun `a winner TMDB knows stands once, with the wins of their first entry`() {
        val people = listOf(
            AwardWinner("A", AwardWinner.Role.actor, "x", 2000, 3), AwardWinner("A b", AwardWinner.Role.actor, "y", 1999, 1),
            AwardWinner("C", AwardWinner.Role.director, "z", 1998, 1),
        )
        val one = Json.parseToJsonElement("""{"id":7,"name":"A"}""") as JsonObject
        val found = mapOf(people[0].known to one, people[1].known to one)
        assertEquals(listOf(3), awardFaces(people, AwardWinner.Role.actor, found).map { it.wins })
    }

    @Test fun `faces are asked a few at a time and one that fails is left out`() = runTest {
        val people = (1..10).map { AwardWinner("n$it", AwardWinner.Role.actor, "w", 2000, 1) }
        var told = 0
        var last = 0
        learnFaces(people, { if (it.name == "n3") error("no") else null }) { told++; last = it.size }
        assertEquals(2, told)
        assertEquals(9, last)
    }

    @Test fun `a page pulled down takes the new rows whole, and keeps the old where nothing comes`() = runTest {
        fun titles(vararg ids: Int) = ids.map { Meta(id = "tt$it", type = "movie", name = "T$it", poster = "p") }
        fun loader(rows: suspend () -> List<Meta>) = RowsLoader(listOf(RowSpec("a", "A") { rows() }))
        val model = FeedModel(loader { titles(1, 2, 3, 4) }, backgroundScope)
        model.start()
        testScheduler.advanceTimeBy(5_000)
        assertTrue(model.renew(loader { titles(5, 6, 7, 8) }))
        assertEquals(listOf("tt5", "tt6", "tt7", "tt8"), model.state.value.rows.single().shown.map { it.id })
        assertTrue(!model.renew(loader { throw BrowseFailure.Unreachable }))
        assertEquals(4, model.state.value.rows.single().shown.size)
    }
}
