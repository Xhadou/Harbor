package app.harbor.phone

import app.harbor.phone.look.MenuItem
import app.harbor.phone.pages.home.ContinueCards
import app.harbor.phone.pages.home.releasedEpisodes
import app.harbor.tv.LibItem
import app.harbor.tv.LibState
import app.harbor.tv.Meta
import app.harbor.tv.NewEpisode
import app.harbor.tv.Video
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ContinueCardsTest {
    private val film = LibItem("tt1", "Film", "movie", state = LibState(timeOffset = 600_000, duration = 6_000_000, video_id = "tt1"))
    private val show = LibItem("tt2", "Show", "series", state = LibState(timeOffset = 600_000, duration = 1_320_000, video_id = "tt2:2:4", season = 2, episode = 4))

    private inner class Deeds(val may: Boolean = true) : ContinueCards.Deeds {
        val done = ArrayList<String>()
        override fun mayPlay(item: LibItem) = may
        override fun resume(item: LibItem) { done += "resume ${item._id}" }
        override fun sources(item: LibItem) { done += "sources ${item._id}" }
        override fun open(item: LibItem) { done += "open ${item._id}" }
        override fun remove(item: LibItem) { done += "remove ${item._id}" }
        override fun play(e: NewEpisode) { done += "play ${e.key}" }
        override fun open(e: NewEpisode) { done += "open ${e.key}" }
        override fun dismiss(all: List<NewEpisode>) { done += "dismiss ${all.joinToString { it.key }}" }
        override fun titleMenu(title: Meta) = listOf(MenuItem.Deed("Mark as watched") { done += "watched ${title.id}" })
        override fun trailer(title: Meta): MenuItem? = null
    }

    private fun words(menu: List<MenuItem>) = menu.map { (it as? MenuItem.Deed)?.words ?: "-" }

    @Test fun whatACardSays() {
        assertEquals("1h 30m left", ContinueCards.line(film, 0))
        assertEquals("S2 E4 · 12m left", ContinueCards.line(show, 0))
        assertEquals("S2 E4 · Up Next", ContinueCards.line(show.copy(upNext = true), 0))
        // A tracker says how far, not how long.
        assertEquals("S2 E4", ContinueCards.line(show.copy(from = "trakt"), 0))
    }

    @Test fun whereItBegins() {
        assertEquals(600_000L, ContinueCards.startMs(show, carriesOn = true))
        assertNull(ContinueCards.startMs(show, carriesOn = false))
        assertNull(ContinueCards.startMs(show.copy(upNext = true), carriesOn = true))
        assertNull(ContinueCards.startMs(show.copy(state = LibState(timeOffset = 3_000, duration = 9_000)), carriesOn = true))
    }

    @Test fun everyLineOfTheMenuDoesWhatItSays() {
        val d = Deeds()
        val menu = ContinueCards.menu(show, d)
        assertEquals(listOf("Resume", "Choose another source", "View details", "-", "Mark as watched", "-", "Remove from Continue Watching"), words(menu))
        menu.filterIsInstance<MenuItem.Deed>().forEach { it.go() }
        assertEquals(listOf("resume tt2", "sources tt2", "open tt2", "watched tt2", "remove tt2"), d.done)
        assertEquals("Play", words(ContinueCards.menu(show.copy(upNext = true), d)).first())
    }

    @Test fun whatWaitsForItsDayCantBePlayed() {
        val menu = ContinueCards.menu(show, Deeds(may = false)).filterIsInstance<MenuItem.Deed>()
        assertEquals(listOf(false, false, true, true, true), menu.map { it.enabled })
    }

    @Test fun newEpisodesAreDismissedOneByOneOrAll() {
        fun new(n: Int) = NewEpisode("tt2:1:$n", "tt2", "Show", "tt2:1:$n", 1, n, "", null, null, 0)
        val d = Deeds()
        assertEquals(listOf("Play", "View details", "-", "Dismiss"), words(ContinueCards.menu(new(1), listOf(new(1)), d)))
        val menu = ContinueCards.menu(new(1), listOf(new(1), new(2)), d).filterIsInstance<MenuItem.Deed>()
        menu.takeLast(2).forEach { it.go() }
        assertEquals(listOf("dismiss tt2:1:1", "dismiss tt2:1:1, tt2:1:2"), d.done)
    }

    @Test fun onlyWhatIsOutCounts() {
        val videos = listOf(
            Video(id = "0", season = 0, episode = 1), Video(id = "1", season = 1, episode = 1, released = "2020-01-01T00:00:00.000Z"),
            Video(id = "2", season = 1, episode = 2), Video(id = "3", season = 1, episode = 3, released = "2999-01-01T00:00:00.000Z"),
        )
        assertEquals(listOf("1", "2"), releasedEpisodes(videos, System.currentTimeMillis()).map { it.id })
    }
}
