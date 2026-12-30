package app.harbor.phone.look

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.referentialEqualityPolicy
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import dev.chrisbanes.haze.hazeSource
import dev.chrisbanes.haze.rememberHazeState
import kotlin.math.roundToInt

/** A line of a menu. */
sealed interface MenuItem {
    data class Deed(val words: String, val symbol: String? = null, val danger: Boolean = false, val enabled: Boolean = true, val on: Boolean = false, val go: () -> Unit) : MenuItem
    data class Sub(val words: String, val symbol: String? = null, val items: List<MenuItem>) : MenuItem
    /** Words that do nothing: a heading, or how something stands. */
    data class Words(val words: String) : MenuItem
    data object Line : MenuItem
}

@Stable
class MenuDesk {
    internal class Open(val at: Rect, val picture: GraphicsLayer?, val items: List<MenuItem>)

    internal var open by mutableStateOf<Open?>(null)
    /** Stays until the menu has gone down again. */
    internal var shown by mutableStateOf<Open?>(null)
    internal var stage: LayoutCoordinates? = null
    val isOpen: Boolean get() = open != null
    fun close() { open = null }
}

val LocalMenus = staticCompositionLocalOf { MenuDesk() }

/** Pressed it does the one, held it lifts and shows what else can be done with it. Goes on the part that lifts. */
@Composable
fun Modifier.holdMenu(source: MutableInteractionSource? = null, label: String? = null, enabled: Boolean = true, items: () -> List<MenuItem>, go: () -> Unit): Modifier {
    val desk = LocalMenus.current
    val picture = rememberGraphicsLayer()
    val feel = LocalHapticFeedback.current
    // By identity: two references to a local function are equal even when they hold different values.
    val now = remember { mutableStateOf(items, referentialEqualityPolicy()) }.also { it.value = items }
    val at = remember { arrayOfNulls<LayoutCoordinates>(1) }
    return onGloballyPositioned { at[0] = it }
        .drawWithContent {
            val lifted = desk.shown?.picture === picture
            if (lifted || desk.open?.picture === picture) picture.record { this@drawWithContent.drawContent() }
            // The lifted one is drawn on top; words without a ground would be seen twice.
            if (!lifted) drawContent()
        }
        .combinedClickable(source, null, enabled, label, Role.Button, onLongClickLabel = tr("More"), onLongClick = {
            val stage = desk.stage; val here = at[0]
            val all = now.value()
            if (stage != null && here?.isAttached == true && all.isNotEmpty()) {
                feel.performHapticFeedback(HapticFeedbackType.LongPress)
                desk.open = MenuDesk.Open(stage.localBoundingBoxOf(here, clipBounds = false), picture, all)
            }
        }, onClick = go)
}

/** A control that opens a menu when pressed. */
@Composable
fun MenuButton(items: () -> List<MenuItem>, label: String?, modifier: Modifier = Modifier, enabled: Boolean = true, content: @Composable BoxScope.() -> Unit) {
    val desk = LocalMenus.current
    val source = remember { MutableInteractionSource() }
    val at = remember { arrayOfNulls<LayoutCoordinates>(1) }
    Box(
        modifier.onGloballyPositioned { at[0] = it }.sinks(source, 0.94f).clickable(source, null, enabled, role = Role.DropdownList) {
            val stage = desk.stage; val here = at[0]
            if (stage != null && here?.isAttached == true) desk.open = MenuDesk.Open(stage.localBoundingBoxOf(here, clipBounds = false), null, items())
        }.then(if (label != null) Modifier.semantics { contentDescription = label } else Modifier),
        Alignment.Center, content = content,
    )
}

/** Where menus come up: around the app, and around what stands in a sheet. `over`: what the shade also covers above it. */
@Composable
fun MenuStage(modifier: Modifier = Modifier, over: Dp = 0.dp, content: @Composable BoxScope.() -> Unit) {
    val desk = remember { MenuDesk() }
    val behind = rememberHazeState()
    val out = remember { Animatable(0f) }
    val open = desk.open
    val opens = Motion.open.here<Float>(); val closes = Motion.close.here<Float>()
    LaunchedEffect(open) {
        if (open != null) { out.snapTo(0f); desk.shown = open; out.animateTo(1f, opens) } else { out.animateTo(0f, closes); desk.shown = null }
    }
    Box(modifier.onGloballyPositioned { desk.stage = it }) {
        // Only while a menu is there: what glass shows costs a second drawing.
        Box(if (desk.shown != null) Modifier.hazeSource(behind) else Modifier) { CompositionLocalProvider(LocalMenus provides desk) { content() } }
        desk.shown?.let { s -> CompositionLocalProvider(LocalBehind provides behind) { MenuLayer(s, over, { out.value }, desk::close) } }
    }
    // Only there while it is open, so that it comes before the handlers of pages opened since.
    if (open != null) BackHandler { desk.close() }
}

@Composable
private fun BoxScope.MenuLayer(open: MenuDesk.Open, over: Dp, out: () -> Float, close: () -> Unit) {
    val reduced = LocalReduced.current
    val room = WindowInsets.safeDrawing
    val density = LocalDensity.current
    Box(
        Modifier.matchParentSize().pointerInput(Unit) { detectTapGestures { close() } }.drawBehind {
            drawRect(Color.Black, Offset(0f, -over.toPx()), Size(size.width, size.height + over.toPx()), alpha = 0.45f * out())
            val p = open.picture ?: return@drawBehind
            if (p.isReleased) return@drawBehind
            val by = 1 + (if (reduced) 0f else 0.05f) * out()
            withTransform({ translate(open.at.left, open.at.top); scale(by, by, Offset(open.at.width / 2, open.at.height / 2)) }) { drawLayer(p) }
        },
    )
    var path by remember(open) { mutableStateOf(listOf(open.items)) }
    val shape = RoundedCornerShape(26.dp)
    var origin by remember(open) { mutableStateOf(TransformOrigin(0f, 0f)) }
    Box(
        Modifier.layout { m, c ->
            val edge = 12.dp.roundToPx(); val gap = 10.dp.roundToPx()
            val top = room.getTop(density) + edge; val bottom = c.maxHeight - room.getBottom(density) - edge
            val below = bottom - (open.at.bottom.roundToInt() + gap); val above = open.at.top.roundToInt() - gap - top
            val p = m.measure(c.copy(minWidth = 0, minHeight = 0, maxHeight = maxOf(below, above, (bottom - top) * 6 / 10)))
            val x = (if (open.at.center.x < c.maxWidth / 2f) open.at.left.roundToInt() else open.at.right.roundToInt() - p.width).coerceIn(edge, maxOf(edge, c.maxWidth - edge - p.width))
            // A tall card leaves no room under it: the menu then lies over its lower part.
            val y = when {
                p.height <= below -> open.at.bottom.roundToInt() + gap
                p.height <= above -> open.at.top.roundToInt() - gap - p.height
                else -> bottom - p.height
            }
            origin = TransformOrigin(((open.at.center.x - x) / p.width).coerceIn(0f, 1f), if (y + p.height / 2 > open.at.center.y) 0f else 1f)
            layout(c.maxWidth, c.maxHeight) { p.place(x, y) }
        }.graphicsLayer {
            val t = out()
            alpha = (t * 1.6f).coerceAtMost(1f)
            if (!reduced) { scaleX = 0.4f + 0.6f * t; scaleY = 0.4f + 0.6f * t }
            transformOrigin = origin
        }.width(262.dp).glass(shape, Color.Black.copy(alpha = 0.4f)).semantics { paneTitle = tr("More") },
    ) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(vertical = 8.dp)) {
            if (path.size > 1) MenuRow(tr("Back"), "chevron.backward") { path = path.dropLast(1) }
            for (item in path.last()) when (item) {
                MenuItem.Line -> Box(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 7.dp).height(0.5.dp).background(Color.White.copy(alpha = 0.2f)))
                is MenuItem.Words -> Text(item.words, Modifier.padding(horizontal = 18.dp, vertical = 8.dp), Theme.inkMuted, style = Type.footnote)
                is MenuItem.Sub -> MenuRow(item.words, item.symbol, leads = true) { path = path + listOf(item.items) }
                is MenuItem.Deed -> MenuRow(item.words, item.symbol, item.danger, item.enabled, item.on) { close(); item.go() }
            }
        }
    }
}

@Composable
private fun MenuRow(words: String, symbol: String?, danger: Boolean = false, enabled: Boolean = true, on: Boolean = false, leads: Boolean = false, go: () -> Unit) {
    val ink = if (danger) Theme.danger else Theme.ink
    Row(
        Modifier.fillMaxWidth().press(enabled, to = 0.98f, go = go).heightIn(min = 48.dp).alpha(if (enabled) 1f else 0.4f).padding(horizontal = 18.dp, vertical = 8.dp),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
    ) {
        if (symbol != null) Symbol(symbol, size = 21.dp, tint = ink)
        Text(words, Modifier.weight(1f), ink, style = Type.body)
        if (on) Symbol("checkmark", size = 18.dp, label = tr("On"))
        if (leads) Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle)
    }
}
