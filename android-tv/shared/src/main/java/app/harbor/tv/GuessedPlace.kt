package app.harbor.tv

import androidx.media3.common.Player
import androidx.media3.common.Timeline
import kotlin.math.abs

/** A place a tracker told as a share of the video, [atMs] being that share of a length that was guessed ([TrackerPlaces]). */
data class GuessedPlace(val atMs: Long, val share: Double) {
    /** Where that is in a video of `durationMs`, for a player that stands at the guess; null where it stands elsewhere. */
    fun moved(positionMs: Long, durationMs: Long): Long? {
        // Begun past its end, the player stands at the end.
        if (durationMs <= 0 || abs(positionMs - minOf(atMs, durationMs)) > NEAR_MS) return null
        return Math.round(share * durationMs).takeIf { abs(it - positionMs) > NEAR_MS }
    }

    companion object {
        private const val NEAR_MS = 1_000L

        /** Trakt and Simkl tell a share; PublicMetaDB was told the time itself. */
        fun of(item: LibItem): GuessedPlace? {
            val s = item.state ?: return null
            if (s.duration <= 0 || Tracker.entries.none { it.name.lowercase() == item.from }) return null
            return GuessedPlace(s.timeOffset, s.timeOffset.toDouble() / s.duration)
        }
    }
}

/** Puts playback that begins at a [GuessedPlace] where it belongs, once the length is known and before the first picture. */
class GuessedStart(private val player: Player, private val place: () -> GuessedPlace?) : Player.Listener {
    private var done = false

    override fun onTimelineChanged(timeline: Timeline, reason: Int) {
        // Another source or episode, or the same one once more.
        if (reason == Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED) done = false
        look()
    }

    override fun onPlaybackStateChanged(state: Int) = look()
    override fun onRenderedFirstFrame() { done = true }

    private fun look() {
        if (done || player.duration <= 0) return
        done = true
        place()?.moved(player.currentPosition, player.duration)?.let(player::seekTo)
    }
}
