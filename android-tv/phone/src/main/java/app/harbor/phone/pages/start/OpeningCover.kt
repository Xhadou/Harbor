package app.harbor.phone.pages.start

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import app.harbor.phone.look.LoafWord
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.draw
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The name coming about over the first page, once per start. It begins with the bun Android shows until then
 * (`loaf_bun`). Whoever came for something, by a link, a notice or with a finger on the glass, doesn't wait for it.
 */
class StartOpening {
    var over by mutableStateOf(false)
        private set
    /** Android's own start screen is away. */
    var seen by mutableStateOf(false)
    var hurries by mutableStateOf(false)
        private set

    fun hurry() { hurries = true }
    fun end() { over = true }

    companion object {
        /** Where no start screen says that it is away. */
        const val UNTOLD_MS = 600L
        private const val WORD_GONE = 0.24f
        private const val PAGE_FROM = 0.2f
        const val GONE = 0.58f
        /** How long the finished word stands where nothing may move. */
        const val STILL = 1f

        /** How much of the word and of the black behind it is left, so many seconds after it began to go. */
        fun word(left: Float) = 1 - LoafWord.soft((left / WORD_GONE).coerceIn(0f, 1f))
        fun cover(left: Float) = 1 - LoafWord.soft(((left - PAGE_FROM) / (GONE - PAGE_FROM)).coerceIn(0f, 1f))
    }
}

/** What covers the page while the app starts. What comes up by itself, a keyboard or the look at a finger, would stand over it. */
val LocalOpening = staticCompositionLocalOf<StartOpening?> { null }

@Composable
fun isCovered() = LocalOpening.current?.over == false

/** Seconds from now on, a picture at a time. One that came late doesn't make the next one jump. */
private suspend fun clock(tick: (Float) -> Boolean) {
    var t = 0f
    var last = withFrameNanos { it }
    while (tick(t)) withFrameNanos { now ->
        t += ((now - last) / 1e9f).coerceAtMost(1 / 30f)
        last = now
    }
}

@Composable
fun OpeningCover(opening: StartOpening) {
    if (opening.over) return
    val reduced = LocalReduced.current
    // Read where it is drawn only: the page under it isn't made anew for every picture.
    var at by remember { mutableFloatStateOf(0f) }
    var left by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(opening) {
        withTimeoutOrNull(StartOpening.UNTOLD_MS) { snapshotFlow { opening.seen || opening.hurries }.first { it } }
        clock { at = it; it < (if (reduced) StartOpening.STILL else LoafWord.STANDS) && !opening.hurries }
        clock { left = it; it < StartOpening.GONE }
        opening.end()
    }
    val body = remember { Path() }
    val cuts = remember { Path() }
    Box(
        Modifier.fillMaxSize().clearAndSetSemantics { }
            .pointerInput(opening) { detectTapGestures(onPress = { opening.hurry() }) }
            .graphicsLayer { alpha = StartOpening.cover(left) }
            .background(Color.Black)
            .drawBehind {
                if (!reduced) {
                    LoafWord.pose(at).draw(body, cuts)
                    word(body, cuts, StartOpening.word(left), 1.04f - 0.04f * StartOpening.word(left))
                } else {
                    // The bun gives way to the finished word.
                    val there = (at / 0.25f).coerceIn(0f, 1f)
                    if (there < 1) { LoafWord.pose(0f).draw(body, cuts); word(body, cuts, 1 - there) }
                    LoafWord.pose(LoafWord.STANDS).draw(body, cuts)
                    word(body, cuts, there * StartOpening.word(left))
                }
            },
    )
}

/** In the middle, 220 dp wide, as `loaf_bun` has it. */
private fun DrawScope.word(body: Path, cuts: Path, alpha: Float, scale: Float = 1f) {
    val wide = 220.dp.toPx()
    val by = wide / LoafWord.WIDE
    withTransform({
        scale(scale, scale)
        translate((size.width - wide) / 2, size.height / 2 + 53 * by)
        scale(by, by, Offset.Zero)
    }) {
        drawPath(body, Color(0xFFF5F5F7), alpha)
        drawPath(cuts, Color.Black)
    }
}
