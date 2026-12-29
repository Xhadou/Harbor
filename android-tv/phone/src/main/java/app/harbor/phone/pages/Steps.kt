package app.harbor.phone.pages

import androidx.activity.BackEventCompat
import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.phone.base.Step
import app.harbor.phone.look.Grows
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Motion
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/** Where each card that opens a page stands, asked only when one is opened or closed. */
class CardPlaces : Grows {
    class Place(val at: Rect, val corner: Dp)

    private val cards = HashMap<String, Pair<LayoutCoordinates, Dp>>()

    @Composable
    override fun card(modifier: Modifier, key: String, corner: Dp): Modifier = modifier.onPlaced { cards[key] = it to corner }

    fun of(key: String?): Place? {
        val (card, corner) = cards[key ?: return null] ?: return null
        // One that has scrolled away or is another page's by now.
        if (!card.isAttached) { cards.remove(key); return null }
        val root = card.findRootCoordinates()
        val at = root.localBoundingBoxOf(card, clipBounds = false)
        return Place(at, corner).takeIf { at.width > 0 && at.overlaps(Rect(0f, 0f, root.size.width.toFloat(), root.size.height.toFloat())) }
    }
}

/** A page on the screen, or on its way there or back. */
@Stable
internal class Layer(val step: Step?, val depth: Int, at: Float = 1f) {
    val key: String? get() = step?.id
    /** 0 at its card, 1 where it stands. */
    val there = Animatable(at)
    var place by mutableStateOf<CardPlaces.Place?>(null)
    var leaves by mutableStateOf(false)
    /** The back gesture: how far, and from which side. */
    var swiped by mutableFloatStateOf(0f)
    var side by mutableFloatStateOf(1f)
    var fades by mutableStateOf(false)
}

/** What is done with the pages when another one is to stand on top. */
internal enum class Turn { Stay, On, Back, Swap }

internal fun turn(steps: List<Step>, now: Layer): Turn = when {
    steps.lastOrNull()?.id == now.key -> Turn.Stay
    now.step == null || steps.any { it.id == now.key } -> Turn.On
    // A page that turned out to be another (`Way.turn`).
    steps.size == now.depth && steps.last().from == now.step.from -> Turn.Swap
    else -> Turn.Back
}

/**
 * A tab's pages over each other. The one that is opened grows out of its card, and goes back into it; the back gesture
 * already draws it away from the edges. Only what is seen is there: the page below is put back as it was left.
 */
@Composable
internal fun Steps(steps: List<Step>, places: CardPlaces, goesBack: Boolean, back: () -> Unit, page: @Composable (Step?) -> Unit) {
    val reduced = LocalReduced.current
    val layers = remember { mutableStateListOf(Layer(steps.lastOrNull(), steps.size)) }
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val scope = rememberCoroutineScope()
    val now by rememberUpdatedState(steps)

    LaunchedEffect(steps.lastOrNull()?.id) {
        val top = layers.lastOrNull { !it.leaves } ?: layers.last()
        val aim = steps.lastOrNull()
        when (turn(steps, top)) {
            Turn.Stay -> top.leaves = false
            Turn.On, Turn.Swap -> layers += Layer(aim, steps.size, 0f).apply {
                // Asked while its card is still in place.
                if (turn(steps, top) == Turn.Swap) { place = null; fades = true } else place = places.of(aim?.from)
            }
            Turn.Back -> {
                top.leaves = true
                if (layers.none { it.key == aim?.id }) layers.add(layers.indexOf(top), Layer(aim, steps.size))
                // Two pages closed at once go together.
                layers.drop(layers.indexOfFirst { it.key == aim?.id } + 1).forEach { it.leaves = true }
                // The page below stands there again, with its cards, before anything moves.
                repeat(2) { withFrameNanos { } }
                top.place = places.of(top.step?.from)
            }
        }
        val stays = layers.last { !it.leaves }
        // Making a page takes longer than a frame: it moves once it is there.
        if (stays.there.value == 0f) repeat(2) { withFrameNanos { } }
        coroutineScope {
            for (l in layers.toList()) launch {
                l.there.animateTo(if (l.leaves) 0f else 1f, Motion.pick(if (l.leaves) Motion.close else Motion.open, reduced))
                if (l.leaves) layers.remove(l)
            }
        }
        layers.removeAll { it !== stays }
    }

    PredictiveBackHandler(goesBack && steps.isNotEmpty()) { swipe ->
        val top = layers.lastOrNull { it.key == now.lastOrNull()?.id }
        var below: Layer? = null
        try {
            swipe.collect { e ->
                if (top == null || reduced) return@collect
                if (below == null && layers.size == 1) below = Layer(now.dropLast(1).lastOrNull(), now.size - 1).also { layers.add(0, it) }
                top.side = if (e.swipeEdge == BackEventCompat.EDGE_RIGHT) -1f else 1f
                top.swiped = e.progress
            }
            back()
        } catch (e: CancellationException) {
            if (top != null) scope.launch {
                animate(top.swiped, 0f, animationSpec = Motion.quick.spec()) { v, _ -> top.swiped = v }
                // Unless it was opened after all meanwhile.
                below?.let { if (now.lastOrNull()?.id == top.key) layers.remove(it) }
            }
            throw e
        }
    }

    Box(Modifier.fillMaxSize()) {
        layers.forEachIndexed { i, layer ->
            key(layer.key) {
                Box(Modifier.fillMaxSize().stands(layer, reduced, rtl) { layers.getOrNull(i + 1)?.there?.value ?: 0f }) { page(layer.step) }
            }
        }
    }
}

/** `over`: how much of the page on top of this one is there. */
private fun Modifier.stands(layer: Layer, reduced: Boolean, rtl: Boolean, over: () -> Float) = graphicsLayer {
    val there = layer.there.value
    val swiped = layer.swiped
    if (there >= 1f && swiped == 0f) return@graphicsLayer
    if (reduced || layer.fades) { alpha = there; return@graphicsLayer }
    val by = 1 - 0.1f * swiped
    val full = Rect(size.width * (1 - by) / 2 + 8.dp.toPx() * swiped * layer.side, size.height * (1 - by) / 2, 0f, 0f).let { Rect(it.left, it.top, it.left + size.width * by, it.top + size.height * by) }
    val round = 28.dp.toPx() * minOf(1f, swiped * 4)
    val place = layer.place
    val now = if (place != null) lerp(place.at, full, there)
    else full.translate((1 - there) * size.width * 0.2f * (if (rtl) -1 else 1), 0f)
    val scale = (now.width / size.width).coerceAtLeast(0.01f)
    transformOrigin = TransformOrigin(0f, 0f)
    scaleX = scale; scaleY = scale
    translationX = now.left; translationY = now.top
    // At its card it is as good as gone, and the card's own picture is there again.
    alpha = if (place != null) (there * 3).coerceIn(0f, 1f) else there.coerceIn(0f, 1f)
    clip = true
    shape = Cut(now.height / scale, (if (place != null) place.corner.toPx() * (1 - there) + round * there else round) / scale)
}.drawWithContent {
    drawContent()
    val dark = over().coerceIn(0f, 1f) * 0.45f
    if (dark > 0 && !reduced) drawRect(Color.Black.copy(alpha = dark))
}

/** The page's upper part, as high as what it goes to is in shape. */
private class Cut(private val high: Float, private val round: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline =
        Outline.Rounded(RoundRect(0f, 0f, size.width, high.coerceAtMost(size.height), CornerRadius(round)))
}
