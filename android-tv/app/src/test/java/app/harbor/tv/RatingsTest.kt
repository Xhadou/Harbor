package app.harbor.tv

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RatingsTest {
    private fun obj(s: String) = Json.parseToJsonElement(s).jsonObject

    private val omdb = obj("""{"Response":"True","Metascore":"64","Ratings":[{"Source":"Internet Movie Database","Value":"7.3/10"},{"Source":"Rotten Tomatoes","Value":"82%"},{"Source":"Metacritic","Value":"64/100"}]}""")
    private val mdb = obj("""{"score":74,"ratings":[{"source":"imdb","value":7.3},{"source":"metacritic","value":64},{"source":"tomatoes","value":82},{"source":"popcorn","value":10},{"source":"tomatoesaudience","value":83.6},{"source":"letterboxd","value":3.4},{"source":"trakt","value":0}]}""")

    @Test fun readsBoth() {
        val r = Ratings.parse(omdb, mdb)
        assertEquals(82, r.rtCritics)
        assertEquals(84, r.rtAudience) // tomatoesaudience before popcorn, rounded
        assertEquals(3.4, r.letterboxd!!, 1e-9)
        assertEquals(64, r.metacritic)
        assertEquals(null, r.trakt) // 0 means none
    }

    @Test fun omdbAloneGivesCriticsAndMetascore() {
        val r = Ratings.parse(omdb, null)
        assertEquals(82, r.rtCritics); assertEquals(64, r.metacritic); assertEquals(null, r.rtAudience)
    }

    @Test fun omdbGivesItsImdbScore() {
        assertEquals("8.2", Ratings.parse(obj("""{"Response":"True","imdbRating":"8.2"}"""), null).imdb)
        assertEquals(null, Ratings.parse(obj("""{"Response":"True","imdbRating":"N/A"}"""), null).imdb)
    }

    /** The anime catalog's own number is not IMDb's, whatever field it comes in. */
    @Test fun anAnimeCatalogsNumberIsNeverShownAsImdbs() {
        val got = headScores("kitsu:42586", listed = "8.7", anime = AnimeScores("8.5", "8.2"), omdbImdb = null, rt = 90)
        assertEquals(HeadScores("8.5", "8.2", 90), got)
        assertEquals(null, headScores("kitsu:42586", "8.7", null, null, null).imdb)
    }

    @Test fun omdbsScoreComesFirst() {
        assertEquals("8.1", headScores("kitsu:42586", "8.7", AnimeScores("8.5", "8.2"), "8.1", null).imdb)
        assertEquals("7.1", headScores("tt1", "7.3", null, "7.1", null).imdb)
    }

    @Test fun withoutOmdbTheListedImdbScoreStands() {
        assertEquals(HeadScores(null, "7.3", null), headScores("tt1", "7.3", null, null, null))
        assertEquals("7.1", headScores("tt1", "", null, "7.1", null).imdb)
    }

    @Test fun nothingIsEmpty() {
        assertTrue(Ratings.parse(null, null).isEmpty)
        assertTrue(Ratings.parse(obj("""{"Response":"True","Metascore":"N/A","Ratings":[]}"""), null).isEmpty)
    }
}
