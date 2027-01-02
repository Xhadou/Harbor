package app.harbor.phone.pages.player

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ActivityInfo
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventTimeoutCancellationException
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import app.harbor.core.base.tr
import app.harbor.core.subtitles.SubtitleDesk
import app.harbor.phone.look.Text
import app.harbor.phone.player.FilmHost
import app.harbor.phone.player.FilmKeeper
import app.harbor.phone.player.FilmModel
import app.harbor.phone.player.PlaybackRequest
import app.harbor.phone.player.TapSkips
import app.harbor.phone.player.Window
import app.harbor.phone.player.speedText
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * What other parts put into the player. [subtitles] takes the place of the panel for them, [sources] that
 * of the plain list under "Switch stream".
 */
class PlayerSlots(
    val subtitles: (@Composable (FilmModel) -> Unit)? = null,
    val sources: (@Composable (FilmModel) -> Unit)? = null,
)

internal tailrec fun Context.activity(): ComponentActivity? = when (this) { is ComponentActivity -> this; is ContextWrapper -> baseContext.activity(); else -> null }

/**
 * From the screen's edges to the controls: past the camera, and as far in on both sides. [upright]: the screen didn't
 * lie down for the film, as a tablet's or a split one doesn't; the rows are nearer its sides then.
 */
internal data class Edges(val side: Dp, val top: Dp = 20.dp, val bottom: Dp = 14.dp, val upright: Boolean = false) {
    companion object {
        /** [side], [top], [low]: what the camera and Android's own line take there. */
        fun of(upright: Boolean, side: Dp, top: Dp, low: Dp): Edges =
            if (upright) Edges(maxOf(side, 12.dp), maxOf(top, 20.dp), maxOf(low, 14.dp), true) else Edges(maxOf(side + 14.dp, 48.dp))
    }
}

/** The film over the whole screen. [onClosed] comes once it is over and its picture is gone. */
@Composable
fun PlayerPage(request: PlaybackRequest, host: FilmHost, slots: PlayerSlots = PlayerSlots(), onClosed: () -> Unit) =
    // Another film in its place has its own picture, bars and state.
    key(request.id) { OneFilm(request, host, slots, onClosed) }

@Composable
private fun OneFilm(request: PlaybackRequest, host: FilmHost, slots: PlayerSlots, onClosed: () -> Unit) {
    val context = LocalContext.current
    val film = remember(request.id) { FilmKeeper.film(context, request, host) }
    val done by rememberUpdatedState(onClosed)
    val black = remember { Animatable(1f) }
    val coming = move<Float>(0.4f); val going = move<Float>(0.28f)
    Stage(film)

    var window by remember { mutableStateOf<Window?>(null) }
    DisposableEffect(film) {
        val w = context.activity()?.let { Window(it, film) }
        w?.attach(); window = w
        onDispose { w?.detach() }
    }
    LaunchedEffect(film.resting, film.cameUp, film.size, film.closed) { window?.tell() }
    LaunchedEffect(film.cameUp) { if (film.cameUp && !film.closed) black.animateTo(0f, coming) }
    LaunchedEffect(film.closed) { if (film.closed) { black.animateTo(1f, going); done() } }
    BackHandler(!film.closed) { if (film.panel != null) film.closePanels() else film.close() }

    val density = LocalDensity.current
    val cut = WindowInsets.displayCutout
    val side = with(density) { maxOf(cut.getLeft(this, LayoutDirection.Ltr), cut.getRight(this, LayoutDirection.Ltr)).toDp() }
    val page = LocalWindowInfo.current.containerSize
    val edges = with(density) { Edges.of(page.height > page.width, side, cut.getTop(this).toDp(), cut.getBottom(this).toDp()) }
    CompositionLocalProvider(
        // The film's time runs from left to right everywhere.
        LocalLayoutDirection provides LayoutDirection.Ltr,
        // Past this the bars would lie over each other on a screen this low.
        LocalDensity provides Density(density.density, density.fontScale.coerceAtMost(1.4f)),
    ) { Room(film, slots, edges, { window?.open() }, { window?.from = it }) { black.value } }
}

/** The screen as a film wants it, and as it was again afterwards. */
@Composable
private fun Stage(film: FilmModel) {
    val view = LocalView.current
    val activity = LocalContext.current.activity() ?: return
    DisposableEffect(activity) {
        val bars = WindowCompat.getInsetsController(activity.window, view)
        val turned = activity.requestedOrientation
        val cut = activity.window.attributes.layoutInDisplayCutoutMode
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        activity.window.attributes = activity.window.attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        bars.hide(WindowInsetsCompat.Type.systemBars())
        onDispose {
            activity.requestedOrientation = turned
            activity.window.attributes = activity.window.attributes.apply { layoutInDisplayCutoutMode = cut }
            bars.show(WindowInsetsCompat.Type.systemBars())
        }
    }
    val on = !film.resting && film.failure == null && !film.closed
    DisposableEffect(on) { view.keepScreenOn = on; onDispose { view.keepScreenOn = false } }
}

/** Apart from the rest, as it follows the film's time. */
@Composable
private fun SecondLanguage(film: FilmModel, desk: SubtitleDesk, bars: Boolean, covered: Dp) {
    val foot by animateDpAsState(if (film.settings.secondOnTop) 0.dp else covered, move(QUICK), label = "foot")
    val top by animateDpAsState(if (bars) 56.dp else 0.dp, move(QUICK), label = "second")
    Box(Modifier.fillMaxSize().padding(top = top, bottom = foot)) { SecondLine(desk, film.position / 1_000.0, film.settings) }
}

private class SkipSign(val side: TapSkips.Side, val seconds: Long)

@Composable
private fun Room(film: FilmModel, slots: PlayerSlots, edges: Edges, small: () -> Unit, moved: (android.graphics.Rect) -> Unit, black: () -> Float) {
    val scope = rememberCoroutineScope()
    val down = remember { Animatable(0f) }
    val taps = remember { TapSkips() }
    var sign by remember { mutableStateOf<SkipSign?>(null) }
    var signWork by remember { mutableStateOf<Job?>(null) }
    var tapWork by remember { mutableStateOf<Job?>(null) }
    val back = move<Float>(FILM)
    val one = LocalDensity.current.density
    // The page the film is waited for on, until it has opened.
    var opening by remember { mutableStateOf(film.awaiting) }
    val bars = !opening && film.controlsShown && !film.atEnd && !film.inWindow && film.prompt == null && film.failure == null && !film.awaiting && !film.closed

    fun tap(x: Float, width: Float) {
        if (film.panel != null) return film.closePanels()
        val side = TapSkips.side(x, width)
        when (val act = taps.tap(side, android.os.SystemClock.elapsedRealtime())) {
            TapSkips.Act.Waits -> {
                tapWork?.cancel()
                tapWork = scope.launch { if (side != TapSkips.Side.Middle) delay(TapSkips.PAIR); if (film.controlsShown) film.controlsShown = false else film.touch() }
            }
            is TapSkips.Act.Skips -> {
                tapWork?.cancel()
                if (film.awaiting) return
                val shown = film.controlsShown
                val step = if (act.side == TapSkips.Side.Back) film.settings.seekBackMs else film.settings.seekForwardMs
                film.go(if (act.side == TapSkips.Side.Back) -step else step)
                film.controlsShown = shown
                sign = SkipSign(act.side, act.total * step / 1_000)
                signWork?.cancel(); signWork = scope.launch { delay(TapSkips.ROW); sign = null }
            }
        }
    }

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        val foot = remember { BarsFoot() }
        val room = LocalDensity.current
        // The card of the next episode is as wide as half the screen, and stands where the words do.
        val offers = edges.upright && film.panel == null && (film.undo != null || film.activeSkip != null)
        val card = if (film.upNextLeft != null) with(room) { (if (bars) 228.dp else 128.dp).toPx() }
            // So does a skip on an upright screen.
            else if (offers) with(room) { ((if (bars) 186.dp else 88.dp) + edges.bottom - 14.dp).toPx() } else 0f
        val covered = maxOf(if (bars) foot.height else 0f, card)
        val gap = with(room) { 14.dp.toPx() }
        FilmView(film, covered, { if (bars && card == 0f) foot.between(gap, it) else null }, Modifier.fillMaxSize().graphicsLayer { val d = down.value / one; val s = 1 - d / 1_400f; scaleX = s; scaleY = s; translationY = down.value * 0.55f }, moved)
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = black() }.background(Color.Black))
        if (film.inWindow) return@Box
        film.desk?.let { SecondLanguage(film, it, bars, with(room) { covered.toDp() }) }

        Box(
            Modifier.fillMaxSize()
                .semantics { onClick(if (film.controlsShown) tr("Hide controls") else tr("Show controls")) { if (film.controlsShown) film.controlsShown = false else film.touch(); true } }
                .pointerInput(film) {
                    awaitEachGesture {
                        val first = awaitFirstDown()
                        val start = first.position
                        val speed = VelocityTracker()
                        var zoom = 1f; var pinched = false; var dragged = false; var dead = false
                        var held = false
                        try {
                            withTimeout(400) {
                                while (true) {
                                    val e = awaitPointerEvent()
                                    if (e.changes.size > 1) { pinched = true; break }
                                    val c = e.changes[0]
                                    speed.addPosition(c.uptimeMillis, c.position)
                                    val d = c.position - start
                                    if (!c.pressed) { c.consume(); if (d.getDistance() < viewConfiguration.touchSlop) tap(start.x, size.width.toFloat()); dead = true; break }
                                    if (d.getDistance() > viewConfiguration.touchSlop) {
                                        // A drag from the upper edge is Android's.
                                        if (d.y > kotlin.math.abs(d.x) && start.y > 40 * density) dragged = true else dead = true
                                        break
                                    }
                                }
                            }
                        } catch (_: PointerEventTimeoutCancellationException) {
                            held = film.faster(true)
                        }
                        try {
                            while (currentEvent.changes.any { it.pressed }) {
                                val e = awaitPointerEvent()
                                if (e.changes.size > 1 && !dragged && !held) pinched = true
                                if (pinched) {
                                    zoom *= e.calculateZoom()
                                    if (zoom > 1.12f) film.fill(true) else if (zoom < 0.88f) film.fill(false)
                                } else if (dragged && !dead) {
                                    val c = e.changes[0]
                                    speed.addPosition(c.uptimeMillis, c.position)
                                    val to = (c.position.y - start.y).coerceAtLeast(0f)
                                    scope.launch { down.snapTo(to) }
                                }
                                e.changes.forEach { it.consume() }
                            }
                            if (dragged && !pinched) {
                                val far = down.value / density
                                if (far > 110 || (far > 30 && speed.calculateVelocity().y / density > 900)) film.close()
                                else scope.launch { down.animateTo(0f, back) }
                            }
                        } finally {
                            if (held) film.faster(false)
                        }
                    }
                },
        )

        // Over what takes the touches, or its buttons couldn't be pressed.
        Cover(film, edges) { opening = it }

        val quick = move<Float>(QUICK)
        AnimatedVisibility(bars, Modifier.fillMaxSize(), fadeIn(quick), fadeOut(quick)) { Bars(film, edges, foot, small) }
        Pills(film, edges, bars, foot)

        val shown = remember { mutableStateOf<SkipSign?>(null) }.apply { sign?.let { value = it } }.value
        AnimatedVisibility(
            sign != null, Modifier.align(if (shown?.side == TapSkips.Side.Back) Alignment.CenterStart else Alignment.CenterEnd).padding(horizontal = 110.dp),
            fadeIn(quick) + scaleIn(quick, 0.85f), fadeOut(quick),
        ) {
            Box(Modifier.size(104.dp).clip(CircleShape).background(GlassFill), Alignment.Center) {
                Text((if (shown?.side == TapSkips.Side.Back) "−" else "+") + (shown?.seconds ?: 0), style = words(28, FontWeight.SemiBold))
            }
        }
        val fast = remember { mutableStateOf(2f) }.apply { film.held?.let { value = it } }.value
        AnimatedVisibility(film.held != null, Modifier.align(Alignment.TopCenter).padding(top = edges.top + 2.dp), fadeIn(quick) + scaleIn(quick, 0.85f), fadeOut(quick) + scaleOut(quick, 0.85f)) {
            Glass { Text(speedText(fast), Modifier.padding(horizontal = 18.dp, vertical = 9.dp), style = words(16, FontWeight.SemiBold)) }
        }
        Panels(film, slots, edges)
        EndPage(film, edges)
        Question(film)
        Says(film)
    }
}
