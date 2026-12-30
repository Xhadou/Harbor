package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

/** What the steps of one page share with the page around them. */
@Stable
internal class StepRoom {
    /** What the remote points at when the step that is up comes in, and when the update card goes. */
    var first: FocusRequester? = null
    /** The remote is on the update card, which stays as the steps change: it is left there. */
    var away = false
    /** The field someone is typing in; the next step's takes the keyboard over from it. */
    var typing by mutableStateOf<Any?>(null)
    /** Where a step has a place of its own for the mark, in the frame. */
    var spot by mutableStateOf<Offset?>(null)
    var frame: LayoutCoordinates? = null
}

internal val LocalStepRoom = compositionLocalOf { StepRoom() }
private val LocalUpStep = compositionLocalOf<UpStep?> { null }

/** One of the Mac's springs, by how long it takes. It settles without going past its end. */
internal fun <T> stepSpring(threshold: T? = null): FiniteAnimationSpec<T> = spring(dampingRatio = 1f, stiffness = 110f, visibilityThreshold = threshold)

private val easeOut = CubicBezierEasing(0f, 0f, 0.58f, 1f)
private const val STAGGER_MS = 45L
private const val LEAVE_MS = 200
private const val COME_MS = 360

/**
 * Shows one step at a time (the Mac's StepStage.swift). The one that leaves slides away to the side it was read from while
 * the next comes from the other, and the other way round on the way back. `depth`: how far in the page is; a smaller one
 * than before is a way back.
 */
@Composable
internal fun <P : Any> StepStage(page: P, depth: Int, modifier: Modifier = Modifier, step: @Composable (P) -> Unit) {
    val steps = remember { Steps(page, depth) }
    steps.turn(page, depth)
    val together = LocalFx.current.stepsOverlap
    LaunchedEffect(page) { if (steps.up.size > 1) { delay(1_200); steps.settle() } }
    Box(modifier) {
        for (u in steps.up) key(u.page) {
            val here = u.page == page
            var due by remember { mutableStateOf(together || !u.moved) }
            LaunchedEffect(Unit) { if (!due) { delay(LEAVE_MS + 20L); due = true } }
            Box(Modifier.fillMaxSize().zIndex(if (here) 1f else 0f).inReach(here)) {
                @Suppress("UNCHECKED_CAST")
                if (due) CompositionLocalProvider(LocalUpStep provides u) { step(u.page as P) }
            }
        }
    }
}

/**
 * A step that leaves is seen for a moment longer, but the remote doesn't find it. What has the focus keeps it till the next
 * step takes it, so it is never nowhere. The group is there all the time: one put over what has the focus, or taken away
 * from over it, loses it to the first thing on the page.
 */
@OptIn(ExperimentalComposeUiApi::class)
private fun Modifier.inReach(here: Boolean) =
    focusProperties { enter = { if (here) FocusRequester.Default else FocusRequester.Cancel } }.focusGroup().then(if (here) Modifier else Modifier.clearAndSetSemantics { })

/** For what a step points the remote at when it comes in. `types`: it is a field, which takes over from someone who is typing instead. */
@Composable
internal fun stepFocus(here: Boolean, types: Boolean = false): FocusRequester {
    val spot = remember { FocusRequester() }
    val room = LocalStepRoom.current
    SideEffect { if (here) room.first = spot }
    val keyboard = LocalSoftwareKeyboardController.current
    LaunchedEffect(here) {
        if (!here) return@LaunchedEffect
        // Nothing to type on this one.
        if (!types && room.typing != null) { room.typing = null; keyboard?.hide() }
        if (!room.away && room.typing == null) spot.take()
    }
    return spot
}

/** Asks till it is there to be given: a page just swapped in may not be yet. */
internal suspend fun FocusRequester.take() {
    repeat(20) { if (runCatching { requestFocus() }.isSuccess) return; delay(60) }
}

/**
 * Moves with its step, a little after the part above it. Only the part's own layer moves and fades, and each fade
 * modulates its draws, so it is the same movement on every tier; a weak TV has one step in it at a time.
 */
@Composable
internal fun Modifier.stepPart(order: Int): Modifier {
    val step = LocalUpStep.current ?: return this
    val together = LocalFx.current.stepsOverlap
    val x = remember { Animatable(step.from) }
    val seen = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(step) {
        // Timed by the clock, so it begins once the step is built, or a slow TV would skip most of it.
        awaitPage()
        val after = order * STAGGER_MS
        // What is under way goes on till the next is due, and hands it its speed.
        launch { snapshotFlow { step.at }.collectLatest { to -> delay(after); scope.launch { x.animateTo(to, stepSpring(0.002f)) } } }
        launch {
            snapshotFlow { step.at == 0f }.collectLatest { here ->
                // The one that leaves is gone before the next is read.
                delay(if (!here) after * 6 / 10 else if (together && step.moved) after + 130 else after)
                scope.launch { seen.animateTo(if (here) 1f else 0f, tween(if (here) COME_MS else LEAVE_MS, easing = easeOut)) }
            }
        }
    }
    return graphicsLayer {
        alpha = seen.value
        translationX = x.value * 150.dp.toPx()
        compositingStrategy = CompositingStrategy.ModulateAlpha
    }
}

/** What a step shows while it is the one that is up; as it leaves it stays as it was. */
@Composable
internal fun <T> kept(here: Boolean, now: T): T {
    val last = remember { Last(now) }
    if (here) last.it = now
    return last.it
}
private class Last<T>(var it: T)
