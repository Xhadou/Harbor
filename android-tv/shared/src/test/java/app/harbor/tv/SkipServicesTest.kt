package app.harbor.tv

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Who is asked for skip times under which number, and what is kept of the answers (SkipServicesTests.swift). */
class SkipServicesTest {
    private val intro = SkipSegment(SkipKind.Intro, 10_000, 100_000)
    private fun json(s: String) = Parser.parseToJsonElement(s)

    @Test fun anEpisodeIsAskedForWhereImdbHasIt() {
        val shown = SkipPlace.of("tt1", 2 to 5, null, null)!!
        assertEquals("https://api.theintrodb.org/v4/media?imdb_id=tt1&season=2&episode=5", SkipTimes.theIntroDbUrl(shown))
        assertEquals(shown, SkipPlace.of("tt1", 1 to 30, 2 to 5, null))
        // An anime listing's own count says nothing of the season.
        assertNull(SkipPlace.of("kitsu:9", 1 to 5, null, "tt1"))
        assertEquals(shown, SkipPlace.of("kitsu:9", 1 to 5, 2 to 5, "tt1"))
        assertEquals(SkipPlace.of("tt1", null, null, null), SkipPlace.of("kitsu:9", null, null, "tt1"))
        assertNull(SkipPlace.of("kitsu:9", 1 to 5, 2 to 5, null))
        val tmdb = SkipPlace.of("tmdb:tv:1399", 1 to 2, null, "tt0944947")!!
        assertEquals("tt0944947", tmdb.imdb)
        assertEquals("https://api.theintrodb.org/v4/media?tmdb_id=1399&season=1&episode=2", SkipTimes.theIntroDbUrl(tmdb))
        assertEquals(SkipEntry(1, 3), SkipEntry.of("kitsu:1:3"))
        assertNull(SkipEntry.of("kitsu:1"))
        assertNull(SkipEntry.of("mal:1:3"))
    }

    @Test fun whatPlaysIsAskedForByItsTitlesDetails() {
        fun entry(id: String, imdb: String?, vararg v: Video) = Meta(id = id, type = "series", imdb_id = imdb, videos = v.toList())
        val placed = Video(id = "kitsu:9:3", season = 1, episode = 3, imdbSeason = 2, imdbEpisode = 5)
        val there = SkipPlace("tt1", season = 2, episode = 5)
        assertEquals(there, SkipPlace.of(entry("kitsu:9", "tt1", placed), "kitsu:9", "kitsu:9:3"))
        assertEquals(there, SkipPlace.of(entry("tt1", null, placed), "tt1", "kitsu:9:3"))
        assertNull("the addon doesn't say", SkipPlace.of(entry("kitsu:9", "tt1", placed.copy(imdbSeason = null)), "kitsu:9", "kitsu:9:3"))
        // Without details an IMDb id says it by itself.
        assertEquals(there, SkipPlace.of(entry("tt1", null), "tt1", "tt1:2:5"))
        assertNull("an addon's own title", SkipPlace.of(entry("own:1", "tt1", placed), "own:1", "kitsu:9:3"))
        assertEquals(SkipPlace("tt1"), SkipPlace.of(Meta(id = "kitsu:9", type = "movie", imdb_id = "tt1"), "kitsu:9", "kitsu:9"))
    }

    @Test fun aniSkipIsAskedAgainForAnotherLength() = runTest {
        val sent = mutableListOf<String>()
        val services = SkipServices({ url, _ ->
            sent += url
            if ("/mappings" in url) SkipReply(200, json("""{"data":[{"attributes":{"externalSite":"anidb","externalId":"1"}},{"attributes":{"externalSite":"myanimelist/anime","externalId":"77"}}]}"""))
            else SkipReply(200, json("""{"found":true,"results":[{"interval":{"startTime":10,"endTime":100},"skipType":"op","episodeLength":1440}]}"""))
        })
        val e = SkipEntry(5, 3)
        assertEquals(listOf(intro), services.aniSkip(e, 1_442_000).segments)
        assertEquals(2, sent.size)
        assertTrue(sent.last().startsWith("https://api.aniskip.com/v2/skip-times/77/3?types=op") && sent.last().endsWith("episodeLength=0"))
        assertEquals(emptyList<SkipSegment>(), services.aniSkip(e, 1_446_000).elsewhere)
        assertTrue(sent.last().endsWith("episodeLength=1446"))
        assertEquals(listOf(intro), services.aniSkip(e, 1_500_000).elsewhere)
        assertEquals(4, sent.size)
    }

    @Test fun aRefusalIsLetBeForAWhile() = runTest {
        var now = 0L
        var asked = 0
        val services = SkipServices({ url, _ ->
            asked++
            if ("tt3" in url) throw java.io.IOException("no connection")
            SkipReply(429, null, if ("tt2" in url) 5 else null)
        }, { now })
        suspend fun ask(id: String): Boolean {
            val before = asked
            assertTrue(services.introDbApp(SkipPlace(id, season = 1, episode = 1)).failed)
            return asked > before
        }
        assertTrue(ask("tt1")); assertFalse(ask("tt1")); assertTrue(ask("tt2"))
        now = 5_000
        assertTrue(ask("tt2")); assertFalse(ask("tt1"))
        now = 60_000
        assertTrue(ask("tt1"))
        // Not reached at all: the next ask tries again.
        assertTrue(ask("tt3")); assertTrue(ask("tt3"))
    }

    @Test fun nothingKnownIsNoFailure() = runTest {
        val services = SkipServices({ _, _ -> SkipReply(404, null) })
        assertEquals(SourceAnswer(), services.introDbApp(SkipPlace("tt1", season = 1, episode = 1)))
        assertEquals(SourceAnswer(), services.skipDb(SkipPlace("tt1"), 100))
    }
}
