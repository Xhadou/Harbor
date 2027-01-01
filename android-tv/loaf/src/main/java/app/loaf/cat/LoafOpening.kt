package app.loaf.cat

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp

object OpeningFade {
    private const val WORD_GONE = 0.32f
    private const val PAGE_FROM = 0.08f
    const val GONE = 0.62f
    /** How long the finished word stands where nothing may move. */
    const val STILL = 1f

    /** How much of the word and of the black behind it is left, so many seconds after it began to go. */
    fun word(left: Float) = 1 - LoafWord.soft((left / WORD_GONE).coerceIn(0f, 1f))
    fun cover(left: Float) = 1 - LoafWord.soft(((left - PAGE_FROM) / (GONE - PAGE_FROM)).coerceIn(0f, 1f))
}

/** Seconds from now on, a picture at a time. One that came late doesn't make the next one jump. */
private suspend fun clock(tick: (Float) -> Boolean) {
    var t = 0f
    var last = withFrameNanos { it }
    while (tick(t)) withFrameNanos { now ->
        t += ((now - last) / 1e9f).coerceAtMost(1 / 30f)
        last = now
    }
}

/** Both screens draw the same film. Each host decides when startup is ready to show it. */
@Composable
fun LoafOpening(
    width: Dp,
    reduced: Boolean,
    skip: Boolean,
    modifier: Modifier = Modifier,
    before: suspend () -> Unit = {},
    arrived: suspend () -> Unit = {},
    done: () -> Unit,
) {
    var at by remember { mutableFloatStateOf(0f) }
    var left by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(skip) {
        if (!skip) {
            before()
            clock { at = it; it < (if (reduced) OpeningFade.STILL else LoafWord.STANDS) }
        }
        if (left == 0f) arrived()
        // A remote press during the fade must not restart it from black.
        val from = left
        clock { left = from + it; left < OpeningFade.GONE }
        done()
    }
    val body = remember { Path() }
    val cuts = remember { Path() }
    Box(
        modifier.fillMaxSize().clearAndSetSemantics { }
            .graphicsLayer {
                alpha = OpeningFade.cover(left)
                // Avoid allocating a full-screen offscreen buffer on low-memory TVs.
                compositingStrategy = CompositingStrategy.ModulateAlpha
            }
            .background(Color.Black)
            .drawBehind {
                if (!reduced) {
                    LoafWord.pose(at).draw(body, cuts)
                    word(width, body, cuts, OpeningFade.word(left), 0.975f + 0.025f * OpeningFade.word(left))
                } else {
                    // The bun gives way to the finished word.
                    val there = (at / 0.25f).coerceIn(0f, 1f)
                    if (there < 1) { LoafWord.pose(0f).draw(body, cuts); word(width, body, cuts, 1 - there) }
                    LoafWord.pose(LoafWord.STANDS).draw(body, cuts)
                    word(width, body, cuts, there * OpeningFade.word(left))
                }
            },
    )
}

private fun DrawScope.word(width: Dp, body: Path, cuts: Path, alpha: Float, scale: Float = 1f) {
    val wide = width.toPx()
    val by = wide / LoafWord.WIDE
    withTransform({
        scale(scale, scale)
        translate((size.width - wide) / 2, size.height / 2 + 53 * by)
        scale(by, by, Offset.Zero)
    }) {
        drawPath(body, Color(0xFFF5F5F7), alpha)
        drawPath(cuts, Color.Black, alpha)
    }
}
