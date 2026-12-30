package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The episode a show's page opens on. */
class OpeningEpisodeTest {
    private val now = isoMs("2026-12-22T00:00:00.000Z")
    private val hour = 3_600_000L
    private fun ep(s: Int, e: Int, released: String? = "2020-01-01T00:00:00.000Z", show: String = "tt1") = Video(id = "$show:$s:$e", season = s, episode = e, released = released)
    private val show = (1..3).map { ep(1, it) } + (1..3).map { ep(2, it) }
    private fun at(video: String, share: Double, id: String = "tt1", flagged: Int = 0) =
        LibItem(id, "Show", "series", state = LibState(timeOffset = (hour * share).toLong(), duration = hour, video_id = video, flaggedWatched = flagged))

    private fun open(watched: Set<String> = emptySet(), asked: String? = null, place: LibItem? = null, last: LibItem? = place, list: List<Video> = show) =
        openingEpisode(list, watched, asked, place, last, now)?.let { "${it.episode.key}${if (it.resume) " resume" else ""}" }

    /** Addons tell a day alone as midnight UTC: in New York that is the evening before. */
    @Test fun aDayAloneBeginsAtMidnightHere() {
        val york = java.time.ZoneId.of("America/New_York")
        val tokyo = java.time.ZoneId.of("Asia/Tokyo")
        for (day in listOf("2026-12-25", "2026-12-25T00:00:00.000Z", "2026-12-25T00:00Z")) {
            assertEquals(isoMs("2026-12-25T05:00:00Z"), ep(1, 1, day).outAt(york))
            assertEquals(isoMs("2026-12-24T15:00:00Z"), ep(1, 1, day).outAt(tokyo))
        }
        assertEquals(isoMs("2026-12-25T02:30:00Z"), ep(1, 1, "2026-12-25T02:30:00.000Z").outAt(york))
        assertEquals(0L, ep(1, 1, null).outAt(york))
        assertEquals(0L, ep(1, 1, "soon").outAt(york))
    }

    @Test fun aNewShowOpensAtItsStart() = assertEquals("1:1", open())

    @Test fun theOnePartWayIsCarriedOnWith() {
        assertEquals("2:1 resume", open(setOf("1:1"), place = at("tt1:2:1", 0.4)))
        // Ticked at 70% already, but still part-way: Continue Watching holds it, so does the page.
        assertEquals("1:2 resume", open(setOf("1:1", "1:2"), place = at("tt1:1:2", 0.8)))
    }

    @Test fun afterAFinishedEpisodeComesTheNextUnwatched() {
        assertEquals("1:3", open(setOf("1:1", "1:2"), last = at("tt1:1:2", 0.0)))
        // Across the season's end, and past ones seen already.
        assertEquals("2:2", open(setOf("1:3", "2:1"), last = at("tt1:1:3", 0.0)))
    }

    @Test fun anEpisodeStoppedShortIsNotPassedOver() = assertEquals("1:2", open(setOf("1:1"), last = at("tt1:1:2", 0.0)))

    @Test fun withNothingLeftAheadTheFirstMissedOneIsNext() =
        assertEquals("1:2", open(setOf("1:1", "1:3", "2:1", "2:2", "2:3"), last = at("tt1:2:3", 0.0)))

    @Test fun ticksWithoutALastPlaceStillCount() = assertEquals("1:3", open(setOf("1:1", "1:2")))

    @Test fun episodesNotOutYetWait() {
        val airing = show + ep(2, 4, "2026-12-29T00:00:00.000Z") + ep(2, 5, "2027-01-05")
        val seen = show.map { it.key }.toSet()
        assertEquals("2:3", open(seen, last = at("tt1:2:3", 0.0), list = airing))
        assertEquals("1:1", open(seen, list = airing))
        // One without a date is taken to be out.
        assertEquals("2:4", open(seen, last = at("tt1:2:3", 0.0), list = show + ep(2, 4, null)))
    }

    @Test fun theOneAskedForWins() {
        assertEquals("2:1", open(place = at("tt1:1:2", 0.4), asked = "tt1:2:1"))
        assertEquals("1:2 resume", open(place = at("tt1:1:2", 0.4), asked = "tt1:1:2"))
        // Watched since the page was opened for it: on to the next.
        assertEquals("2:2", open(setOf("2:1"), last = at("tt1:2:1", 0.0), asked = "tt1:2:1"))
    }

    @Test fun animeWithoutCloudTicksGoesOnToo() {
        val anime = (1..3).map { ep(1, it, show = "kitsu:5").copy(id = "kitsu:5:$it") }
        assertEquals("1:3", open(last = at("kitsu:5:2", 0.0, id = "kitsu:5", flagged = 1), list = anime))
        assertEquals("1:2", open(last = at("kitsu:5:2", 0.0, id = "kitsu:5"), list = anime))
    }

    @Test fun aPlaceUnderAnotherCatalogsIdIsTheSameEpisode() =
        assertEquals("1:2 resume", open(place = at("tmdb:9:1:2", 0.4, id = "tmdb:9")))

    @Test fun noEpisodesNoOpening() = assertNull(open(list = emptyList()))

    @Test fun aSeasonIsEnteredWhereItIsUnwatched() {
        val second = show.filter { it.season == 2 }
        assertEquals(1, landingIn(second, show[4], emptySet(), now))
        assertEquals(1, landingIn(second, show[0], setOf("2:1"), now))
        assertEquals(0, landingIn(second, show[0], setOf("2:1", "2:2", "2:3"), now))
    }
}
