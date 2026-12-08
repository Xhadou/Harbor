package app.harbor.tv

import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

/**
 * A page that moves only to its stops (the title page, a person's page): its top, then each part
 * under it in turn. Holds the page's scroll and where its content lies, for the parts that come
 * to rest in it.
 */
internal class StopPage(val scroll: ScrollState) {
    var content: LayoutCoordinates? = null
}

/** On a page of stops a focused card moves nothing by itself: the page goes only to its stops. */
@OptIn(ExperimentalFoundationApi::class)
internal object Still : androidx.compose.foundation.gestures.BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float = 0f
}

/** The page's top: with the focus anywhere in it, the page goes back to its very top. */
@Composable
internal fun Modifier.stopTop(page: StopPage): Modifier {
    val fx = LocalFx.current
    val scope = rememberCoroutineScope()
    return onFocusChanged { if (it.hasFocus) scope.launch { page.scroll.animateScrollTo(0, tween(fx.liftMs + 280, easing = Settle)) } }
}

/**
 * A part of the page under its top (episodes, cast, a row of work, About). When the focus comes
 * into it the page settles with its heading on one line near the top of the screen, every time,
 * and what is above it has faded out by then: the page is never left resting with a row or a
 * line of words cut in half. `rest`: how far down the screen its top comes to. `top`: the part
 * shows with the page's top (a person's first row), so the focus in it takes the page back up.
 */
@Composable
internal fun Stop(page: StopPage, rest: Dp = 46.dp, top: Boolean = false, content: @Composable () -> Unit) {
    val fx = LocalFx.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val restPx = with(density) { rest.toPx() }
    val band = with(density) { 70.dp.toPx() }
    val y = remember { mutableFloatStateOf(0f) }
    Column(
        Modifier
            // Measured against the page's own content, not the screen: the screen is scaled
            // while the page opens, and a place read then would be wrong for good.
            .onPlaced { me -> page.content?.takeIf { it.isAttached }?.let { y.floatValue = it.localPositionOf(me, Offset.Zero).y } }
            .onFocusChanged {
                if (it.hasFocus) scope.launch {
                    val to = if (top) 0 else (y.floatValue - restPx).toInt().coerceAtLeast(0)
                    page.scroll.animateScrollTo(to, tween(fx.liftMs + 280, easing = Settle))
                }
            }
            .graphicsLayer {
                alpha = ((y.floatValue - page.scroll.value + band) / (restPx + band)).coerceIn(0f, 1f)
                compositingStrategy = CompositingStrategy.ModulateAlpha
            },
    ) { content() }
}
