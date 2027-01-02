package app.harbor.phone.pages

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.pulltorefresh.pullToRefresh
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalBarDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.Step
import app.harbor.phone.look.Behind
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalInFront
import app.harbor.phone.look.LocalPageList
import app.harbor.phone.look.LocalPageMoves
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Middled
import app.harbor.phone.look.Fit
import app.harbor.phone.look.Motion
import app.harbor.phone.look.PageMoves
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.SoftMoves
import app.harbor.phone.look.SymbolSwap
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.glass
import app.harbor.phone.look.here
import app.harbor.phone.look.pill
import app.harbor.phone.look.press
import app.harbor.phone.look.softMoves
import app.harbor.phone.look.softly
import kotlinx.coroutines.launch

/** The step whose page this is; null on a tab's first page, which has no way back but its profile's face. */
val LocalStep = staticCompositionLocalOf<Step?> { null }
/** The tab the page stands in. */
val LocalTab = staticCompositionLocalOf { PhoneTab.Home }

/** How high the controls over a page's upper end stand, under the clock. */
val topBar = 56.dp

/** How much of a page's upper end the clock and the controls take. */
@Composable
fun topRoom(): Dp = WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + topBar

/**
 * A page: its large name (or, with [art], a picture to the top edge that the page's first item draws), what is
 * on it down a list, the way back at its upper start and what it can do at its upper end. The name comes into
 * the bar once the large one, or [until] of the picture, has gone under the clock. [again]: what a pull down
 * asks anew. [spacing] stands between the items. With [art] and [head] the picture is the [head], and the
 * name stands over it, level with the controls.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PageFrame(
    title: String, modifier: Modifier = Modifier, state: LazyListState = rememberLazyListState(), art: Boolean = false, until: Dp = 0.dp,
    spacing: Dp = Theme.rows, again: (suspend () -> Unit)? = null, note: String? = null, end: @Composable RowScope.() -> Unit = {}, bare: Boolean = false, glow: Color? = null,
    /** What stands with the large name, in one piece of the list: a big picture measured from the top. */
    head: (@Composable () -> Unit)? = null,
    content: LazyListScope.() -> Unit,
) {
    val way = LocalWay.current
    val step = LocalStep.current
    val tab = LocalTab.current
    val bar = LocalBarDesk.current
    val density = LocalDensity.current
    val front = LocalInFront.current
    val id = remember { Any() }
    val top = topRoom()

    // How far the page went, as the bar is told: a list of unlike items doesn't know it itself.
    var gone by remember { mutableStateOf(0f) }
    val inFront by rememberUpdatedState(front)
    // Only what the list went is counted, so it never stands past its end.
    fun tell() { if (inFront) bar.moved(gone, Float.MAX_VALUE, id) }
    val moves = remember {
        object : NestedScrollConnection {
            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (consumed.y != 0f) {
                    gone = if (!state.canScrollBackward) 0f else (gone - consumed.y / density.density).coerceAtLeast(1f)
                    tell()
                }
                return Offset.Zero
            }
        }
    }
    LaunchedEffect(front) { if (front) { if (gone <= 0f) bar.opens(); tell() } }
    LaunchedEffect(state) { state.interactionSource.interactions.collect { if (it is DragInteraction.Start) bar.touched() } }
    val tops = way.tops[tab] ?: 0
    LaunchedEffect(tops) { if (tops > 0 && step == null) { state.animateScrollToItem(0); gone = 0f; tell() } }

    val soft = softMoves()
    val scope = rememberCoroutineScope()
    var asking by remember { mutableStateOf(false) }
    val pull = rememberPullToRefreshState()
    val reach = with(density) { 90.dp.toPx() }
    val pulled = { (pull.distanceFraction * reach).coerceIn(0f, reach * 1.4f) }
    val down = { if (state.firstVisibleItemIndex == 0) state.firstVisibleItemScrollOffset.toFloat() else 1e6f }
    val line = with(density) { (if (art) until else 40.dp).toPx() }
    val past by remember(line) { derivedStateOf { down() > line } }
    val moved by remember { derivedStateOf { down() > 2f } }

    // Without its name the page moves up to the screen's top, and the other way.
    val named by animateFloatAsState(if (bare) 0f else 1f, Motion.open.here(), label = "name")
    val lit by animateFloatAsState(if (glow == null) 0f else 1f, Motion.open.here(), label = "glow")
    var colour by remember { mutableStateOf(glow) }
    if (glow != null && colour != glow) colour = glow
    // Gone before what comes up has reached its place, and back once that has left it.
    val name = if (LocalReduced.current) soft else remember(soft.move) { SoftMoves(tween(180, 160), soft.move, tween(90)) }

    Behind(modifier.fillMaxSize().background(Theme.canvas).drawBehind {
        colour?.let { glow -> if (lit > 0f) drawRect(Brush.radialGradient(listOf(glow.copy(alpha = 0.45f * lit.coerceIn(0f, 1f)), Color.Transparent), Offset(size.width / 2, 0f), 320.dp.toPx())) }
    }, {
        CompositionLocalProvider(LocalPageMoves provides remember(state, pull) { PageMoves(down, pulled) }, LocalPageList provides state) {
            LazyColumn(
                Modifier.fillMaxSize().then(if (again != null) Modifier.pullToRefresh(asking, pull, threshold = 90.dp) { asking = true; scope.launch { try { again() } finally { asking = false } } } else Modifier)
                    .nestedScroll(moves).imePadding()
                    // A hanging picture gets taller instead, and the rest goes down with its foot.
                    .graphicsLayer { translationY = if (art && head != null) 0f else pulled() },
                state, rememberRoom({ if (art) 0.dp else lerp(top - topBar + 8.dp, top, named) }, LocalBarRoom.current + (40.dp - spacing).coerceAtLeast(0.dp)),
            ) {
                if (art && head != null) softly(soft, spacing) {
                    item("name") {
                        Box {
                            head()
                            if (!bare) Box(Modifier.fillMaxWidth().padding(top = top - topBar, start = if (step == null) Theme.inset else 76.dp, end = 120.dp).height(topBar), Alignment.CenterStart) {
                                Fit(title, Type.largeTitle, Modifier.semantics { heading() }, Theme.ink, least = 0.5f)
                            }
                        }
                    }
                }
                if (!art && !bare) softly(name, spacing) {
                    item("name") {
                        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            Column(Modifier.fillMaxWidth().padding(start = Theme.inset, end = Theme.inset, bottom = if (spacing < 12.dp) 12.dp - spacing else 0.dp), Arrangement.spacedBy(2.dp)) {
                                Text(title, Modifier.semantics { heading() }, style = Type.largeTitle, maxLines = if (bigText) 4 else 2, overflow = TextOverflow.Ellipsis)
                                if (note != null) Text(note, color = Theme.inkMuted, style = Type.subheadline)
                            }
                            head?.invoke()
                        }
                    }
                }
                softly(soft, spacing, down = if (art && head != null) pulled else null) {
                    content()
                }
            }
        }
    }) {
        // What scrolls under the clock and the controls goes into the dark there; a picture at rest doesn't.
        val dark by animateFloatAsState(if (if (art) past else moved) 1f else 0f, Motion.quick.here(), label = "edge")
        Box(Modifier.fillMaxWidth().height(top + 22.dp).graphicsLayer { alpha = dark }.background(edge))
        AnimatedVisibility(asking, Modifier.align(Alignment.TopCenter).padding(top = top - topBar + 8.dp), enter = fadeIn(Motion.quick.here()) + scaleIn(Motion.quick.here(), 0.6f), exit = fadeOut(Motion.quick.here()) + scaleOut(Motion.quick.here(), 0.6f)) {
            Box(Modifier.size(40.dp).glass(pill), Alignment.Center) { Working() }
        }
        Middled(
            Modifier.fillMaxWidth().padding(top = top - topBar).padding(horizontal = 16.dp).heightIn(min = topBar),
            start = { if (step != null) RoundButton("chevron.backward", tr("Back"), size = 48.dp) { way.leave(step.page) } },
            end = { Row(verticalAlignment = Alignment.CenterVertically) { if (step == null) { end(); AnimatedVisibility(!bare, enter = fadeIn(Motion.quick.here()), exit = fadeOut(Motion.quick.here())) { MeButton() } } else end() } },
        ) {
            AnimatedVisibility(past && !asking && !bare, enter = fadeIn(Motion.quick.here()), exit = fadeOut(Motion.quick.here())) {
                Text(title, Modifier.clearAndSetSemantics { }, style = Type.headline, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
            }
        }
    }
}

/** [top] is read as the page is laid out, so a page that moves up isn't made anew for it. */
@Composable
private fun rememberRoom(top: () -> Dp, bottom: Dp): PaddingValues {
    val now by rememberUpdatedState(top)
    return remember(bottom) {
        object : PaddingValues {
            override fun calculateTopPadding() = now()
            override fun calculateBottomPadding() = bottom
            override fun calculateLeftPadding(layoutDirection: LayoutDirection) = 0.dp
            override fun calculateRightPadding(layoutDirection: LayoutDirection) = 0.dp
        }
    }
}

private val edge = Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.97f), 0.7f to Color.Black.copy(alpha = 0.94f), 0.85f to Color.Black.copy(alpha = 0.76f), 1f to Color.Transparent)

/** What a page can do, side by side in one piece of glass: for [PageFrame]'s `end`. */
@Composable
fun BarGroup(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) = Row(modifier.glass(pill).heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically, content = content)

/** One of a [BarGroup]. */
@Composable
fun BarAct(symbol: String, label: String, enabled: Boolean = true, go: () -> Unit) =
    Box(Modifier.press(enabled, to = 0.9f, go = go).size(50.dp, 48.dp).semantics { contentDescription = label }, Alignment.Center) { SymbolSwap(symbol, 23.dp) }
