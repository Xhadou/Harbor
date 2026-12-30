package app.harbor.tv

import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Trakt and Simkl know a place as a share of the video only; it is begun at that share of a guessed length. */
class GuessedPlaceTest {
    private val minute = 60_000L
    private val half = GuessedPlace(22 * minute, 0.5)

    @Test fun theShareCountsOnceTheLengthIsKnown() {
        assertEquals(30 * minute, half.moved(22 * minute, 60 * minute))
        assertEquals("shorter than was guessed", 12 * minute, GuessedPlace(26 * minute, 0.6).moved(20 * minute - 1, 20 * minute))
        assertNull("guessed right", half.moved(22 * minute, 44 * minute))
        assertNull("begun over, or somewhere else", half.moved(0, 60 * minute))
        assertNull(half.moved(22 * minute, C.TIME_UNSET))
    }

    /** As much of a player as is asked. */
    private class Stand { var position = 0L; var duration = C.TIME_UNSET; val went = mutableListOf<Long>() }

    private fun player(s: Stand) = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(Player::class.java)) { _, m, args ->
        when (m.name) {
            "getCurrentPosition" -> s.position
            "getDuration" -> s.duration
            "seekTo" -> { s.went += args!![0] as Long; s.position = args[0] as Long; null }
            else -> error(m.name)
        }
    } as Player

    @Test fun playbackIsPutRightBeforeItsFirstPictureAndOnlyThen() {
        val s = Stand()
        val start = GuessedStart(player(s)) { half }
        fun load(at: Long) {
            s.position = at; s.duration = C.TIME_UNSET
            start.onTimelineChanged(Timeline.EMPTY, Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED)
        }
        fun known() { s.duration = 60 * minute; start.onTimelineChanged(Timeline.EMPTY, Player.TIMELINE_CHANGE_REASON_SOURCE_UPDATE) }
        load(22 * minute)
        assertEquals(emptyList<Long>(), s.went)
        known()
        start.onPlaybackStateChanged(Player.STATE_READY)
        assertEquals(listOf(30 * minute), s.went)
        // The source gave way to another before anything was seen.
        load(22 * minute); known()
        assertEquals(2, s.went.size)
        start.onRenderedFirstFrame()
        s.position = 22 * minute
        start.onPlaybackStateChanged(Player.STATE_READY)
        assertEquals("the viewer went there", 2, s.went.size)
        // Begun over.
        load(0); known()
        assertEquals(2, s.went.size)
    }
}
