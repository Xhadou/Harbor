package app.harbor.core.playback

import kotlinx.coroutines.flow.Flow
import kotlin.math.abs

/** A picture of the film, or that there is none to be had at that place. */
class FilmPicture(val seconds: Double, val jpeg: ByteArray?)

/** Takes the timeline's pictures of one film beside the player. One every two seconds of the film at most. */
interface FilmCamera {
    /** Every picture as it is done; for one listener. */
    val taken: Flow<FilmPicture>
    /** Opens the film; false where it can't. */
    suspend fun open(): Boolean = true
    /** Gets ready before anything is wanted. */
    suspend fun prepare() {}
    /** Asks for the one at this place before all others; it follows in [taken]. */
    suspend fun picture(at: Double)
    /**
     * Pictures for when nothing else is wanted: these places first, then along the whole film when its length is
     * given. None stops that, and ends what is on its way: the film needs its network itself. [pointed]: somebody
     * looks along the line right now.
     */
    suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int)
    /** Places there is a picture of already, from an earlier time: every two seconds one. */
    fun know(places: Set<Int>) {}
    /** Which place's picture stands for this one: several lie nearest to the same key picture. */
    fun place(seconds: Double): Double = seconds
    fun stop()
}

/** Where along the film pictures are wanted next. */
object PicturePlaces {
    /** Round the finger while it is on the line, else ahead of the film and a little behind it. */
    fun near(at: Double, pointed: Boolean, within: ClosedRange<Double>): List<Double> =
        (if (pointed) listOf(0, 20, -20, 40, -40, 70, -70, 100) else listOf(0, 10, 20, 30, -10, 60, 90)).map { at + it }.filter { it in within }

    /** The nearest place there is a picture of. */
    fun nearest(to: Int, places: Iterable<Int>): Int? = places.minByOrNull { abs(it - to) }

    /**
     * Places over the whole film, each round filling in between those of the round before, so that however few
     * there are they lie evenly.
     */
    fun spread(duration: Double, most: Int, apart: Double): List<Double> {
        if (!(duration > 0) || most <= 0 || !(apart > 0)) return emptyList()
        var parts = 1L
        val out = ArrayList<Double>()
        while (out.size < most && duration / (parts * 2) >= apart) {
            var i = 1L
            while (i < parts * 2 && out.size < most) { out += duration * i / (parts * 2); i += 2 }
            parts *= 2
        }
        return out
    }
}
