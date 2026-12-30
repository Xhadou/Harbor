package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.unit.dp

/** How far along this is; `at` null: not on the way any more. */
internal class StepCount(val count: Int, val at: Int?)

private val MarkSize = 52.dp
private val MarkTop = 34.dp
/** From the mark to a step's question. */
private val StepTop = MarkTop + MarkSize + 14.dp
/** The dots' own room at the foot. */
private val Foot = 58.dp

/**
 * The page the steps change on (the Mac's SignInPage.swift): the mark over them, the dots at the foot, and the update card
 * while there is one. Everything stands as if the keyboard were up, which takes the lower half: nothing moves as it comes
 * or goes, and the question is always over it. `placed`: this step has its own place for the mark, a [MarkSpot], to which
 * it glides; everywhere else it stays where it is.
 */
@Composable
internal fun <P : Any> StepFrame(model: AppModel, page: P, depth: Int = 0, count: StepCount? = null, placed: Boolean = false, step: @Composable (P) -> Unit) {
    val room = remember { StepRoom() }
    val glide = animateFloatAsState(if (placed) 1f else 0f, stepSpring(0.001f), label = "mark")
    CompositionLocalProvider(LocalStepRoom provides room) {
        Box(Modifier.fillMaxSize().onPlaced { room.frame = it }) {
            Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
                StepStage(page, depth, Modifier.weight(1f).fillMaxWidth(), step)
                Box(Modifier.onFocusChanged { room.away = it.hasFocus }) {
                    UpdateCard(model, { runCatching { room.first?.requestFocus() } }, Modifier.padding(bottom = Foot).asideWhileTyping())
                }
            }
            if (count != null) StepDots(count, Modifier.align(Alignment.BottomCenter).padding(bottom = 36.dp).asideWhileTyping())
            HarborMark(
                MarkSize,
                Modifier.align(Alignment.TopCenter).padding(top = MarkTop).graphicsLayer {
                    val to = room.spot ?: return@graphicsLayer
                    val home = Offset((room.frame?.size?.width ?: return@graphicsLayer) / 2f - MarkSize.toPx() / 2, MarkTop.toPx())
                    translationX = (to.x - home.x) * glide.value
                    translationY = (to.y - home.y) * glide.value
                }.arrive(Unit, 0),
            )
        }
    }
}

/** The keyboard covers what is under the field, or half of it: it is gone while someone types. */
@Composable
internal fun Modifier.asideWhileTyping(): Modifier {
    val seen = animateFloatAsState(if (LocalStepRoom.current.typing == null) 1f else 0f, tween(LocalFx.current.liftMs), label = "aside")
    return litBy { seen.value }
}

/** A step's own place for the page's mark. */
@Composable
internal fun MarkSpot(modifier: Modifier = Modifier) {
    val room = LocalStepRoom.current
    Box(modifier.size(MarkSize).onGloballyPositioned { me -> room.frame?.takeIf { it.isAttached }?.let { room.spot = it.localPositionOf(me, Offset.Zero) } })
}

/** The parts of a step under the mark, one under the other. */
@Composable
internal fun StepColumn(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().padding(start = 96.dp, end = 96.dp, top = StepTop), horizontalAlignment = Alignment.CenterHorizontally, content = content)

private const val DOTS = 5

@Composable
private fun StepDots(steps: StepCount, modifier: Modifier) {
    val at = kept(steps.at != null, steps.at ?: 0)
    val many = animateFloatAsState(kept(steps.at != null, steps.count).toFloat(), tween(400), label = "count")
    val seen = animateFloatAsState(if (steps.at == null) 0f else 1f, tween(400), label = "dots")
    val lit = List(DOTS) { i -> animateFloatAsState(if (i == at) 0.9f else 0.22f, tween(400), label = "dot") }
    Canvas(modifier.size(((DOTS - 1) * 15 + 6).dp, 6.dp)) {
        for (i in 0 until DOTS) {
            val here = (many.value - i).coerceIn(0f, 1f) * seen.value
            if (here > 0f) drawCircle(H.text, 3.dp.toPx(), Offset(center.x + (i - (many.value - 1) / 2) * 15.dp.toPx(), center.y), lit[i].value * here)
        }
    }
}
