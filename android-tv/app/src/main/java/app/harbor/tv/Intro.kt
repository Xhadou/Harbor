package app.harbor.tv

import android.animation.ValueAnimator
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.loaf.cat.LoafOpening

@Composable
fun Intro(skip: Boolean, onArrived: () -> Unit, onDone: () -> Unit) {
    LoafOpening(
        width = 280.dp,
        reduced = !ValueAnimator.areAnimatorsEnabled(),
        skip = skip,
        before = { awaitSteadyFrames() },
        arrived = {
            // Build the first screen while the word is still, then reveal it.
            onArrived()
            if (!skip) awaitSteadyFrames()
        },
        done = onDone,
    )
}

/** Returns once three frames in a row arrive on time, or after 700 ms on a TV that never gets there. */
private suspend fun awaitSteadyFrames() {
    val start = withFrameNanos { it }
    var last = start
    var steady = 0
    while (last - start < 700_000_000L) {
        val now = withFrameNanos { it }
        steady = if (now - last < 25_000_000L) steady + 1 else 0
        last = now
        if (steady >= 3) return
    }
}

/** The app's icon, as it heads the sign-in pages. Drawn as shapes: the launcher's own picture is too small for it. */
@Composable
internal fun HarborMark(size: Dp, modifier: Modifier = Modifier) =
    Image(painterResource(R.drawable.loaf_mark), null, modifier.size(size).clip(RoundedCornerShape(size * 0.224f)))
