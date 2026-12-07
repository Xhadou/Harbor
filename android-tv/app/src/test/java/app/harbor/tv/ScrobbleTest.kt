package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ScrobbleTest {
    @Test fun targets() {
        assertEquals(ScrobbleTarget("tt0080684", null, movie = true), ScrobbleTarget.of("movie", "tt0080684", "tt0080684"))
        assertEquals(ScrobbleTarget(null, 11L, movie = true), ScrobbleTarget.of("movie", "tmdb:movie:11", "tmdb:movie:11"))
        assertEquals(ScrobbleTarget("tt0903747", null, movie = false, season = 2, episode = 5), ScrobbleTarget.of("series", "tt0903747", "tt0903747:2:5"))
        assertNull(ScrobbleTarget.of("series", "kitsu:1", "kitsu:1:3"))
        assertNull(ScrobbleTarget.of("series", "tt0903747", "tt0903747"))
    }

    private fun run(block: Scrobbler.() -> Unit): List<String> {
        val sent = mutableListOf<String>()
        Scrobbler { a, p -> sent += "$a ${p.toInt()}" }.block()
        return sent
    }

    @Test fun playPauseLeave() {
        val dur = 3_600_000L
        assertEquals(listOf("start 10", "pause 20", "start 20", "pause 50"), run {
            playing(360_000, dur); paused(720_000, dur); playing(720_000, dur); finished(1_800_000, dur); finished(1_800_000, dur)
        })
    }

    @Test fun watchedAtNinety() {
        val dur = 3_600_000L
        assertEquals(listOf("start 0", "stop 100"), run { playing(0, dur); finished(3_300_000, dur); finished(3_600_000, dur) })
        // Paused past 90% and then left: still marked watched.
        assertEquals(listOf("start 0", "pause 95", "stop 100"), run { playing(0, dur); paused(3_420_000, dur); finished(3_420_000, dur) })
    }

    @Test fun clipsAndUnplayedAreNotSent() {
        assertEquals(emptyList<String>(), run { playing(0, 100_000); finished(100_000, 100_000) })
        assertEquals(emptyList<String>(), run { finished(3_500_000, 3_600_000) })
    }
}
