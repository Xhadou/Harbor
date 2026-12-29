package app.harbor.phone.pages.trailers

import androidx.compose.foundation.layout.BoxScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateSetOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import app.harbor.tv.Meta

/** Where a trailer may play: a picture of a page, the title it is of, and which slide of a big picture. */
data class TrailerSpot(val place: String, val title: String, val slide: Int = 0)

/** The one trailer there is at a time, behind a page's picture. The trailers' task fills this in; its names stay. */
object TrailerStage {
    /** The spot whose trailer is seen. */
    var showing by mutableStateOf<TrailerSpot?>(null)
    /** The spot whose trailer is on its way: a big picture waits for it before its own time runs. */
    var awaited by mutableStateOf<TrailerSpot?>(null)
    /** How much of it has gone by, 0 to 1. */
    var done by mutableFloatStateOf(0f)
    /** Titles whose trailer was seen to the end. */
    val ended = mutableStateSetOf<String>()

    fun shows(spot: TrailerSpot?): Boolean = spot != null && showing == spot
    /** The title may play again the next time it is in front. */
    fun again(title: String) { ended.remove(title) }
    /** Another profile: nothing of the last one's stays. */
    fun forget() { showing = null; awaited = null; done = 0f; ended.clear() }
}

/** The trailer's picture, over the banner's own and under all else. Fills its place. */
@Composable
fun BoxScope.TrailerBehind(spot: TrailerSpot) {}

/** That a trailer plays with sound or without, and the way to stop it; at a picture's lower end. */
@Composable
fun TrailerSign(spot: TrailerSpot?, modifier: Modifier = Modifier) {}

/** Plays `title`'s trailer in `spot` once the page rested for `afterMs`; `next` is fetched ahead. */
@Composable
fun PlaysTrailer(title: Meta?, spot: TrailerSpot?, afterMs: Long, rests: Boolean, next: Meta? = null) {}
