package app.harbor.core.titles

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CardsTest {
    @Test fun wideCardsLayTheirOwnSetOverTheSharedOne() {
        val s = JsonObject(mapOf("showDubBadge" to JsonPrimitive(true), "tvCardOptions" to JsonObject(mapOf("showDubBadge" to JsonPrimitive(false)))))
        assertTrue(CardRules.from(s).dub)
        assertTrue(!CardRules.from(s, wide = true).dub)
        assertEquals("2 Oscars", CardAward.classic("oscar", 2).label)
    }

    @Test fun eachPosterServiceHasItsOwnAddress() {
        val film = PosterService.Ids("tmdb:movie:949", series = false, imdb = "tt0113277")
        val show = PosterService.Ids("tmdb:tv:1396", series = true)
        assertNull(PosterService.of(" ", ""))
        assertEquals("https://api.ratingposterdb.com/K/tmdb/poster-default/series-1396.jpg?fallback=true&lang=de", PosterService.of("K", null, "de")?.poster(show))
        assertEquals("https://p.x/movie/tt0113277.png", PosterService.of(null, "https://p.x/{type}/{imdbId}.png", "fr")?.poster(film))
        assertNull(PosterService.of(null, "https://p.x/{imdbId}.png")?.poster(show))
    }
}
