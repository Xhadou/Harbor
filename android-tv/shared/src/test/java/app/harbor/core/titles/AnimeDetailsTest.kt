package app.harbor.core.titles

import app.harbor.tv.Meta
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The Mac's AnimeDetailsTests. */
class AnimeDetailsTest {
    private fun json(s: String) = Json.parseToJsonElement(s).jsonObject

    private val media = json(
        """{"title":{"native":"進撃の巨人","romaji":"Shingeki no Kyojin","english":"Attack on Titan"},"synonyms":["AoT","SnK"," "],
        "nextAiringEpisode":{"airingAt":1800000000,"episode":7},
        "stats":{"statusDistribution":[{"status":"PLANNING","amount":5},{"status":"COMPLETED","amount":90},{"status":"DROPPED","amount":0}]},
        "relations":{"edges":[
          {"relationType":"SOURCE","node":{"id":1,"type":"MANGA","title":{"english":"Manga"}}},
          {"relationType":"SEQUEL","node":{"id":2,"idMal":25777,"type":"ANIME","format":"TV","title":{"english":"Season 2"},"startDate":{"year":2017},"averageScore":84}},
          {"relationType":"SIDE_STORY","node":{"id":3,"type":"ANIME","format":"MOVIE","title":{"romaji":"Movie"}}}]},
        "characters":{"edges":[{"role":"MAIN","node":{"id":9,"name":{"full":"Eren"},"image":{"large":"https://a/e.png"}}},{"role":"MAIN","node":{"id":10,"name":{"full":" "}}}]}}""",
    )

    @Test fun whatAniListSays() {
        val d = AnimeDetails.fromAniList(media)
        assertEquals(AnimeDetails.Airing(7, 1_800_000_000_000), d.next)
        assertEquals(listOf("Completed", "Plan to Watch"), d.watching.map { it.label })
        assertEquals(listOf("mal:25777", "anilist:3"), d.related.map { it.meta.id })
        assertEquals(listOf("Sequel", "Side Story"), d.related.map { it.relation })
        assertEquals("2017", d.related[0].meta.releaseInfo)
        assertEquals("movie", d.related[1].meta.type)
        assertEquals(listOf(AnimeDetails.Character("9", "Eren", "https://a/e.png", "Main", null)), d.characters)
        assertEquals(listOf("Native Title", "Romaji", "Also Known As"), d.names("Attack on Titan").map { it.first })
        assertEquals("AoT  •  SnK", d.names("Attack on Titan").last().second)
    }

    @Test fun kitsusServices() {
        val s = AnimeDetails.services(
            json(
                """{"data":[{"relationships":{"streamer":{"data":{"id":"1"}}},"attributes":{"url":"https://c/x"}},{"relationships":{"streamer":{"data":{"id":"1"}}},"attributes":{"url":"https://c/y"}},
                {"relationships":{"streamer":{"data":{"id":"2"}}},"attributes":{"url":"javascript:x"}},{"relationships":{"streamer":{"data":{"id":"3"}}},"attributes":{"url":"http://t"}}],
                "included":[{"type":"streamers","id":"1","attributes":{"siteName":"Crunchyroll"}},{"type":"streamers","id":"2","attributes":{"siteName":"Bad"}},{"type":"streamers","id":"3","attributes":{"siteName":"Tubi TV"}}]}""",
            ),
        )
        assertEquals(listOf("Crunchyroll", "Tubi TV"), s.map { it.name })
        assertEquals(listOf("crunchyroll.svg", null), s.map { it.mark })
        assertEquals("https://c/x", s[0].link)
    }

    @Test fun aChildAsksForNothing() = runTest {
        val asked = mutableListOf<String>()
        assertNull(animeDetails(Meta(id = "mal:1", type = "series", name = "A"), isAnime = true, kid = true, fetch = { asked.add(it); "" }, send = { asked.add(it.url); null }))
        assertEquals(emptyList<String>(), asked)
    }
}
