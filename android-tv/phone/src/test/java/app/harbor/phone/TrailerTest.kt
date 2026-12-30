package app.harbor.phone

import app.harbor.phone.pages.trailers.Patience
import app.harbor.phone.pages.trailers.TrailerLeave
import app.harbor.phone.pages.trailers.TrailerSpot
import app.harbor.phone.pages.trailers.TrailerStage
import app.harbor.phone.pages.trailers.trailerStart
import app.harbor.tv.TrailerMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TrailerTest {
    @Test fun oneStartsByItselfOnlyWhereNothingSpeaksAgainstIt() {
        assertTrue(TrailerLeave().given)
        assertEquals(TrailerMode.Muted, TrailerLeave().mode)
        listOf(
            TrailerLeave(mode = TrailerMode.Off), TrailerLeave(free = false), TrailerLeave(free = false, online = false, mobile = true),
            TrailerLeave(child = true), TrailerLeave(saving = true), TrailerLeave(calling = true), TrailerLeave(film = true),
            TrailerLeave(free = false, mobile = true, spent = true), TrailerLeave(rests = false), TrailerLeave(still = true), TrailerLeave(spoken = true),
        ).forEach { assertFalse("$it", it.given) }
        assertTrue(TrailerLeave(free = false, mobile = true).given)
        assertTrue(TrailerLeave(spent = true).given)
    }

    @Test fun aTrailerThatStandsStillIsWaitedForOnlySoLong() {
        val first = Patience().anew(0)
        assertFalse(first.goesOn(0, false, 5_000))
        assertFalse(first.isOver(10_000))
        assertTrue(first.isOver(10_001))
        val midway = Patience().anew(0)
        assertTrue(midway.goesOn(500, false, 1_000))
        assertTrue(midway.begun)
        assertFalse(midway.isOver(16_000))
        assertTrue(midway.isOver(16_001))
        // Paused by hand, it is left alone.
        assertTrue(midway.goesOn(500, true, 60_000))
        assertFalse(midway.isOver(60_001))
    }

    @Test fun theRatingsCardIsSkippedOnlyWhereThereIsTime() {
        assertEquals(7_000L, trailerStart(120_000))
        assertEquals(0L, trailerStart(27_000))
    }

    @Test fun aPressedOneWinsAndOneSeenIsNotPlayedAgain() {
        val spot = TrailerSpot("page", "tt1")
        assertTrue(TrailerStage.mayStart(spot))
        TrailerStage.drop()
        assertFalse(TrailerStage.mayStart(spot))
        TrailerStage.free()
        TrailerStage.saw("tt1")
        assertFalse(TrailerStage.mayStart(spot))
        TrailerStage.again("tt1")
        assertTrue(TrailerStage.mayStart(spot))
    }
}
