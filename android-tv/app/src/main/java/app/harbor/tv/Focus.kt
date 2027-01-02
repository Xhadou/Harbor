package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/** Arriving: quick off the mark, a long settle. What tvOS's focus and its pushed screens move on. */
internal val Settle = CubicBezierEasing(0.2f, 0f, 0f, 1f)
/** Leaving: gathers pace on its way out. */
internal val Leave = CubicBezierEasing(0.4f, 0f, 1f, 1f)

/**
 * The shadow under whatever has the focus. A real elevation shadow costs the old Mali chips a
 * blurred offscreen pass on every frame, which is why Lite once drew an outline instead. This
 * one is blurred once, into a small bitmap, and stretched under the card in nine pieces, so the
 * focused card looks lifted the same way on every TV for a handful of textured quads.
 */
internal object FocusShadow {
    private const val SIZE = 128
    /** Room round the card's shape for the blur to fall off in. */
    const val INSET = 44f
    private const val RADIUS = 14f
    /** A corner piece: the blur's room and the corner's curve. What is left between is flat. */
    const val SLICE = 60
    const val FULL = SIZE
    /** The round one's shape fills more of its bitmap: a tighter shadow, as a disc casts. */
    const val ROUND_INSET = 26f

    val card: ImageBitmap by lazy { make(round = false) }
    val round: ImageBitmap by lazy { make(round = true) }

    private fun make(round: Boolean): ImageBitmap {
        val b = android.graphics.Bitmap.createBitmap(SIZE, SIZE, android.graphics.Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(b)
        val inset = if (round) ROUND_INSET else INSET
        val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = android.graphics.Color.BLACK
            maskFilter = android.graphics.BlurMaskFilter(if (round) 16f else 26f, android.graphics.BlurMaskFilter.Blur.NORMAL)
        }
        val r = android.graphics.RectF(inset, inset, SIZE - inset, SIZE - inset)
        if (round) c.drawOval(r, p) else c.drawRoundRect(r, RADIUS, RADIUS, p)
        return b.asImageBitmap()
    }
}

/**
 * Draws the focus shadow under the caller's own bounds. `strength` runs 0 to 1 with the lift,
 * so the shadow deepens and drops as the card rises instead of switching on.
 */
internal fun DrawScope.focusShadow(strength: Float, round: Boolean = false, spread: Dp = 26.dp, drop: Dp = 12.dp, depth: Float = 0.78f) {
    if (strength <= 0.01f) return
    val dy = drop.toPx() * strength
    if (round) {
        val k = size.width / (FocusShadow.FULL - 2 * FocusShadow.ROUND_INSET)
        val edge = FocusShadow.ROUND_INSET * k
        drawImage(
            FocusShadow.round, dstOffset = IntOffset((-edge).roundToInt(), (-edge + dy).roundToInt()),
            dstSize = IntSize((FocusShadow.FULL * k).roundToInt(), (FocusShadow.FULL * k).roundToInt()), alpha = depth * strength,
        )
        return
    }
    val s = spread.toPx()
    val corner = (FocusShadow.SLICE * s / FocusShadow.INSET).roundToInt()
    val xs = intArrayOf((-s).roundToInt(), (-s).roundToInt() + corner, (size.width + s).roundToInt() - corner, (size.width + s).roundToInt())
    val ys = intArrayOf((-s + dy).roundToInt(), (-s + dy).roundToInt() + corner, (size.height + s + dy).roundToInt() - corner, (size.height + s + dy).roundToInt())
    val src = intArrayOf(0, FocusShadow.SLICE, FocusShadow.FULL - FocusShadow.SLICE, FocusShadow.FULL)
    for (i in 0..2) for (j in 0..2) {
        val w = xs[i + 1] - xs[i]; val h = ys[j + 1] - ys[j]
        if (w <= 0 || h <= 0) continue
        drawImage(
            FocusShadow.card,
            srcOffset = IntOffset(src[i], src[j]), srcSize = IntSize(src[i + 1] - src[i], src[j + 1] - src[j]),
            dstOffset = IntOffset(xs[i], ys[j]), dstSize = IntSize(w, h), alpha = depth * strength,
        )
    }
}

/**
 * How a control (a button, a chip, a round key) takes the focus: a smaller lift than a card's,
 * the same shadow under it, and the dip of a press. `by`: its share of a card's lift.
 */
@Composable
internal fun Modifier.controlLift(focused: Boolean, round: Boolean = false, by: Float = 0.6f): Modifier {
    val fx = LocalFx.current
    val squish = pressSquish(focused)
    val lift = animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "controlLift")
    return this
        .graphicsLayer { val s = (1f + (fx.lift - 1f) * by * lift.value) * squish.value; scaleX = s; scaleY = s }
        .drawBehind { focusShadow(lift.value, round, spread = 16.dp, drop = 7.dp, depth = 0.62f) }
        .then(squish.keys)
}

/** The focus shadow as a modifier, for shapes that aren't cards (a cast photo, a profile). */
internal fun Modifier.focusShadow(round: Boolean = false, strength: () -> Float): Modifier = drawBehind { focusShadow(strength(), round) }

/**
 * Where a screen opens from. The card that has the focus says where it is and what picture it
 * shows; when a press opens a title, the screen change is anchored there and a copy of that
 * picture pushes through, so the page reads as coming out of the card. Back closes into it.
 */
internal object Morph {
    class Source(val where: () -> Rect?, val picture: Any?)
    class Flight(val rect: Rect, val picture: Any?, val forward: Boolean, val ms: Int, val screen: androidx.compose.ui.geometry.Size)

    /** The card in focus. Only ever read at the moment a screen opens. */
    var source: Source? = null
    /** The picture now crossing between two screens, if any. */
    var flight by mutableStateOf<Flight?>(null)
    /** Per depth of the stack: the card that level was opened from. */
    val origins = HashMap<Int, Flight>()
}

/**
 * Tells [Morph] about this card while it has the focus, and takes it back when the focus moves
 * on, so a page opened from a button never claims to come out of a card left earlier.
 * `picture`: the request its image was loaded with.
 */
@Composable
internal fun Modifier.morphSource(focused: Boolean, picture: Any?): Modifier {
    val at = remember { arrayOfNulls<LayoutCoordinates>(1) }
    if (focused) androidx.compose.runtime.DisposableEffect(picture) {
        val mine = Morph.Source({ at[0]?.takeIf { it.isAttached }?.boundsInRoot() }, picture)
        Morph.source = mine
        onDispose { if (Morph.source === mine) Morph.source = null }
    }
    return onPlaced { at[0] = it }
}

/**
 * The app's screens, one at a time. A screen leaves by fading as it grows toward the card that
 * was pressed, and the next arrives settling from that same point; Back runs it the other way,
 * into the card left. Screens never overlap (a fade-through), and each fade modulates its draws
 * instead of using an offscreen layer, which is what the Mali-470 can afford. Keys wait until
 * the new screen is in, so a second press can't act on the one that is leaving.
 */
@Composable
fun <T : Any> ScreenSwitch(target: T, depth: Int, fromCard: (T) -> Boolean, modifier: Modifier = Modifier, keep: T? = null, content: @Composable (T) -> Unit) {
    val fx = LocalFx.current
    val focus = androidx.compose.ui.platform.LocalFocusManager.current
    var shown by remember { mutableStateOf(target) }
    val alpha = remember { Animatable(1f) }
    val zoom = remember { Animatable(1f) }
    var lastDepth by remember { mutableStateOf(depth) }
    var origin by remember { mutableStateOf<Rect?>(null) }
    val screen = with(LocalDensity.current) { androidx.compose.ui.geometry.Size(androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp.dp.toPx(), androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp.dp.toPx()) }
    val outMs = fx.fadeOutMs
    val inMs = fx.fadeInMs
    LaunchedEffect(target) {
        if (target == shown) {
            if (alpha.value != 1f) alpha.animateTo(1f, tween(inMs))
            if (zoom.value != 1f) zoom.animateTo(1f, tween(inMs))
            return@LaunchedEffect
        }
        val forward = depth >= lastDepth
        val flight = if (forward) {
            Morph.source?.takeIf { depth > lastDepth && fromCard(target) }?.let { s -> s.where()?.let { Morph.Flight(it, s.picture, true, outMs + inMs, screen) } }
                .also { if (it != null) Morph.origins[depth] = it else Morph.origins.remove(depth) }
        } else Morph.origins.remove(lastDepth)?.let { Morph.Flight(it.rect, it.picture, false, outMs + inMs, screen) }
        lastDepth = depth
        origin = flight?.rect
        Morph.flight = flight
        val dir = if (forward) 1f else -1f
        coroutineScope {
            launch { alpha.animateTo(0f, tween(outMs, easing = Leave)) }
            launch { zoom.animateTo(1f + 0.07f * dir, tween(outMs, easing = Leave)) }
        }
        // The screen staying composed underneath must not keep the focus, or a card there would
        // go on resting, opening and playing where nobody can see it.
        if (shown == keep) focus.clearFocus(force = true)
        shown = target
        zoom.snapTo(1f - 0.07f * dir)
        // Composing a new page takes this TV a few frames' time. The arrival is timed by the
        // clock, so it starts once that is over, or most of it would pass unseen.
        awaitPage()
        coroutineScope {
            launch { alpha.animateTo(1f, tween(inMs, easing = Settle)) }
            launch { zoom.animateTo(1f, tween(inMs + 80, easing = Settle)) }
        }
    }
    Box(
        modifier
            .graphicsLayer {
                this.alpha = alpha.value
                scaleX = zoom.value; scaleY = zoom.value
                origin?.let { transformOrigin = TransformOrigin((it.center.x / size.width).coerceIn(0f, 1f), (it.center.y / size.height).coerceIn(0f, 1f)) }
                compositingStrategy = CompositingStrategy.ModulateAlpha
            }
            .onPreviewKeyEvent { shown != target },
    ) {
        for (s in listOfNotNull(keep?.takeIf { it != shown }, shown)) key(s) {
            val off = s != shown
            androidx.compose.runtime.CompositionLocalProvider(LocalOffstage provides off) {
                Box(Modifier.offstage(off)) { content(s) }
            }
        }
    }
}

/** Waits out the frame that composes and draws a page just swapped in. */
internal suspend fun awaitPage() { repeat(2) { androidx.compose.runtime.withFrameNanos { } } }

/** True for a screen that is composed but not on show: it must not act, listen for Back or set the stage. */
val LocalOffstage = androidx.compose.runtime.compositionLocalOf { false }

/**
 * Keeps a screen measured but never places it, so it is not drawn and takes no focus. Coming
 * back to it is then one placement, where composing it again took this TV 200 to 300 ms.
 */
private fun Modifier.offstage(off: Boolean): Modifier = this
    .layout { measurable, constraints ->
        val p = measurable.measure(constraints)
        layout(p.width, p.height) { if (!off) p.place(0, 0) }
    }
    // Back still has to reach the screen on show.
    .onPreviewKeyEvent { off && it.key != Key.Back }

/** The corners a card's picture has in focus, which is where it sets off and lands. */
private val MorphShape = androidx.compose.foundation.shape.RoundedCornerShape(CardRadius)

/**
 * The pressed card's picture, crossing between two screens over both of them: going in, it
 * grows out of the card and dissolves into the page; coming back, it gathers into the card.
 * One picture, already in memory, moved by its layer alone.
 */
@Composable
fun MorphFlight() {
    val f = Morph.flight ?: return
    val density = LocalDensity.current
    key(f) {
        val t = remember { Animatable(0f) }
        LaunchedEffect(Unit) {
            t.animateTo(1f, tween(f.ms + 40, easing = androidx.compose.animation.core.FastOutSlowInEasing))
            if (Morph.flight === f) Morph.flight = null
        }
        Box(Modifier.fillMaxSize()) {
            AsyncImage(
                f.picture, null,
                Modifier
                    .offset { IntOffset(f.rect.left.roundToInt(), f.rect.top.roundToInt()) }
                    .size(with(density) { f.rect.width.toDp() }, with(density) { f.rect.height.toDp() })
                    .graphicsLayer {
                        // How far out of the card the picture is: 0 on it, 1 gone into the page.
                        val out = if (f.forward) t.value else 1f - t.value
                        val s = 1f + 0.9f * out
                        scaleX = s; scaleY = s
                        // It heads for the middle of the screen as it grows, as a page opening would.
                        translationX = (f.screen.width / 2f - f.rect.center.x) * 0.3f * out
                        translationY = (f.screen.height / 2f - f.rect.center.y) * 0.3f * out
                        // Whole for the first third of the way, then gone by nine tenths. Coming
                        // back it also thins out as it lands, so the card under it (its badge, its
                        // logo) is seen through it instead of popping in when it is taken away.
                        val landing = if (f.forward) 1f else (out / 0.12f).coerceIn(0f, 1f)
                        alpha = (1f - (out - 0.3f) / 0.6f).coerceIn(0f, 1f) * landing
                        compositingStrategy = CompositingStrategy.ModulateAlpha
                        shape = MorphShape
                        clip = true
                    },
                contentScale = ContentScale.Crop,
            )
        }
    }
}

/**
 * A row that begins or ends beside something else (the sidebar's pill, a keyboard) fades out at
 * that edge instead of being cut by it. It draws the row into a layer of its own to do so, which
 * is affordable for a strip and not for a page: use it on rows, never on whole screens. The
 * layer also clips, so give the row padding enough for its cards' lift and shadow.
 */
internal fun Modifier.fadeEdges(start: Dp = 0.dp, end: Dp = 0.dp): Modifier = this
    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
    .drawWithContent {
        drawContent()
        val clear = androidx.compose.ui.graphics.Color.Transparent; val keep = androidx.compose.ui.graphics.Color.Black
        if (start > 0.dp) drawRect(
            androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(clear, keep), startX = 0f, endX = start.toPx()),
            size = androidx.compose.ui.geometry.Size(start.toPx(), size.height), blendMode = androidx.compose.ui.graphics.BlendMode.DstIn,
        )
        if (end > 0.dp) drawRect(
            androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(keep, clear), startX = size.width - end.toPx(), endX = size.width),
            topLeft = androidx.compose.ui.geometry.Offset(size.width - end.toPx(), 0f),
            size = androidx.compose.ui.geometry.Size(end.toPx(), size.height), blendMode = androidx.compose.ui.graphics.BlendMode.DstIn,
        )
    }
