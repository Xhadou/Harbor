package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TitleIdsTest {
    private fun item(id: String, type: String = "movie", offset: Long = 0, video: String? = null, at: String = "2026-12-01T00:00:00Z") =
        LibItem(id, "Title", type, _mtime = at, state = LibState(timeOffset = offset, duration = 1_000_000, video_id = video))

    @Test fun `a film opened by its TMDB id finds its place under the IMDb one`() {
        val left = item("tt1", offset = 5)
        assertEquals(left, findItem(listOf(item("tt9"), left), "movie", listOf("tmdb:movie:7", "tt1")))
    }

    @Test fun `the id it was opened by wins while it holds a place`() {
        val own = item("tt1", offset = 5, at = "2026-12-01T00:00:00Z")
        val other = item("tmdb:movie:7", offset = 9, at = "2026-12-09T00:00:00Z")
        assertEquals(own, findItem(listOf(other, own), "movie", listOf("tt1", "tmdb:movie:7")))
        assertEquals(other, findItem(listOf(other, item("tt1")), "movie", listOf("tt1", "tmdb:movie:7")))
    }

    @Test fun `the latest place decides between two other ids`() {
        val old = item("tt1", offset = 5, at = "2026-12-01T00:00:00Z")
        val new = item("tmdb:7", offset = 9, at = "2026-12-09T00:00:00Z")
        assertEquals(new, findItem(listOf(old, new), "movie", listOf("tmdb:movie:0", "tt1", "tmdb:7")))
    }

    @Test fun `a series with the film's TMDB number is not the film`() {
        assertNull(findItem(listOf(item("series:7", "series", 5)), "movie", listOf("tmdb:7")))
    }

    @Test fun `an episode is found by its number when the ids differ`() {
        val show = item("tt5", "series", 5, "tt5:2:8")
        assertTrue(holdsPlaceIn(show, "tt5", "tt5:2:8"))
        assertTrue(holdsPlaceIn(show, "tmdb:tv:3", "tmdb:tv:3:2:8"))
        assertFalse(holdsPlaceIn(show, "tmdb:tv:3", "tmdb:tv:3:2:9"))
        assertFalse(holdsPlaceIn(item("tt5", "series", 5), "tt5", "tt5:1:1"))
    }

    @Test fun `an anime entry keeps to its own numbering`() {
        val show = item("tt5", "series", 5, "tt5:1:8")
        assertFalse(holdsPlaceIn(show, "kitsu:42", "kitsu:42:8"))
        assertTrue(holdsPlaceIn(item("kitsu:42", "series", 5, "kitsu:42:8"), "kitsu:42", "kitsu:42:8"))
    }

    @Test fun `a place kept under the show's number is in the entry's episode that aired there`() {
        val show = item("tt5", "series", 5, "tt5:2:5")
        val third = Video(id = "kitsu:42:3", season = 1, episode = 3, imdbSeason = 2, imdbEpisode = 5)
        val fifth = Video(id = "kitsu:42:5", season = 1, episode = 5, imdbSeason = 2, imdbEpisode = 7)
        assertTrue(holdsPlaceIn(show, "kitsu:42", third))
        assertFalse(holdsPlaceIn(show, "kitsu:42", fifth))
        assertFalse(holdsPlaceIn(show, "kitsu:42", third.copy(imdbSeason = null)))
        assertEquals(third, episodeOf(show, listOf(fifth, third)))
        // Two entries' own numbers say nothing of each other.
        assertFalse(holdsPlaceIn(item("kitsu:41", "series", 5, "kitsu:41:2:5"), "kitsu:42", third))
    }

    @Test fun `a TMDB id gives way to the IMDb one, another catalog's stays`() {
        assertEquals("tt1", playId("tmdb:movie:7", "tt1"))
        assertEquals("tt5", playId("tmdb:tv:7", "tt5:2:8"))
        assertEquals("tmdb:movie:7", playId("tmdb:movie:7", null))
        assertEquals("tmdb:movie:7", playId("tmdb:movie:7", "tmdb:movie:7"))
        assertEquals("kitsu:42", playId("kitsu:42", "tt5"))
    }
}
