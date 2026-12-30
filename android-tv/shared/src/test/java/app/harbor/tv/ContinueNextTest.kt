package app.harbor.tv

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Continue Watching past the end of an episode, as the Mac's ContinueRule.swift and ContinueNext.swift have it. */
class ContinueNextTest {
    private val now = isoMs("2026-12-29T00:00:00.000Z")
    private val hour = 3_600_000L
    private val day = 86_400_000L

    private fun show(id: String = "tt1", video: String? = "$id:1:2", daysAgo: Long = 1, offset: Long = 0, reached: Long = hour, flagged: Int = 1, type: String = "series", removed: Boolean = false, temp: Boolean = false) =
        LibItem(id, "Show", type, removed = removed, temp = temp, _mtime = isoOf(now - daysAgo * day),
            state = LibState(timeOffset = offset, duration = hour, video_id = video, flaggedWatched = flagged, lastWatched = isoOf(now - daysAgo * day), timeWatched = reached))

    private fun ep(s: Int, e: Int, released: String? = "2020-01-01T00:00:00.000Z") = Video(id = "tt1:$s:$e", season = s, episode = e, released = released)
    private val list = (1..3).map { ep(1, it) } + (1..2).map { ep(2, it) }

    // ---- finished lately

    @Test fun aShowFinishedYesterdayIsStillOn() = assertTrue(show().finishedLately(now))

    @Test fun afterFortyFiveDaysItIsNot() {
        assertTrue(show(daysAgo = 44).finishedLately(now))
        assertFalse(show(daysAgo = 45).finishedLately(now))
    }

    @Test fun oneTakenOffPartWayStaysOff() {
        assertFalse(show(reached = hour / 2).finishedLately(now))
        assertFalse(show(flagged = 0).finishedLately(now))
        // Unless that is where the profile says an episode is over.
        assertTrue(show(reached = hour / 2).finishedLately(now, point = 0.5))
    }

    @Test fun filmsPlacesAndRemovedShowsAreNotFinishedShows() {
        assertFalse(show(type = "movie").finishedLately(now))
        assertFalse(show(offset = 60_000).finishedLately(now))
        assertFalse(show(video = null).finishedLately(now))
        assertFalse(show(removed = true).finishedLately(now))
        // Watched without being in the library.
        assertTrue(show(removed = true, temp = true).finishedLately(now))
    }

    // ---- still going

    @Test fun aFilmSeenToItsEndAtATrackerIsNotGoing() {
        fun at(share: Int, type: String) = LibItem("tt9", "A", type, state = LibState(timeOffset = hour * share / 100, duration = hour))
        for (inCloud in listOf(true, false)) {
            assertTrue(stillGoing(at(89, "movie"), inCloud, null))
            assertFalse(stillGoing(at(95, "movie"), inCloud, null))
            assertFalse(stillGoing(at(80, "movie"), inCloud, 0.8))
        }
        // A profile's own list keeps an episode until 92 %.
        assertTrue(stillGoing(at(91, "series"), false, null))
        assertFalse(stillGoing(at(92, "series"), false, null))
        assertTrue(stillGoing(at(94, "series"), true, null))
    }

    // ---- the next episode

    private fun next(at: String = "tt1:1:2", watched: Set<String> = emptySet(), episodes: List<Video> = list, anime: Boolean = false, id: String = "tt1") =
        episodeAfter(show(id, at), episodes, watched, now, anime)?.key

    @Test fun theNextUnwatchedEpisodeFollows() {
        assertEquals("1:3", next())
        assertEquals("2:1", next(at = "tt1:1:3"))
        assertEquals("2:2", next(at = "tt1:1:3", watched = setOf("2:1")))
    }

    @Test fun watchedAheadIntoALaterSeasonTheOneRightAfterIsStillNext() = assertEquals("1:3", next(watched = setOf("1:3")))

    @Test fun withNothingFurtherThereIsNoCard() {
        assertNull(next(at = "tt1:2:2"))
        assertNull(next(at = "tt1:9:9"))
        assertNull(next(episodes = emptyList()))
    }

    @Test fun anEpisodeNotOutYetWaits() {
        assertNull(next(at = "tt1:2:2", episodes = list + ep(2, 3, "2027-01-05T00:00:00.000Z")))
        assertNull(next(at = "tt1:2:2", episodes = list + ep(2, 3, "2027-01-05")))
        assertEquals("2:3", next(at = "tt1:2:2", episodes = list + ep(2, 3, "2026-12-28")))
        assertEquals("2:3", next(at = "tt1:2:2", episodes = list + ep(2, 3, null)))
        // A season without a date is only a placeholder.
        assertNull(next(at = "tt1:2:2", episodes = list + ep(3, 1, null)))
    }

    @Test fun animeWithoutDatesGoesByTheLastOneOut() {
        val anime = (1..4).map { Video(id = "kitsu:5:$it", season = 1, episode = it, released = if (it == 3) "2026-12-01T00:00:00.000Z" else null) }
        assertEquals("1:2", next("kitsu:5:1", episodes = anime, anime = true, id = "kitsu:5"))
        assertNull(next("kitsu:5:3", episodes = anime, anime = true, id = "kitsu:5"))
    }

    @Test fun specialsFollowSpecials() {
        val all = listOf(ep(0, 1), ep(0, 2)) + list
        assertEquals("0:2", next("tt1:0:1", episodes = all))
        assertEquals("1:3", next("tt1:1:2", episodes = all))
    }

    @Test fun anEpisodeUnderAnotherIdGoesByItsNumber() =
        assertEquals("1:3", next("tmdb:9:1:2", id = "tmdb:9"))

    @Test fun theMovedCardHasNoPlaceOfItsOwn() {
        val card = show(offset = (hour * 0.97).toLong()).movedTo(list[2])
        assertTrue(card.upNext)
        assertEquals("tt1:1:3", card.state!!.video_id)
        assertEquals(0f, card.progress)
        assertFalse(card.inProgress(null))
        assertEquals("S1 · E3", episodeLabel(card))
        assertEquals(show()._mtime, card._mtime)
    }

    // ---- the row

    @Test fun theRowKeepsItsOrderAndDropsWhatIsOver() = runTest {
        val a = show("a", offset = hour / 2); val b = show("b"); val c = show("c"); val d = show("d", offset = hour / 3)
        val asked = ArrayList<String>()
        val row = continueRow(listOf(a, b, c, d), { it.inProgress(null) }) { done -> asked += done.map { it._id }; mapOf("b" to b.movedTo(list[2])) }
        assertEquals(listOf("a", "b", "d"), row.map { it._id })
        assertEquals(listOf("b", "c"), asked)
        assertTrue(row[1].upNext)
    }

    @Test fun aFullRowAsksNoFurther() = runTest {
        var asked = 0
        val going = (1..24).map { show("g$it", offset = hour / 2) }
        val row = continueRow(going + show("z"), { it.inProgress(null) }) { asked++; emptyMap() }
        assertEquals(CONTINUE_MAX, row.size)
        assertEquals(0, asked)
    }

    @Test fun oneOfEachTitleUnderItsLatestId() {
        val names = mapOf("tmdb:tv:9" to "tt1")
        val old = show("tmdb:tv:9", "tmdb:tv:9:1:1", daysAgo = 9, offset = hour / 2)
        val name = { id: String -> names[id] ?: id }
        assertEquals(listOf("tt1"), oneOfEach(listOf(show(), old), listOf(show(), old), name).map { it._id })
        // An older place under its other id is not a reason to show it again.
        val done = show("tmdb:tv:9", "tmdb:tv:9:1:2", daysAgo = 1, offset = hour)
        val part = show(daysAgo = 9, offset = hour / 2)
        assertEquals(emptyList<String>(), oneOfEach(listOf(part), listOf(part, done), name).map { it._id })
        // A film and a show may share a number.
        assertEquals(2, oneOfEach(listOf(show("tmdb:9"), show("tmdb:9", type = "movie")), emptyList(), name).size)
    }

    @Test fun aPlaceTheVaultDoesNotHoldYetCounts() {
        val stored = show(daysAgo = 3, offset = hour / 4)
        val newer = show(daysAgo = 0, offset = hour / 2)
        assertEquals(listOf(newer), withPlaces(listOf(stored), listOf(newer), true) { null })
        assertEquals(listOf(stored), withPlaces(listOf(stored), listOf(show(daysAgo = 5, offset = hour)), true) { null })
        val over = show(daysAgo = 0, offset = hour)
        assertEquals(listOf(over), withPlaces(listOf(stored), listOf(over), true) { null })
        assertEquals(emptyList<LibItem>(), withPlaces(listOf(stored), listOf(over), false) { null })
        assertEquals(emptyList<LibItem>(), withPlaces(emptyList(), listOf(show(daysAgo = 0, offset = hour, type = "movie")), true) { null })
    }

    @Test fun timesAreReadAsBefore() {
        assertEquals(1_577_836_800_000L, isoMs("2020-01-01T00:00:00.000Z"))
        assertEquals(1_577_836_800_000L, isoMs("2020-01-01T00:00:00Z"))
        assertEquals(1_577_836_800_123L, isoMs("2020-01-01T00:00:00.123456789Z"))
        assertEquals(0L, isoMs("2020-01-01"))
        assertEquals(0L, isoMs(""))
    }
}
