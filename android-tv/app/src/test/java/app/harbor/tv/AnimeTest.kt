package app.harbor.tv

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class AnimeTest {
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
}
