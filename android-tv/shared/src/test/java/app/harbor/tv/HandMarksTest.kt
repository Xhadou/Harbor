package app.harbor.tv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What a tick made by hand is called at Trakt and Simkl. */
class HandMarksTest {
    private fun json(s: String) = Parser.parseToJsonElement(s) as JsonObject
    private val show = Meta(id = "tt9", type = "series", name = "Show", videos = (1..2).map { Video(id = "tt9:1:$it", season = 1, episode = it) })

    @Test fun episodesGoUnderTheirShowAndSeason() {
        val all = ScrobbleTarget.marked(show, listOf(1 to 1, 1 to 2, 2 to 1))
        assertEquals(
            json("""{"shows":[{"ids":{"imdb":"tt9"},"seasons":[{"number":1,"episodes":[{"number":1},{"number":2}]},{"number":2,"episodes":[{"number":1}]}]}]}"""),
            ScrobbleTarget.history(all, Tracker.Trakt, null),
        )
        assertNull(ScrobbleTarget.history(all, Tracker.Mal, null))
    }

    @Test fun aFilmIsNamedByEveryIdKnown() {
        val film = Meta(id = "tmdb:movie:11", type = "movie", name = "Film", imdb_id = "tt5")
        assertEquals(
            json("""{"movies":[{"watched_at":"1970-01-01T00:00:01Z","ids":{"imdb":"tt5","tmdb":11}}]}"""),
            ScrobbleTarget.history(ScrobbleTarget.marked(film, emptyList()), Tracker.Simkl, 1_500),
        )
    }

    @Test fun anAnimeCountedByItsEntryIsOnlyForSimkl() {
        val anime = Meta(id = "kitsu:42", type = "series", name = "Anime", imdb_id = "tt7", videos = listOf(Video(id = "kitsu:42:8", season = 1, episode = 8)))
        val all = ScrobbleTarget.marked(anime, listOf(1 to 8))
        assertNull(ScrobbleTarget.history(all, Tracker.Trakt, null))
        assertEquals(
            json("""{"shows":[{"ids":{"kitsu":42},"seasons":[{"number":1,"episodes":[{"number":8}]}]}]}"""),
            ScrobbleTarget.history(all, Tracker.Simkl, null),
        )
        assertNull(all.single().body(Tracker.Trakt))
        assertEquals(json("""{"anime":{"ids":{"kitsu":42}},"episode":{"season":1,"number":8}}"""), all.single().body(Tracker.Simkl))
    }

    /** The addon counts the entry from 1; IMDb has it as the show's second season. */
    @Test fun anAnimesEpisodeIsWhereItAiredForTraktAndItsEntrysForSimkl() {
        val anime = Meta(id = "kitsu:42", type = "series", name = "Anime", imdb_id = "tt7", videos = listOf(Video(id = "kitsu:42:3", season = 1, episode = 3, imdbSeason = 2, imdbEpisode = 5)))
        val all = ScrobbleTarget.marked(anime, listOf(1 to 3))
        assertEquals(json("""{"shows":[{"ids":{"imdb":"tt7"},"seasons":[{"number":2,"episodes":[{"number":5}]}]}]}"""), ScrobbleTarget.history(all, Tracker.Trakt, null))
        assertEquals(json("""{"shows":[{"ids":{"kitsu":42},"seasons":[{"number":1,"episodes":[{"number":3}]}]}]}"""), ScrobbleTarget.history(all, Tracker.Simkl, null))
        assertEquals(json("""{"show":{"ids":{"imdb":"tt7"}},"episode":{"season":2,"number":5}}"""), all.single().body(Tracker.Trakt))
        assertNull("nobody says which show", ScrobbleTarget.marked(anime.copy(imdb_id = null), listOf(1 to 3)).single().body(Tracker.Trakt))
    }

    @Test fun eachConnectedTrackerIsToldOnce() = runBlocking {
        val sent = mutableListOf<Pair<String, JsonObject>>()
        val trackers = Trackers(FakePrefs(), "t", { "me" }, { r ->
            sent += r.url.encodedPath to json(Buffer().also { r.body!!.writeTo(it) }.readUtf8()); 201 to "{}"
        })
        trackers.addWatched("me", ScrobbleTarget.marked(show, listOf(1 to 1)))
        assertTrue("nobody signed in", sent.isEmpty())
        val later = System.currentTimeMillis() + 30L * 86_400_000
        trackers.save("me", Tracker.Trakt, TrackerSession("a", "r", later, "ann"))
        trackers.save("me", Tracker.Simkl, TrackerSession("b", "r", later, "ann"))
        trackers.addWatched("me", ScrobbleTarget.marked(show, listOf(1 to 1)))
        assertEquals(listOf("/sync/history", "/sync/history"), sent.map { it.first })
        assertTrue("watched_at" !in sent[0].second.toString() && "watched_at" in sent[1].second.toString())
    }
}
