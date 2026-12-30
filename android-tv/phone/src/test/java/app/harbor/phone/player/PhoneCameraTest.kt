package app.harbor.phone.player

import app.harbor.core.playback.FilmCamera
import app.harbor.core.playback.FilmPicture
import app.harbor.phone.player.PhoneCamera.Spare
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the phone can spare for pictures over the timeline. */
class PhoneCameraTest {
    private class Asked : FilmCamera {
        override val taken = emptyFlow<FilmPicture>()
        var prepared = false; var places = emptyList<Double>(); var duration: Double? = null; var picture: Double? = null
        override suspend fun prepare() { prepared = true }
        override suspend fun picture(at: Double) { picture = at }
        override suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int) { this.places = places; this.duration = duration }
        override fun place(seconds: Double) = seconds + 1
        override fun stop() {}
    }

    @Test fun onWiFiTheWholeFilmIsCovered() = runBlocking {
        val asked = Asked(); val camera = PhoneCamera(asked, false) { Spare.All }
        camera.prepare()
        assertTrue(asked.prepared)
        camera.prefetch(listOf(5.0, 15.0), false, 7200.0, 2)
        assertEquals(listOf(5.0, 15.0), asked.places); assertEquals(7200.0, asked.duration!!, 0.0)
        assertEquals(6.0, camera.place(5.0), 0.0)
    }

    @Test fun onMobileDataOnlyTheFingerCounts() = runBlocking {
        val asked = Asked(); val camera = PhoneCamera(asked, false) { Spare.Finger }
        camera.prepare()
        assertFalse(asked.prepared)
        camera.prefetch(listOf(5.0, 15.0, 25.0), false, 7200.0, 2)
        assertTrue(asked.places.isEmpty())
        camera.prefetch(listOf(5.0, 15.0, 25.0), true, 7200.0, 2)
        assertEquals(listOf(5.0, 15.0), asked.places); assertNull(asked.duration)
        camera.picture(9.0)
        assertEquals(9.0, asked.picture!!, 0.0)
    }

    @Test fun nobodySeesItAndNothingIsTaken() = runBlocking {
        val asked = Asked(); val camera = PhoneCamera(asked, false) { Spare.None }
        camera.prepare(); camera.picture(9.0); camera.prefetch(listOf(5.0), true, 7200.0, 2)
        assertFalse(asked.prepared); assertNull(asked.picture); assertTrue(asked.places.isEmpty())
    }

    @Test fun theLimitsAreTheIPhones() = with(PhoneCamera.limits) { assertEquals(listOf(120, 15.0, 50L shl 20, 4), listOf(most, apart, budget, together)) }
}
