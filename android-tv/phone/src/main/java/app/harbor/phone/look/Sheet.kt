package app.harbor.phone.look

import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.DialogWindowProvider
import androidx.compose.ui.zIndex
import app.harbor.core.base.tr


/** The handle with the room around it. */
private val HANDLE = 21.dp

/** What is on a sheet and isn't saved yet keeps it from being drawn away. */
class SheetHold { var held by mutableStateOf(false) }

private val LocalSheetHold = staticCompositionLocalOf<SheetHold?> { null }

/** While [on], the sheet stays when it is drawn down, and Back asks instead of closing it. */
@Composable
fun HoldsSheet(on: Boolean, ask: () -> Unit) {
    val hold = LocalSheetHold.current
    DisposableEffect(hold, on) {
        hold?.held = on
        onDispose { hold?.held = false }
    }
    BackHandler(on, ask)
}

/** The steps of one sheet: a deeper one comes in from the end and leaves there again, and each is found as it was left. */
@Composable
fun <T> SheetSteps(step: T, depth: Int, back: () -> Unit, content: @Composable ColumnScope.(T) -> Unit) {
    BackHandler(depth > 0, back)
    val focus = LocalFocusManager.current
    LaunchedEffect(depth) { focus.clearFocus() }
    val kept = rememberSaveableStateHolder()
    val spec = Motion.quick.here<Float>()
    val turns = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
    AnimatedContent(step to depth, Modifier.fillMaxSize(), {
        val by = if (targetState.second >= initialState.second) turns else -turns
        (fadeIn(spec) + slideInHorizontally(Motion.quick.spec()) { by * it / 6 }) togetherWith (fadeOut(spec) + slideOutHorizontally(Motion.quick.spec()) { -by * it / 6 })
    }, label = "steps") { (s, _) ->
        kept.SaveableStateProvider("$s") { Column(Modifier.fillMaxSize()) { content(s) } }
    }
}

/** How high a sheet stands: at half height first and pulled up to nearly all of it, all of it at once, or only as high as what is on it. */
enum class Detents { Half, Large, Fits }

/** A sheet for `item`, which comes up when there is one and goes down when it is null again. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun <T : Any> HarborSheet(item: T?, onClose: () -> Unit, detents: Detents = Detents.Half, content: @Composable ColumnScope.(T) -> Unit) {
    // What was last shown, so the sheet isn't empty while it goes down.
    var last by remember { mutableStateOf(item) }
    if (item != null && last != item) last = item
    val shown = last ?: return
    val hold = remember { SheetHold() }
    val wanted by rememberUpdatedState(item != null)
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = detents != Detents.Half, confirmValueChange = { it != SheetValue.Hidden || !hold.held || !wanted })
    LaunchedEffect(item) { if (item == null) { state.hide(); last = null } }
    ModalBottomSheet(
        onDismissRequest = onClose, sheetState = state, shape = RoundedCornerShape(topStart = 34.dp, topEnd = 34.dp),
        containerColor = Theme.ground, contentColor = Theme.ink, tonalElevation = 0.dp, scrimColor = Color.Black.copy(alpha = 0.5f),
        contentWindowInsets = { WindowInsets(0) },
        dragHandle = {
            Box(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 10.dp), Alignment.Center) { Box(Modifier.size(36.dp, 5.dp).background(Color.White.copy(alpha = 0.3f), pill)) }
        },
    ) {
        PlainBars()
        val foot = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
        CompositionLocalProvider(LocalSheetHold provides hold, LocalOnSheet provides true, LocalBehind provides null, LocalBarRoom provides foot + 16.dp) {
            MenuStage((if (detents == Detents.Fits) Modifier.fillMaxWidth() else Modifier.fillMaxWidth().fillMaxHeight(0.94f)).buttonsShade(state, foot).imePadding(), over = HANDLE) {
                // The ground belongs to what a menu's glass blurs, else the words behind are seen through it.
                Column((if (detents == Detents.Fits) Modifier.fillMaxWidth() else Modifier.fillMaxSize()).background(Theme.ground)) { content(shown) }
                SaysLayer(Modifier.align(Alignment.BottomCenter).padding(bottom = foot + 12.dp))
            }
        }
    }
}

@Composable
fun HarborSheet(open: Boolean, onClose: () -> Unit, detents: Detents = Detents.Half, content: @Composable ColumnScope.() -> Unit) =
    HarborSheet(if (open) Unit else null, onClose, detents) { content() }

/** For a window of its own: Android lays no grey band of its own behind the clock and the buttons; Harbor's shades are there. */
@Composable
fun PlainBars() {
    val window = (LocalView.current.parent as? DialogWindowProvider)?.window
    SideEffect {
        if (window == null || Build.VERSION.SDK_INT < 29) return@SideEffect
        window.isNavigationBarContrastEnforced = false
        window.isStatusBarContrastEnforced = false
    }
}

/** The sheet's own colour behind Android's three buttons, at the screen's edge however far the sheet is pulled up. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Modifier.buttonsShade(state: SheetState, foot: Dp): Modifier {
    if (foot <= 30.dp) return this
    val screen = LocalWindowInfo.current.containerSize.height
    val ground = Theme.ground
    return drawWithContent {
        drawContent()
        val low = screen - HANDLE.toPx() - (runCatching { state.requireOffset() }.getOrNull() ?: return@drawWithContent)
        val high = (foot + 20.dp).toPx()
        drawRect(Brush.verticalGradient(0f to ground.copy(alpha = 0f), 0.4f to ground.copy(alpha = 0.88f), 1f to ground, startY = low - high, endY = low), Offset(0f, low - high), Size(size.width, high))
    }
}

/** What scrolls goes away softly under it, not along a line. */
@Composable
fun Modifier.softEdge(): Modifier {
    val ground = if (LocalOnSheet.current) Theme.ground else Color.Black
    return zIndex(1f).drawBehind {
        val h = 12.dp.toPx()
        drawRect(Brush.verticalGradient(listOf(ground, ground.copy(alpha = 0f)), size.height, size.height + h), Offset(0f, size.height), Size(size.width, h))
    }
}

/** A sheet's name in its middle, the way out at its start, and what else it has at its end. */
@Composable
fun SheetHead(title: String, onClose: (() -> Unit)? = null, modifier: Modifier = Modifier, symbol: String = "xmark", end: @Composable RowScope.() -> Unit = {}) {
    SheetTop(onClose, modifier, symbol, end) { Text(title, Modifier.semantics { heading() }, style = Type.headline, textAlign = TextAlign.Center, maxLines = 2) }
}

/** With something else than its name in the middle: a menu of what it shows. */
@Composable
fun SheetTop(onClose: (() -> Unit)?, modifier: Modifier = Modifier, symbol: String = "xmark", end: @Composable RowScope.() -> Unit = {}, middle: @Composable () -> Unit) {
    Row(modifier.softEdge().fillMaxWidth().padding(horizontal = 16.dp).heightIn(min = 48.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Row(Modifier.weight(1f)) {
            if (onClose != null) Box(
                Modifier.press(to = 0.92f, go = onClose).size(48.dp).semantics { contentDescription = if (symbol == "xmark") tr("Close") else tr("Back") }, Alignment.Center,
            ) { Box(Modifier.size(44.dp).background(Color.White.copy(alpha = 0.13f), pill), Alignment.Center) { Symbol(symbol, size = 21.dp) } }
        }
        Box(Modifier.weight(2f), Alignment.Center) { middle() }
        Row(Modifier.weight(1f), Arrangement.End, Alignment.CenterVertically, content = end)
    }
}
