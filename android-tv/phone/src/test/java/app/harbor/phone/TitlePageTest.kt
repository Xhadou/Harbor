package app.harbor.phone

import app.harbor.core.library.WatchedWriter
import app.harbor.core.library.WatchingDesk
import app.harbor.core.titles.TitleScore
import app.harbor.phone.pages.title.MainAct
import app.harbor.phone.pages.title.Spoiler
import app.harbor.phone.pages.title.playsBy
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TitlePageTest {
    private val second = Video(id = "tt1:1:2", season = 1, episode = 2)

    @Test fun `the main button for new, begun, next episode and unreleased`() {
        assertEquals("Play", MainAct.of(film = true, episode = null, begun = false).words)
        assertEquals("Resume", MainAct.of(film = true, episode = second, begun = true).words)
        assertEquals("Play S1 E2", MainAct.of(film = false, episode = second, begun = false).words)
        assertEquals("Resume S1 E2", MainAct.of(film = false, episode = second, begun = true).words)
        val soon = MainAct.of(film = true, episode = null, begun = false, upcoming = true, soon = "In 3 days")
        assertEquals("Upcoming · In 3 days", soon.words)
        assertEquals(true, soon.asks)
    }

    @Test fun `scores stand in the iPhone's order`() {
        assertEquals("imdb rt letterboxd", TitleScore.order(movie = true, anime = false).take(3).joinToString(" ") { it.name })
        assertEquals("mal imdb rt", TitleScore.order(movie = false, anime = true).take(3).joinToString(" ") { it.name })
    }

    @Test fun `a season, up to here and all released are one write each`() = runTest {
        val writes = mutableListOf<List<Pair<Int, Int>>>()
        val desk = WatchingDesk(object : WatchedWriter {
            override suspend fun episodes(m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean) = writes.add(episodes)
            override suspend fun film(m: Meta, on: Boolean) = true
            override suspend fun forgetPlace(ids: List<String>, dropped: Boolean) = true
        })
        val videos = (1..2).flatMap { s -> (1..3).map { e -> Video(id = "$s:$e", season = s, episode = e, released = "2020-01-0${e}T00:00:00.000Z") } }
        val show = Meta(id = "tt1", type = "series", videos = videos)
        desk.season(show, 1, true)
        desk.upTo(show, videos[4])
        desk.allReleased(show)
        assertEquals(listOf(3, 5, 6), writes.map { it.size })
    }

    @Test fun `spoilers are hidden as set`() {
        val on = setOf("hideSpoilers", "spoilerHideTitles", "spoilerSkipNext")
        assertEquals(Spoiler(title = true), Spoiler.of(watched = false, next = false) { it in on })
        assertEquals(Spoiler(), Spoiler.of(watched = false, next = true) { it in on })
        assertEquals(Spoiler(), Spoiler.of(watched = true, next = false) { it in on })
    }

    @Test fun `play opens the list when nothing is picked by itself`() {
        assertNull(playsBy { false })
        assertEquals(true, playsBy { it == "instantPlay" }?.best)
    }
}
