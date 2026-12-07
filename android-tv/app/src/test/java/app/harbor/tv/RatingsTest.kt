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

    @Test fun nothingIsEmpty() {
        assertTrue(Ratings.parse(null, null).isEmpty)
        assertTrue(Ratings.parse(obj("""{"Response":"True","Metascore":"N/A","Ratings":[]}"""), null).isEmpty)
    }
}
