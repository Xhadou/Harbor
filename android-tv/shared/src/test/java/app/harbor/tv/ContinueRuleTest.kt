package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Mac's movieDoneWith (src/lib/stremio.ts), so a film leaves Continue Watching on both apps alike. */
class ContinueRuleTest {
    private val hour = 3_600_000L

    @Test fun aFilmPastNinetyPercentIsDone() {
        assertTrue(movieDoneWith((hour * 0.9).toLong(), hour, flaggedWatched = false))
        assertTrue(movieDoneWith((hour * 0.97).toLong(), hour, flaggedWatched = true))
    }

    @Test fun aPositionIsFinishedFromNinetyPercent() {
        assertTrue(positionFinished((hour * 0.91).toLong(), hour))
        assertTrue(positionFinished((hour * 0.9).toLong(), hour))
        assertFalse(positionFinished((hour * 0.89).toLong(), hour))
        assertFalse(positionFinished(60_000, 0))
    }

    @Test fun aFilmAtNinetyOnePercentIsDone() {
        assertTrue(movieDoneWith((hour * 0.91).toLong(), hour, flaggedWatched = false))
    }

    @Test fun aFilmPlayedHalfwayStays() {
        assertFalse(movieDoneWith(hour / 2, hour, flaggedWatched = false))
    }

    @Test fun aFilmMarkedWatchedUnderSeventyPercentIsDone() {
        assertTrue(movieDoneWith((hour * 0.3).toLong(), hour, flaggedWatched = true))
        assertTrue(movieDoneWith((hour * 0.69).toLong(), hour, flaggedWatched = true))
    }

    @Test fun aFilmMarkedWatchedBetweenSeventyAndNinetyStays() {
        assertFalse(movieDoneWith((hour * 0.7).toLong(), hour, flaggedWatched = true))
        assertFalse(movieDoneWith((hour * 0.85).toLong(), hour, flaggedWatched = true))
    }

    @Test fun withoutADurationOnlyTheMarkCounts() {
        assertTrue(movieDoneWith(60_000, 0, flaggedWatched = true))
        assertFalse(movieDoneWith(60_000, 0, flaggedWatched = false))
    }

    private fun item(type: String, offset: Long, flagged: Int, removed: Boolean = false, temp: Boolean = false) =
        LibItem("tt1", "Title", type, removed = removed, temp = temp, state = LibState(timeOffset = offset, duration = hour, flaggedWatched = flagged))

    @Test fun theLibraryKeepsAPartPlayedFilmOnTheRow() {
        assertTrue(item("movie", hour / 2, 0).inProgress(null))
    }

    @Test fun theLibraryDropsAFilmMarkedWatchedWithLittleProgress() {
        assertFalse(item("movie", hour / 4, 1).inProgress(null))
    }

    @Test fun theLibraryDropsAFilmAtNinetyPercent() {
        assertFalse(item("movie", (hour * 0.91).toLong(), 0).inProgress(null))
    }

    @Test fun theLibraryKeepsAFilmMarkedWatchedAtEightyPercent() {
        assertTrue(item("movie", (hour * 0.8).toLong(), 1).inProgress(null))
    }

    @Test fun anEpisodeCardIsNotJudgedByTheFilmRule() {
        assertTrue(item("series", hour / 4, 1).inProgress(null))
        assertEquals(false, item("series", (hour * 0.96).toLong(), 0).inProgress(null))
    }

    @Test fun aFilmWithNoPlaceSavedIsNotOnTheRow() {
        assertFalse(item("movie", 0, 0).inProgress(null))
    }
}
