package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Home's New episodes and Coming soon, from the shows the profile watched last (the Mac's NewEpisodes.swift). */
class NewEpisodesTest {
    private val now = isoMs("2026-12-29T00:00:00.000Z")
    private val day = 86_400_000L

    private fun show(id: String, daysAgo: Long, type: String = "series", removed: Boolean = false, temp: Boolean = false) =
        LibItem(id, "Show $id", type, removed = removed, temp = temp, state = LibState(lastWatched = isoOf(now - daysAgo * day)))
    private fun ep(s: Int, e: Int, daysAgo: Long) = Video(id = "x:$s:$e", season = s, episode = e, released = isoOf(now - daysAgo * day))
    private fun page(vararg v: Video) = ShowPage(v.toList(), null, emptyList())
    private fun found(shows: List<LibItem>, pages: Map<String, ShowPage>, watched: Set<String> = emptySet()) =
        NewEpisodes.find(shows, pages, now) { _, _ -> watched }.map { it.key }

    @Test fun theShowsWatchedLastComeFirst() =
        assertEquals(listOf("tt2", "tt3", "tt1"), NewEpisodes.followed(listOf(show("tt1", 9), show("tt2", 1), show("tt3", 5))).map { it._id })

    @Test fun fortyShowsAreFollowed() {
        val all = (1..60).map { show("tt$it", it.toLong()) }.shuffled(java.util.Random(1))
        assertEquals((1..40).map { "tt$it" }, NewEpisodes.followed(all).map { it._id })
    }

    @Test fun filmsOtherCatalogsAndRemovedShowsAreNot() {
        val all = listOf(show("tt1", 1, type = "movie"), show("kitsu:1", 1), show("tt2", 1, removed = true), LibItem("tt4", type = "series"))
        assertTrue(NewEpisodes.followed(all).isEmpty())
        // Watched without being in the library.
        assertEquals(1, NewEpisodes.followed(listOf(show("tt3", 1, removed = true, temp = true))).size)
    }

    @Test fun anEpisodeOutSinceTheShowWasWatchedIsNew() =
        assertEquals(listOf("tt1:1:3"), found(listOf(show("tt1", 10)), mapOf("tt1" to page(ep(1, 2, 12), ep(1, 3, 5), ep(1, 4, -2)))))

    @Test fun oneSeenOnAnotherDeviceIsNot() =
        assertEquals(listOf("tt1:1:4"), found(listOf(show("tt1", 10)), mapOf("tt1" to page(ep(1, 3, 5), ep(1, 4, 2))), watched = setOf("1:3")))

    @Test fun afterFortyFiveDaysItIsNoLongerNew() =
        assertTrue(found(listOf(show("tt1", 90)), mapOf("tt1" to page(ep(1, 3, 46)))).isEmpty())

    @Test fun theNewestComesFirstWhateverTheShow() =
        assertEquals(listOf("tt2:1:1", "tt1:1:3"), found(listOf(show("tt1", 10), show("tt2", 20)), mapOf("tt1" to page(ep(1, 3, 5)), "tt2" to page(ep(1, 1, 1)))))

    @Test fun aShowWhosePageDidNotComeIsLeftOut() = assertTrue(found(listOf(show("tt1", 10)), emptyMap()).isEmpty())

    @Test fun eachShowsNextEpisodeIsComingSoon() {
        val pages = mapOf("tt1" to page(ep(1, 5, -9), ep(1, 4, -2), ep(1, 3, 5)), "tt2" to page(ep(2, 1, -1)), "tt3" to page(ep(1, 1, -40)))
        val shows = listOf(show("tt1", 1), show("tt2", 1), show("tt3", 1), show("tt1", 1))
        assertEquals(listOf("tt2:2:1", "tt1:1:4"), NewEpisodes.upcoming(shows, pages, now).map { it.key })
    }
}
