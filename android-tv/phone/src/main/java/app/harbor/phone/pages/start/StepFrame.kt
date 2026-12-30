package app.harbor.phone.pages.start

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imeAnimationTarget
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.phone.base.Speech
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.medium
import app.harbor.phone.look.press

/** What the sign-in page has up. */
internal sealed interface StepPage {
    data class Ask(val place: app.harbor.tv.GateDesk.Place) : StepPage
    /** The account's recovery key, shown this once. */
    data class Code(val code: String) : StepPage
    /** This phone still lacks what opens the account's sign-ins. */
    data class Key(val at: KeyDesk.At) : StepPage

    /** The keyboard is wanted. */
    val typed: Boolean get() = when (this) {
        is Ask -> place.ask != app.harbor.tv.GateDesk.Ask.Agree
        is Code -> false
        is Key -> at == KeyDesk.At.Typing
    }
}

/** How far along this is; `at` null: not on the way any more. */
internal class StepCount(val count: Int, val at: Int?)

/** What a step has to know of the page around it. */
@Stable
internal class StepRoom(val width: Dp, /** Hardly any height: everything a little closer. */ val low: Boolean)

internal val LocalStepRoom = compositionLocalOf { StepRoom(342.dp, false) }

private val margin = 24.dp
/** What a keyboard takes of a phone, with the row of words over it. */
private val keyboard = 310.dp
/** From the mark to the words under a field. */
private val stands = 320.dp

/**
 * The page the steps change on. The mark, the arrow back, the dots and the language stay, and everything stands as if the
 * keyboard were up: nothing moves as it comes or goes. `up`: it is the page that is there, not one that is on its way out.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StepFrame(page: StepPage, depth: Int, up: Boolean = true, back: (() -> Unit)? = null, count: StepCount? = null, speaks: Boolean = false, step: @Composable (StepPage) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout))) {
        val whole = maxHeight
        val low = whole < keyboard + stands + 32.dp
        val room = StepRoom(minOf(maxWidth - margin * 2, 420.dp), low)
        val scroll = rememberScrollState()
        val focus = LocalFocusManager.current
        val still = up && page.typed
        LaunchedEffect(still, page) { if (!still) { focus.clearFocus(); scroll.animateScrollTo(0) } }
        // What doesn't fit over the keyboard is scrolled to.
        Column(Modifier.fillMaxSize().imePadding().verticalScroll(scroll).heightIn(min = whole), Arrangement.SpaceBetween, Alignment.CenterHorizontally) {
            var filled by remember { mutableIntStateOf(0) }
            Column(Modifier.onSizeChanged { filled = it.height }.widthIn(max = room.width + margin * 2).fillMaxWidth().padding(horizontal = margin), horizontalAlignment = Alignment.CenterHorizontally) {
                val top = ((whole - keyboard - stands) / 3).coerceIn(if (low) 8.dp else 20.dp, 96.dp)
                Box(Modifier.fillMaxWidth().padding(top = top, bottom = if (low) 8.dp else 20.dp), Alignment.Center) {
                    HarborMark(if (low) 48.dp else 60.dp)
                    BackArrow(back, Modifier.align(Alignment.CenterStart))
                }
                CompositionLocalProvider(LocalStepRoom provides room) { StepStage(page, depth, Modifier.fillMaxWidth(), step) }
            }
            if (count != null || speaks) Column(Modifier.padding(bottom = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                if (count != null) {
                    val density = LocalDensity.current
                    val covers = WindowInsets.ime; val wants = WindowInsets.imeAnimationTarget; val bars = WindowInsets.navigationBars
                    val fits by remember(density, whole) {
                        var last = true
                        derivedStateOf {
                            val high = wants.getBottom(density) - bars.getBottom(density)
                            if (high > 0) last = with(density) { filled + (AIR * 2 + 6.dp).toPx() <= whole.toPx() - high }
                            last
                        }
                    }
                    val rides by animateFloatAsState(if (fits) 1f else 0f, label = "dots")
                    // Over the keyboard, by its own movement, where there is room.
                    StepDots(count, Modifier.graphicsLayer {
                        val under = (if (speaks) 48.dp + 8.dp else 0.dp) + 4.dp
                        val lift = covers.getBottom(density) - bars.getBottom(density) + (AIR - under).toPx()
                        if (scroll.value == 0) translationY = -lift.coerceAtLeast(0f) * rides
                    }.padding(bottom = 8.dp))
                }
                if (speaks) LanguagePick()
            }
        }
    }
}

/** Between the keyboard and the dots that stand on it. */
private val AIR = 18.dp

@Composable
private fun BackArrow(back: (() -> Unit)?, modifier: Modifier) {
    val seen by animateFloatAsState(if (back != null) 1f else 0f, tween(300), label = "back")
    Box(
        // The arrow itself stands at the edge of what is under it.
        modifier.offset(x = (-12).dp).graphicsLayer { alpha = seen }.press(back != null, to = 0.9f) { back?.invoke() }.size(48.dp)
            .then(if (back != null) Modifier.semantics { contentDescription = tr("Back") } else Modifier.clearAndSetSemantics { }),
        Alignment.Center,
    ) { Symbol("arrow.backward", size = 24.dp, tint = Theme.inkMuted) }
}

@Composable
private fun StepDots(steps: StepCount, modifier: Modifier) {
    val at = steps.at ?: (steps.count - 1)
    val many by animateFloatAsState(steps.count.toFloat(), tween(400), label = "count")
    val seen by animateFloatAsState(if (steps.at == null) 0f else 1f, tween(400), label = "dots")
    val lit = List(DOTS) { i -> animateFloatAsState(if (i == at) 0.9f else 0.22f, tween(400), label = "dot") }
    val said = tr("Step {n} of {total}", "n" to at + 1, "total" to steps.count)
    Canvas(modifier.size(((DOTS - 1) * 15 + 6).dp, 6.dp).then(if (steps.at == null) Modifier.clearAndSetSemantics { } else Modifier.semantics { contentDescription = said })) {
        val side = if (layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl) -1 else 1
        for (i in 0 until DOTS) {
            val here = (many - i).coerceIn(0f, 1f) * seen
            if (here > 0) drawCircle(Theme.ink, 3.dp.toPx(), Offset(center.x + side * (i - (many - 1) / 2) * 15.dp.toPx(), center.y), lit[i].value * here)
        }
    }
}
private const val DOTS = 5

@Composable
private fun LanguagePick() {
    val here = Words.current.language
    MenuButton({ Words.languages.map { l -> MenuItem.Deed(l.nativeLabel, on = l.code == here) { Speech.speak(l.code) } } }, tr("Display language")) {
        Row(Modifier.heightIn(min = 48.dp).padding(horizontal = 14.dp), Arrangement.spacedBy(5.dp), Alignment.CenterVertically) {
            Text(Words.languages.firstOrNull { it.code == here }?.nativeLabel.orEmpty(), color = Theme.inkSubtle, style = Type.subheadline.medium)
            Symbol("chevron.down", size = 18.dp, tint = Theme.inkSubtle)
        }
    }
}
