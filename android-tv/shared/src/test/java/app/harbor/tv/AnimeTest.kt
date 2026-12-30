package app.harbor.tv

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class AnimeTest {
    @Test fun anAnswerAboutAnotherShowIsRefused() {
        val body = """{"anidb":9541,"anilist":16498,"myanimelist":16498,"kitsu":7442}"""
        assertEquals("16498", Anime.armAnswer(body, "kitsu", 7442)?.get("anilist").toString())
        assertEquals(null, Anime.armAnswer("null", "kitsu", 7442))
        assertEquals(true, runCatching { Anime.armAnswer(body, "kitsu", 1) }.exceptionOrNull() is java.io.IOException)
        assertEquals(true, runCatching { Anime.armAnswer("<html>", "kitsu", 1) }.exceptionOrNull() is java.io.IOException)
    }

    @Test fun franchiseKeys() {
        assertEquals("attack on titan", Anime.franchiseKey("Attack on Titan Season 3 Part 2"))
        assertEquals("mushoku tensei", Anime.franchiseKey("Mushoku Tensei II"))
        assertEquals("spy x family", Anime.franchiseKey("Spy x Family Part 2"))
        assertEquals("frieren", Anime.franchiseKey("Frieren"))
    }

    @Test fun rowsFoldFranchisesAndDropAdult() {
        val page = Json.parseToJsonElement(
            """{"data":[
              {"mal_id":3,"title_english":"Dr. Stone Season 4","type":"TV","year":2025,"images":{"jpg":{"large_image_url":"p3"}}},
              {"mal_id":1,"title_english":"Dr. Stone","type":"TV","year":2019,"score":8.27,"images":{"jpg":{"large_image_url":"p1"}}},
              {"mal_id":7,"title":"Kimi no Na wa.","title_english":"Your Name.","type":"Movie","year":2016,"images":{"webp":{"large_image_url":"p7"}}},
              {"mal_id":9,"title":"X","type":"TV","rating":"Rx - Hentai"}
            ]}""",
        ).jsonObject
        val metas = Anime.parse(page)
        assertEquals(listOf("mal:1", "mal:7"), metas.map { it.id })
        assertEquals("series", metas[0].type); assertEquals("8.3", metas[0].imdbRating)
        assertEquals("movie", metas[1].type); assertEquals("p7", metas[1].poster)
    }

    private fun entries(s: String) = Json.parseToJsonElement(s) as kotlinx.serialization.json.JsonArray

    @Test fun aShowTakesItsFirstSeasonsEntry() {
        val found = entries(
            """[{"media":"MOVIE","myanimelist":null,"themoviedb-season":0},
                {"media":"TV","myanimelist":47778,"themoviedb-season":2},
                {"media":"SPECIAL","myanimelist":1,"themoviedb-season":0},
                {"media":"TV","myanimelist":38000,"themoviedb-season":1}]""",
        )
        assertEquals(38000L, Anime.pickMal(found, series = true))
    }

    @Test fun aFilmTakesTheFilmsEntry() {
        val found = entries("""[{"media":"TV","myanimelist":38000},{"media":"MOVIE","myanimelist":40456}]""")
        assertEquals(40456L, Anime.pickMal(found, series = false))
    }

    @Test fun aTitleArmDoesNotKnowHasNoScore() {
        assertEquals(null, Anime.pickMal(entries("[]"), series = true))
        assertEquals(null, Anime.pickMal(entries("""[{"media":"TV","myanimelist":null}]"""), series = true))
    }
}
