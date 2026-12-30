package app.harbor.core.picker

import app.harbor.tv.Meta
import app.harbor.tv.SkipEntry
import app.harbor.tv.SkipKnown
import app.harbor.tv.SkipPlace
import app.harbor.tv.Video
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What is found out about an anime's episode before anybody is asked for its skip times. */
class SkipFinderTest {
    /** Entry 42 is the second season of tt9, entry 43 a film; tt9 leads to its first season, entry 41. */
    private val http = StubHTTP { r ->
        val u = r.url
        when {
            "kitsu_id=42" in u -> HTTPResponse(200, """{"mappings":{"kitsu_id":42,"imdb_id":"tt9","type":"TV"},"episodes":{"3":{"seasonNumber":2,"episodeNumber":3},"4":{"seasonNumber":2,"episodeNumber":4}}}""")
            "kitsu_id=43" in u -> HTTPResponse(200, """{"mappings":{"kitsu_id":43,"imdb_id":"tt8","type":"MOVIE"},"episodes":{}}""")
            "kitsu_id=44" in u -> HTTPResponse(200, """{"mappings":{"kitsu_id":44,"imdb_id":"tt9","type":"OVA"},"episodes":{}}""")
            "kitsu_id=45" in u -> throw Unreachable()
            "imdb_id=tt9" in u -> HTTPResponse(200, """{"mappings":{"kitsu_id":41,"imdb_id":"tt9"},"episodes":{"1":{"seasonNumber":1,"episodeNumber":1},"5":{"seasonNumber":1,"episodeNumber":5},"6":{"seasonNumber":1,"episodeNumber":6}}}""")
            "source=myanimelist&id=7" in u -> HTTPResponse(200, """{"kitsu":42}""")
            else -> HTTPResponse(404, "")
        }
    }
    private val finder = SkipFinder(AnimeSourceNames(http, MemoryStore()))
    private fun find(m: Meta, video: String, playId: String = m.id) = runBlocking { finder.find(m, playId, video) }
    private fun show(id: String, vararg v: Video, imdb: String? = null, genres: List<String> = listOf("Animation")) =
        Meta(id = id, type = "series", name = "A", imdb_id = imdb, genres = genres, videos = v.toList())
    private fun video(id: String, episode: Int, aired: Pair<Int, Int>? = null, season: Int = 1) =
        Video(id = id, season = season, episode = episode, imdbSeason = aired?.first, imdbEpisode = aired?.second)

    @Test fun `an entry whose addon doesn't say where it aired is looked up once for all its episodes`() {
        val m = show("kitsu:42", video("kitsu:42:3", 3), video("kitsu:42:4", 4))
        assertEquals(SkipKnown(SkipPlace("tt9", null, 2, 3), SkipEntry(42, 3)), find(m, "kitsu:42:3"))
        assertEquals(1, http.sent.size)
        assertEquals(SkipKnown(SkipPlace("tt9", null, 2, 4), SkipEntry(42, 4)), find(m, "kitsu:42:4"))
        assertEquals(1, http.sent.size)
    }

    @Test fun `what the addon says needs no lookup`() {
        val m = show("kitsu:42", video("kitsu:42:3", 3, 2 to 3), imdb = "tt9")
        assertEquals(SkipKnown(SkipPlace("tt9", null, 2, 3), SkipEntry(42, 3)), find(m, "kitsu:42:3"))
        assertEquals(0, http.sent.size)
    }

    @Test fun `an entry of another listing leads to Kitsu's`() {
        val m = show("mal:7", video("mal:7:3", 3))
        assertEquals(SkipKnown(SkipPlace("tt9", null, 2, 3), SkipEntry(42, 3)), find(m, "mal:7:3"))
    }

    @Test fun `two answers that don't agree are none`() {
        assertNull(find(show("kitsu:42", video("kitsu:42:3", 3), imdb = "tt1"), "kitsu:42:3").place)
        assertNull(find(show("kitsu:42", video("kitsu:42:3", 3, 2 to 9)), "kitsu:42:3").place)
        // The show's page has it as 1x05 and the addon says it aired as 1x06: two episodes of the entry.
        assertNull(find(show("tt9", video("tt9:1:5", 5, 1 to 6)), "tt9:1:5").entry)
        // An episode the entry's page doesn't have.
        assertNull(find(show("kitsu:42", video("kitsu:42:8", 8)), "kitsu:42:8").place)
    }

    @Test fun `an anime opened by its IMDb number has its entry, once for the title`() {
        val m = show("tt9", video("tt9:1:5", 5), video("tt9:1:6", 6))
        assertEquals(SkipKnown(SkipPlace("tt9", null, 1, 5), SkipEntry(41, 5)), find(m, "tt9:1:5"))
        val asked = http.sent.size
        assertEquals(SkipEntry(41, 6), find(m, "tt9:1:6").entry)
        assertEquals(asked, http.sent.size)
        // By TMDB's number, once the IMDb one is known.
        assertEquals(SkipEntry(41, 5), find(show("tmdb:tv:3", video("tmdb:tv:3:1:5", 5), imdb = "tt9"), "tmdb:tv:3:1:5", playId = "tt9").entry)
    }

    @Test fun `nobody is asked about what is no anime, a special or an addon's own title`() {
        find(show("tt9", video("tt9:1:5", 5), genres = listOf("Drama")), "tt9:1:5")
        find(show("tt9", video("tt9:0:5", 5, season = 0)), "tt9:0:5")
        find(show("tmdb:tv:3", video("tmdb:tv:3:1:5", 5)), "tmdb:tv:3:1:5")
        find(Meta(id = "tt8", type = "movie", name = "F", genres = listOf("Animation")), "tt8")
        assertEquals(SkipKnown(), find(show("own:1", video("own:1:1", 1)), "own:1:1"))
        assertEquals(0, http.sent.size)
    }

    @Test fun `a film's page is taken, not that of the show it belongs to`() {
        assertEquals(SkipKnown(SkipPlace("tt8")), find(Meta(id = "kitsu:43", type = "movie", name = "F"), "kitsu:43"))
        assertNull(find(Meta(id = "kitsu:44", type = "movie", name = "F"), "kitsu:44").place)
    }

    @Test fun `an answer that didn't come is asked for again`() {
        val m = show("kitsu:45", video("kitsu:45:1", 1))
        assertFalse(find(m, "kitsu:45:1").whole)
        find(m, "kitsu:45:1")
        assertEquals(2, http.sent.size)
        assertTrue(find(show("kitsu:42", video("kitsu:42:3", 3)), "kitsu:42:3").whole)
    }
}
