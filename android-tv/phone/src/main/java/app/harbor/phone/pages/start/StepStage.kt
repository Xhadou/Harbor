package app.harbor.phone.pages.start

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Motion
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

/** A step that is up, or on its way there or away. */
@Stable
class UpStep internal constructor(val page: Any, internal val from: Float, private val among: Steps) {
    /** 0 is in place, 1 still to come, -1 passed. */
    internal var at by mutableFloatStateOf(0f)
    /** Another step than the first has been here. */
    internal val moved: Boolean get() = among.moved
}

/** Which steps are up. */
@Stable
internal class Steps(private var page: Any, private var depth: Int) {
    var up by mutableStateOf(listOf(UpStep(page, 0f, this)))
        private set
    var moved = false
        private set

    fun turn(to: Any, deep: Int) {
        if (to != page) {
            val side = if (deep >= depth) 1f else -1f
            up.firstOrNull { it.page == page }?.at = -side
            // One called back while it still leaves turns round where it is.
            up.firstOrNull { it.page == to }?.let { it.at = 0f } ?: run { up = up + UpStep(to, side, this) }
            page = to
            moved = true
        }
        depth = deep
    }

    fun settle() { up = up.filter { it.page == page } }
}

internal val LocalUpStep = compositionLocalOf<UpStep?> { null }

/**
 * Shows one step at a time. The one that leaves slides away to the side it was read from while the next comes from the
 * other, and the other way round on the way back. `depth`: how far in the page is; a smaller one than before is a way back.
 */
@Composable
internal fun <P : Any> StepStage(page: P, depth: Int, modifier: Modifier = Modifier, step: @Composable (P) -> Unit) {
    val steps = remember { Steps(page, depth) }
    steps.turn(page, depth)
    LaunchedEffect(page) { if (steps.up.size > 1) { rest(1_000); steps.settle() } }
    Box(modifier, contentAlignment = Alignment.TopCenter) {
        for (u in steps.up) key(u.page) {
            val here = u.page == page
            Box(Modifier.zIndex(if (here) 1f else 0f).then(if (here) Modifier else Modifier.outOfReach())) {
                @Suppress("UNCHECKED_CAST")
                CompositionLocalProvider(LocalUpStep provides u) { step(u.page as P) }
            }
        }
    }
}

/** Seen for a moment longer, but no finger, key or screen reader finds it. What has the keyboard keeps it till the next step takes it. */
private fun Modifier.outOfReach() = clearAndSetSemantics { }
    .focusProperties { onEnter = { cancelFocusChange() } }.focusGroup()
    .pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent(PointerEventPass.Initial).changes.forEach { it.consume() } } }

/** For a step's field: it takes the keyboard from the one before it, which holds on to it till then. Only the page's first step waits to be touched. */
@Composable
internal fun stepFocus(here: Boolean): FocusRequester {
    val field = remember { FocusRequester() }
    val step = LocalUpStep.current
    LaunchedEffect(here) { if (here && step?.moved == true) field.requestFocus() }
    return field
}

private val easeOut = CubicBezierEasing(0f, 0f, 0.58f, 1f)

/** Moves with its step, a little after the part above it. */
@Composable
internal fun Modifier.stepPart(order: Int): Modifier {
    val step = LocalUpStep.current ?: return this
    val reduced = LocalReduced.current
    val x = remember { Animatable(step.from) }
    val seen = remember { Animatable(if (step.from == 0f) 1f else 0f) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(step) {
        val after = order * 45L
        // What is under way goes on till the next is due, and hands it its speed.
        launch { snapshotFlow { step.at }.collectLatest { to -> rest(after); scope.launch { x.animateTo(to, Motion.step.spec(0.002f)) } } }
        launch {
            snapshotFlow { step.at == 0f }.collectLatest { here ->
                // The one that leaves is gone before the next is read.
                rest(if (here) after + (if (reduced) 100 else 130) else after * 6 / 10)
                scope.launch { seen.animateTo(if (here) 1f else 0f, tween(if (here) 360 else 200, easing = easeOut)) }
            }
        }
    }
    val side = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    return graphicsLayer {
        alpha = seen.value
        if (!reduced) translationX = x.value * side * 150.dp.toPx()
    }
}

/** Waits by the clock the animations go by. */
private suspend fun rest(ms: Long) = delay((ms * (currentCoroutineContext()[MotionDurationScale]?.scaleFactor ?: 1f)).toLong())
