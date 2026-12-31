package app.loaf.cat

import android.graphics.Bitmap
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.LongState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.pow
import kotlin.math.roundToInt

/** The loader opens into the film: its bar runs out as a line of light, parts, and takes the two halves of the page along. */
internal object Opens {
    const val LENGTH = 1.65f
    /** The line is on its way out before it parts. */
    private const val LINE = 0.42f
    private const val PARTS = 0.2f
    private val out = CubicBezierEasing(0.65f, 0f, 0.35f, 1f)

    /** Slow to let go, quick through the middle, soft at the end. */
    private fun glide(t: Float) = if (t < 0.42f) 0.42f * (t / 0.42f).pow(2.6f) else 1 - 0.58f * ((1 - t) / 0.58f).pow(2.6f)

    /** How far a half is on its way out, [t] seconds after the film came. */
    fun away(t: Float) = glide(((t - PARTS) / (LENGTH - PARTS)).coerceIn(0f, 1f))
    /** How much of its width the line has, from a [share] of it. */
    fun wide(t: Float, share: Float) = share + (1 - share) * out.transform((t / LINE).coerceIn(0f, 1f))
    fun seen(t: Float): Float {
        val s = t / LENGTH
        return if (s < 0.08f) (s / 0.08f).coerceAtLeast(0f) else if (s < 0.35f) 1f else if (s < 0.75f) 1 - 0.75f * (s - 0.35f) / 0.4f else 0.25f
    }
}

/** One clock for every cat: a page that comes over another carries on where that one is. */
private object CatClock {
    private var began = 0L
    private var last = 0L
    fun at(now: Long): Double {
        if (now - last > 1_000_000_000L) began = now
        last = maxOf(last, now)
        return (now - began).coerceAtLeast(0) / 1e9
    }
}

/** Back once three frames in a row came on time, or after 400 ms: a film's first picture is a busy moment. */
private suspend fun steady() {
    val from = withFrameNanos { it }
    var last = from; var good = 0
    while (good < 3 && last - from < 400_000_000L) withFrameNanos { good = if (it - last < 25_000_000L) good + 1 else 0; last = it }
}

/** How the page behaves on this device. */
data class CoverMoves(
    /** Off, the page stands still and fades. */
    val on: Boolean = true,
    /** The cat's pictures a second. The opening always has all the screen can show. */
    val rate: Int = 60,
)

/**
 * What stands before the film until it comes: the cat on its bar with [below] under it, and [above] over the upper half.
 * Two halves that meet at the bar, and open there into the film once it no longer [waits].
 */
@Composable
fun FilmCover(
    waits: Boolean,
    /** The title's pictures, of which the first that can be had is shown. */
    art: List<String>,
    load: suspend (String) -> Bitmap?,
    moves: CoverMoves,
    /** Nothing is on its way any more: cat and bar lie still. */
    stuck: Boolean = false,
    /** Something is asked over the page. */
    quiet: Boolean = false,
    widest: Dp = 420.dp,
    /** Whether any of it is there: what belongs to the film comes once it is gone. */
    there: (Boolean) -> Unit = {},
    above: @Composable BoxScope.() -> Unit = {},
    below: @Composable BoxScope.() -> Unit,
) {
    var stands by remember { mutableStateOf(waits) }
    val tell by rememberUpdatedState(there)
    LaunchedEffect(stands) { tell(stands) }
    var ride by remember { mutableStateOf<Scene?>(null) }
    var opened by remember { mutableStateOf<Long?>(null) }
    var ready by remember { mutableStateOf(false) }
    val now = remember { mutableLongStateOf(0L) }
    val whole = remember { Animatable(1f) }
    val still = !moves.on
    val loafs = !still && !stuck && !quiet
    val lies by rememberUpdatedState(loafs && ready)

    LaunchedEffect(Unit) { withContext(Dispatchers.Default) { Scene.loafing; Scene.ride }; ready = true }
    LaunchedEffect(waits) {
        if (waits) { opened = null; ride = null; whole.snapTo(1f); stands = true; return@LaunchedEffect }
        if (!stands) return@LaunchedEffect
        if (still || !ready || quiet || stuck) whole.animateTo(0f, tween(260, easing = LinearEasing))
        else {
            steady()
            val from = withFrameNanos { if (lies) Scene.loafing.pose(CatClock.at(it)) else Pose.rest }
            ride = withContext(Dispatchers.Default) { Scene.ride.taken(from) }
            val start = withFrameNanos { now.longValue = it; opened = it; it }
            while (withFrameNanos { now.longValue = it; it - start } < Opens.LENGTH * 1e9) Unit
        }
        stands = false
    }
    val runs = stands && opened == null && !still && !stuck
    LaunchedEffect(runs, moves.rate) {
        val step = 1_000_000_000L / moves.rate - 4_000_000L
        while (runs) withFrameNanos { if (it - now.longValue >= step) now.longValue = it }
    }

    if (!stands) return
    val behind = farOf(art, load)
    val shown = animateFloatAsState(if (quiet) 0f else 1f, tween(260), label = "quiet")

    fun since(): Float = opened?.let { (now.longValue - it) / 1e9f } ?: -1f

    BoxWithConstraints(Modifier.fillMaxSize().graphicsLayer { alpha = whole.value; compositingStrategy = CompositingStrategy.ModulateAlpha }) {
        val seam = (maxHeight * 0.56f)
        val cat = (maxHeight * 0.6f).coerceIn(200.dp, widest).coerceAtMost((maxWidth - 80.dp).coerceAtLeast(80.dp))
        val room = this
        Box(
            Modifier.fillMaxWidth().offset(y = seam).height(maxHeight - seam)
                .graphicsLayer { translationY = (room.maxHeight.toPx() * 1.02f - seam.toPx()) * Opens.away(since()) }
                .drawBehind {
                    backdrop(behind.picture, behind.seen.value, seam.toPx(), room.maxHeight.toPx())
                    light(since(), cat.toPx() / size.width, 0f)
                },
        ) {
            Box(Modifier.fillMaxSize().graphicsLayer { alpha = shown.value; compositingStrategy = CompositingStrategy.ModulateAlpha }) { below() }
        }
        // Over the lower half, whose edge the cat hangs over.
        Box(
            Modifier.fillMaxWidth().height(seam)
                .graphicsLayer { translationY = -(seam.toPx() + room.maxHeight.toPx() * 0.12f) * Opens.away(since()) }
                .drawBehind {
                    backdrop(behind.picture, behind.seen.value, 0f, room.maxHeight.toPx())
                    light(since(), cat.toPx() / size.width, size.height - 1.dp.toPx())
                },
        ) {
            Box(Modifier.align(Alignment.BottomCenter).graphicsLayer { alpha = shown.value; compositingStrategy = CompositingStrategy.ModulateAlpha }) {
                Cat(
                    Modifier.align(Alignment.BottomCenter).offset(y = (-1).dp).size(cat, cat * (Painter.HEIGHT / Painter.WIDTH)),
                    { behind.coat }, { behind.seen.value },
                ) { val t = since(); if (t >= 0) ride?.once(t.toDouble()) ?: Pose.rest else if (loafs && ready) Scene.loafing.pose(CatClock.at(now.longValue)) else Pose.rest }
                Bar(Modifier.align(Alignment.BottomCenter).offset(y = 1.5.dp).size(cat, 3.dp).graphicsLayer { alpha = 1 - (since() / 0.15f).coerceIn(0f, 1f) }, runs, now)
            }
            above()
        }
    }
}

/** The page's picture alone, for what is said in its place. */
@Composable
fun FarBackdrop(art: List<String>, load: suspend (String) -> Bitmap?) {
    val behind = farOf(art, load)
    Canvas(Modifier.fillMaxSize()) { backdrop(behind.picture, behind.seen.value, 0f, size.height) }
}

private class Behind(val picture: ImageBitmap?, val coat: Coat, val seen: Animatable<Float, *>)

/** The first of [art] that can be had, coming up softly unless it was there. */
@Composable
private fun farOf(art: List<String>, load: suspend (String) -> Bitmap?): Behind {
    var far by remember(art) { mutableStateOf(art.firstNotNullOfOrNull(FarPicture::ready)) }
    val seen = remember(art) { Animatable(if (far == null) 0f else 1f) }
    LaunchedEffect(art) {
        if (far == null) for (a in art) { far = FarPicture.of(a, load); if (far != null) break }
        seen.animateTo(1f, tween(900, easing = FastOutSlowInEasing))
    }
    return remember(far, seen) { Behind(far?.picture?.asImageBitmap(), far?.coat ?: Coat.silver, seen) }
}

/** The cat, lying on the lower edge of its place (500 by 220). What it asks for is asked while it is drawn. */
@Composable
private fun Cat(modifier: Modifier, coat: () -> Coat, lit: () -> Float, pose: () -> Pose) {
    val painter = remember { Painter() }
    Canvas(modifier) {
        val c = Coat.silver.mixed(coat(), lit()); val p = pose()
        drawIntoCanvas { painter.draw(it.nativeCanvas, p, c, size.width) }
    }
}

/** The bar the cat lies on. There is nothing to count: its light runs back and forth. */
@Composable
private fun Bar(modifier: Modifier, runs: Boolean, now: LongState) = Canvas(modifier) {
    val round = CornerRadius(size.height / 2)
    drawRoundRect(Color.White.copy(alpha = 0.14f), cornerRadius = round)
    if (runs) {
        val t = (now.longValue / 1e9 % 2.2 / 1.1).toFloat()
        val x = Runs.transform(if (t > 1) 2 - t else t) * size.width * 0.7f
        drawRoundRect(Color.White.copy(alpha = 0.75f), Offset(x, 0f), Size(size.width * 0.3f, size.height), round)
    }
}
private val Runs = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)

/** The part of the page's picture from [top] on that lies in this half. */
private fun DrawScope.backdrop(picture: ImageBitmap?, seen: Float, top: Float, high: Float) {
    drawRect(Color.Black)
    if (picture == null || seen <= 0f) return
    val by = maxOf(size.width / picture.width, high / picture.height)
    val w = (picture.width * by).roundToInt(); val h = (picture.height * by).roundToInt()
    clipRect { drawImage(picture, dstOffset = IntOffset(((size.width - w) / 2).roundToInt(), ((high - h) / 2 - top).roundToInt()), dstSize = IntSize(w, h), alpha = seen) }
}

/** The edge of a half: nothing until the film comes, then a white line that runs from the bar out to both sides. */
private fun DrawScope.light(since: Float, share: Float, y: Float) {
    if (since < 0) return
    val w = size.width * Opens.wide(since, share)
    drawRect(Color.White, Offset((size.width - w) / 2, y), Size(w, 1.dp.toPx()), alpha = Opens.seen(since))
}
