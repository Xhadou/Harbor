package app.harbor.phone.look

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSliderState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

internal val pill = RoundedCornerShape(50)

/** Shrinks a little while it is pressed. */
@Composable
fun Modifier.sinks(source: MutableInteractionSource, to: Float = 0.96f): Modifier {
    val pressed by source.collectIsPressedAsState()
    val by by animateFloatAsState(if (pressed) to else 1f, Motion.press.spec(), label = "sinks")
    return graphicsLayer { scaleX = by; scaleY = by }
}

/** Pressed, it sinks a little under the finger. */
@Composable
fun Modifier.press(enabled: Boolean = true, label: String? = null, to: Float = 0.96f, role: Role = Role.Button, go: () -> Unit): Modifier {
    val source = remember { MutableInteractionSource() }
    return sinks(source, to).clickable(source, null, enabled, label, role, go)
}

/** The system's turning wheel, in white or black. */
@Composable
fun Working(modifier: Modifier = Modifier, size: Dp = 20.dp, color: Color = Theme.ink) =
    CircularProgressIndicator(modifier.size(size), color, strokeWidth = 2.dp, trackColor = color.copy(alpha = 0.2f))

/** The page's one main button: white, black words. */
@Composable
fun MainButton(words: String, modifier: Modifier = Modifier, symbol: String? = null, wide: Boolean = true, busy: Boolean = false, enabled: Boolean = true, go: () -> Unit) {
    Box(
        modifier.then(if (wide) Modifier.fillMaxWidth() else Modifier).press(enabled && !busy, go = go).heightIn(min = 50.dp)
            .alpha(if (enabled) 1f else 0.45f).background(Color.White, pill).padding(horizontal = 30.dp, vertical = 4.dp),
        Alignment.Center,
    ) {
        Row(Modifier.alpha(if (busy) 0f else 1f), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            if (symbol != null) Symbol(symbol, size = 22.dp, tint = Color.Black)
            Fit(words, Type.headline, color = Color.Black, lines = if (bigText) 2 else 1, align = TextAlign.Center)
        }
        if (busy) Working(color = Color.Black)
    }
}

/** A round one of glass, on artwork. */
@Composable
fun RoundButton(symbol: String, label: String, modifier: Modifier = Modifier, size: Dp = 50.dp, enabled: Boolean = true, go: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    Box(
        modifier.sinks(source, 0.92f).size(size).glass(pill).clickable(source, null, enabled, role = Role.Button, onClick = go).semantics { contentDescription = label },
        Alignment.Center,
    ) { SymbolSwap(symbol, size * 0.48f) }
}

/** A symbol that turns into another where it stands. */
@Composable
fun SymbolSwap(symbol: String, size: Dp = 24.dp, tint: Color = Color.Unspecified) {
    val spec = Motion.quick.here<Float>()
    AnimatedContent(symbol, transitionSpec = { fadeIn(spec) + scaleIn(spec, 0.6f) togetherWith fadeOut(spec) + scaleOut(spec, 0.6f) }, label = "symbol") { Symbol(it, size = size, tint = tint) }
}

/** A quiet button with words, as the system's glass one: an empty page's way on, "Try again". */
@Composable
fun GlassButton(words: String, modifier: Modifier = Modifier, symbol: String? = null, danger: Boolean = false, enabled: Boolean = true, busy: Boolean = false, go: () -> Unit) {
    val ink = if (danger) Theme.danger else Theme.ink
    Box(modifier.press(enabled && !busy, go = go).heightIn(min = 48.dp).alpha(if (enabled) 1f else 0.45f).background(Color.White.copy(alpha = 0.13f), pill).padding(horizontal = 20.dp, vertical = 6.dp), Alignment.Center) {
        Row(Modifier.alpha(if (busy) 0f else 1f), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            if (symbol != null) Symbol(symbol, size = 20.dp, tint = ink)
            Text(words, color = ink, style = Type.body.medium, textAlign = TextAlign.Center)
        }
        if (busy) Working()
    }
}

/** Words that are pressed, with nothing around them. */
@Composable
fun WordButton(words: String, modifier: Modifier = Modifier, strong: Boolean = false, danger: Boolean = false, enabled: Boolean = true, go: () -> Unit) {
    Box(modifier.press(enabled, go = go).defaultMinSize(48.dp, 48.dp).alpha(if (enabled) 1f else 0.45f).padding(horizontal = 4.dp), Alignment.Center) {
        Text(words, color = if (danger) Theme.danger else Theme.ink, style = if (strong) Type.headline else Type.body, textAlign = TextAlign.Center)
    }
}

/** A slider without an accent, with a round thumb on a thin line. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InkSlider(value: Float, change: (Float) -> Unit, modifier: Modifier = Modifier, range: ClosedFloatingPointRange<Float>) {
    val state = rememberSliderState(value, trackRange = range)
    SideEffect { state.value = value }
    Slider(
        state, change, modifier,
        thumb = { Box(Modifier.size(26.dp).background(Color.White, CircleShape)) },
        track = { s ->
            val gone = ((s.value - range.start) / (range.endInclusive - range.start)).coerceIn(0f, 1f)
            Box(Modifier.fillMaxWidth().height(5.dp).clip(pill).background(Color.White.copy(alpha = 0.16f))) {
                Box(Modifier.fillMaxWidth(gone).height(5.dp).background(Color.White))
            }
        },
    )
}

/** Under a title's Play: a picture over its word. Give it `Modifier.weight(1f)`. */
@Composable
fun ActLabel(symbol: String, words: String, modifier: Modifier = Modifier, busy: Boolean = false, enabled: Boolean = true, go: () -> Unit) {
    ActFace(symbol, words, modifier.press(enabled, go = go).alpha(if (enabled) 1f else 0.45f), busy)
}

/** An action as it looks, where the press is another's. */
@Composable
fun ActFace(symbol: String, words: String, modifier: Modifier = Modifier, busy: Boolean = false) = Column(modifier.heightIn(min = 56.dp), Arrangement.spacedBy(7.dp), Alignment.CenterHorizontally) {
    Box(Modifier.size(26.dp), Alignment.Center) { if (busy) Working() else SymbolSwap(symbol, 25.dp) }
    // Four stand side by side: past this each word would be another size.
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density, density.fontScale.coerceAtMost(1.3f))) {
        Fit(words, Type.caption, color = Theme.inkMuted, least = 0.75f, align = TextAlign.Center)
    }
}

/** A switch without an accent. */
@Composable
fun InkSwitch(on: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true, change: ((Boolean) -> Unit)?) = Switch(
    on, change, modifier, enabled = enabled,
    // A thumb that is drawn keeps one size, as the iPhone's does.
    thumbContent = { Box(Modifier.size(24.dp).clip(CircleShape)) },
    colors = SwitchDefaults.colors(
        checkedThumbColor = Color.White, checkedTrackColor = Theme.on, checkedBorderColor = Color.Transparent,
        uncheckedThumbColor = Color.White, uncheckedTrackColor = Color.White.copy(alpha = 0.16f), uncheckedBorderColor = Color.Transparent,
        disabledCheckedThumbColor = Color.White.copy(alpha = 0.6f), disabledCheckedTrackColor = Theme.on.copy(alpha = 0.5f),
        disabledUncheckedThumbColor = Color.White.copy(alpha = 0.4f), disabledUncheckedTrackColor = Color.White.copy(alpha = 0.08f),
        disabledUncheckedBorderColor = Color.Transparent,
    ),
)
