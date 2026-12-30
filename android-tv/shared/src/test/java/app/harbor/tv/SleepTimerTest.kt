package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SleepTimerTest {
    @Test fun stepsThroughTimesThenEpisodesForASeries() {
        val t = SleepTimer()
        val labels = (1..8).map { t.next(episodic = true, now = 0); t.mode.label }
        assertEquals(listOf("15 min", "30 min", "45 min", "1 hr", "2 hr", "End of episode", "End of next episode", "Off"), labels)
    }

    @Test fun aFilmHasNoEpisodeChoices() {
        val t = SleepTimer()
        val labels = (1..6).map { t.next(episodic = false, now = 0); t.mode.label }
        assertEquals(listOf("15 min", "30 min", "45 min", "1 hr", "2 hr", "Off"), labels)
    }

    @Test fun aTimeIsDueOnceAndThenOff() {
        val t = SleepTimer()
        t.next(episodic = false, now = 0)
        assertFalse(t.due(now = 14 * 60_000L))
        assertTrue(t.due(now = 15 * 60_000L))
        assertEquals(SleepTimer.Off, t.mode)
        assertFalse(t.due(now = 16 * 60_000L))
    }

    @Test fun endOfNextEpisodeLetsOneEndPass() {
        val t = SleepTimer()
        t.mode = SleepTimer.Episodes(2)
        assertFalse(t.episodeEnded())
        assertEquals(SleepTimer.Episodes(1), t.mode)
        assertTrue(t.episodeEnded())
        assertEquals(SleepTimer.Off, t.mode)
    }

    @Test fun anEpisodeEndDoesNothingToATime() {
        val t = SleepTimer()
        t.next(episodic = true, now = 0)
        assertFalse(t.episodeEnded())
        assertEquals("15 min", t.mode.label)
    }
}
