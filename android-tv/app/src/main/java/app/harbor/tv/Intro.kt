package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The cat of the app's icon in its parts, in the order they arrive: its head, the baker's cuts, its face (docs/identity/v2/build-icons.mjs). */
private val MARK = listOf(R.drawable.loaf_head, R.drawable.loaf_cuts, R.drawable.loaf_face)

private val easeOut = CubicBezierEasing(0.16f, 1f, 0.3f, 1f)

/** When each part of the intro happens, in ms. Shorter than the Mac's 5 s floor: here nothing loads behind it. */
private object IntroTime {
    const val PIECE = 620
    const val STAGGER = 150
    const val HOLD = 520
    const val OUT = 420
    val markDone = PIECE + STAGGER * (MARK.size - 1)
}

/**
 * Plays once per launch over whatever screen comes first. Any key skips it ([skip] flips to true from
 * MainActivity, which swallows that key so it never reaches the screen underneath).
 */
@Composable
fun Intro(posters: List<String>, skip: Boolean, onArrived: () -> Unit, onDone: () -> Unit) {
    val fx = LocalFx.current
    val pieces = remember { MARK.map { Animatable(0f) } }
    val cover = remember { Animatable(1f) }
    val wall = remember { Animatable(0f) }
    val withWall = fx.introWall && posters.isNotEmpty()

    LaunchedEffect(Unit) {
        // The first frames of a cold start take hundreds of ms on a weak TV; motion started then
        // would be half gone before it is seen.
        awaitSteadyFrames()
        delay(120)
        coroutineScope {
            if (withWall) launch { wall.animateTo(1f, tween(900, easing = easeOut)) }
            pieces.mapIndexed { i, a ->
                async {
                    delay((i * IntroTime.STAGGER).toLong())
                    a.animateTo(1f, tween(IntroTime.PIECE, easing = easeOut))
                }
            }.awaitAll()
        }
        // The screen underneath is built now, while nothing moves, so it does not steal frames from the arrival.
        onArrived()
        delay(IntroTime.HOLD.toLong())
        // The screen underneath may still be decoding its pictures; let that finish before the fade.
        awaitSteadyFrames()
        cover.animateTo(0f, tween(IntroTime.OUT, easing = LinearEasing))
        onDone()
    }
    LaunchedEffect(skip) {
        if (!skip) return@LaunchedEffect
        onArrived()
        cover.animateTo(0f, tween(IntroTime.OUT / 2, easing = LinearEasing))
        onDone()
    }

    // Every animated value is read inside a graphicsLayer block: the TV only moves layers each frame,
    // nothing is recomposed or redrawn.
    // ModulateAlpha: the fade applies alpha to each draw instead of first painting the whole overlay into an
    // offscreen buffer, which cost a 183 ms frame and then ~40 ms frames on the Mali-470.
    Box(
        Modifier.fillMaxSize().graphicsLayer {
            alpha = cover.value
            compositingStrategy = CompositingStrategy.ModulateAlpha
        }.background(H.bg),
    ) {
        if (withWall) PosterWall(posters, fx.introScroll) { wall.value }
        Mark(pieces, Modifier.align(Alignment.Center).size(230.dp))
    }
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

@Composable
private fun Mark(progress: List<Animatable<Float, *>>, modifier: Modifier) {
    val rise = with(LocalDensity.current) { 26.dp.toPx() }
    Box(modifier) {
        MARK.forEachIndexed { i, part ->
            Image(
                painterResource(part), null,
                Modifier.fillMaxSize().graphicsLayer {
                    alpha = progress[i].value
                    // All of it rises with the head: cuts and face come up on it.
                    translationY = rise * (1f - progress[0].value)
                },
            )
        }
    }
}

/** The app's icon, as it heads the sign-in pages. Drawn as shapes: the launcher's own picture is too small for it. */
@Composable
internal fun HarborMark(size: Dp, modifier: Modifier = Modifier) =
    Image(painterResource(R.drawable.loaf_mark), null, modifier.size(size).clip(RoundedCornerShape(size * 0.224f)))

private const val COLUMNS = 7
private const val PER_COLUMN = 5

/** The Mac intro's bed of posters: dimmed, columns drifting in opposite directions on Premium, still on Standard. */
@Composable
private fun PosterWall(posters: List<String>, scroll: Boolean, appear: () -> Float) {
    val context = LocalContext.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val gap = 12.dp
        val cell = (maxWidth - gap * (COLUMNS + 1)) / COLUMNS
        val cellPx = with(LocalDensity.current) { cell.roundToPx() }
        val drift = if (scroll) rememberInfiniteTransition(label = "wall").animateFloat(
            0f, 1f, infiniteRepeatable(tween(40_000, easing = LinearEasing), RepeatMode.Restart), label = "drift",
        ) else null
        val columnPx = with(LocalDensity.current) { ((cell * 1.5f + gap) * PER_COLUMN).toPx() }
        // Posters never overlap, so dimming each draw (ModulateAlpha) looks the same as dimming the
        // whole wall and skips a full-screen offscreen buffer.
        Row(
            Modifier.fillMaxSize().graphicsLayer {
                alpha = appear() * 0.5f
                compositingStrategy = CompositingStrategy.ModulateAlpha
            }.padding(horizontal = gap),
            horizontalArrangement = Arrangement.spacedBy(gap),
        ) {
            repeat(COLUMNS) { col ->
                val up = col % 2 == 0
                Column(
                    Modifier.weight(1f).fillMaxHeight().wrapContentHeight(Alignment.Top, unbounded = true)
                        .graphicsLayer {
                            val offset = ((drift?.value ?: 0f) + col * 0.13f) % 1f
                            translationY = if (up) -offset * columnPx else (offset - 1f) * columnPx
                        },
                    verticalArrangement = Arrangement.spacedBy(gap),
                ) {
                    // Twice over, so a column that has drifted a full length is back where it started.
                    repeat(PER_COLUMN * 2) { i ->
                        val url = posters[(col * PER_COLUMN + i % PER_COLUMN) % posters.size]
                        val request = remember(url, cellPx) {
                            ImageRequest.Builder(context).data(url).size(cellPx, cellPx * 3 / 2).allowHardware(true).build()
                        }
                        AsyncImage(request, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxWidth().aspectRatio(2f / 3f))
                    }
                }
            }
        }
        // Darkens toward the edges so the mark sits in a pool of black, as on the Mac.
        Box(
            Modifier.fillMaxSize().background(
                // Sized from the width: the default radius (half the height) blacked out all but the middle third.
                Brush.radialGradient(
                    0f to H.bg.copy(alpha = 0.55f),
                    0.52f to H.bg.copy(alpha = 0.85f),
                    1f to H.bg,
                    radius = constraints.maxWidth * 0.62f,
                ),
            ),
        )
    }
}
