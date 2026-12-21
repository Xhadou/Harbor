package app.harbor.tv

/** Stremio's own marks, as the Mac keeps them (CW_FINISHED_RATIO, CW_WATCHED_RATIO in stremio.ts). */
const val CW_FINISHED_RATIO = 0.9
const val CW_WATCHED_RATIO = 0.7

/** Past this share of its length a title is finished, wherever the app decides it (the rows, the vault, the save): the profile's watched `point` once it chose one. */
fun positionFinished(timeOffset: Long, duration: Long, point: Double? = null): Boolean =
    duration > 0 && timeOffset.toDouble() / duration >= (point ?: CW_FINISHED_RATIO)

/**
 * Whether a film is done with, so its saved place is no reason to keep it in Continue Watching
 * (the Mac's movieDoneWith). Past 90% it is finished. Playback flags a film only past 70%, so
 * a flagged film short of that was marked watched by hand and is done too; one marked watched
 * between 70% and 90% stays, as the player itself counts 70% as watched.
 */
fun movieDoneWith(timeOffset: Long, duration: Long, flaggedWatched: Boolean, point: Double? = null): Boolean {
    if (positionFinished(timeOffset, duration, point)) return true
    val ratio = if (duration > 0) timeOffset.toDouble() / duration else 0.0
    return flaggedWatched && ratio < CW_WATCHED_RATIO
}

/** An episode card of the profile's own Continue Watching stays until this share of its length (a little past the 90% a title is finished). */
const val CW_EPISODE_DONE_RATIO = 0.92

/** Whether a saved episode place is past the point its card leaves the profile's own Continue Watching. */
fun episodeDoneWith(timeOffset: Long, duration: Long, point: Double? = null): Boolean =
    duration > 0 && timeOffset.toDouble() / duration >= (point ?: CW_EPISODE_DONE_RATIO)
