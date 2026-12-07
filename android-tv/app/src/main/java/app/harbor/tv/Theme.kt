package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import androidx.tv.material3.darkColorScheme

val LocalFx = staticCompositionLocalOf { fxFor(Tier.LITE) }

object H {
    val bg = Color(0xFF0A0B0C)
    val surface = Color(0xFF16181B)
    val surfaceHi = Color(0xFF22252A)
    val text = Color(0xFFF2F3F5)
    val dim = Color(0xFF8E939C)
    val light = Color(0xFFF4F5F7)
    val onLight = Color(0xFF0A0B0C)
    val title = TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.Bold, fontSize = 40.sp, color = text)
    val body = TextStyle(fontSize = 15.sp, color = dim, lineHeight = 22.sp)
    val label = TextStyle(fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = text)
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun HarborTheme(content: @Composable () -> Unit) {
    val fx = Device.profile?.fx ?: fxFor(Tier.LITE)
    CompositionLocalProvider(LocalFx provides fx) {
        MaterialTheme(colorScheme = darkColorScheme(background = H.bg, surface = H.surface, onSurface = H.text)) {
            Box(Modifier.fillMaxSize().background(H.bg)) { content() }
        }
    }
}

/** A button that fills light when focused, like the selected row in Harbor on the Mac. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun FocusButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.6f else 1f, tween(fx.liftMs), label = "btn")
    Box(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(12.dp))
            .background(if (focused) H.light else H.surfaceHi)
            .onFocusChanged { focused = it.isFocused }
            .clickable(onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else H.text))
    }
}

/**
 * A filter on a page's filter row. The chosen one stays lit in outline; focus fills it, as it
 * does a button. Focus only shows it: a press chooses.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun FilterChip(label: String, chosen: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.6f else 1f, tween(fx.liftMs), label = "chip")
    val shape = RoundedCornerShape(50)
    Box(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(shape)
            .background(if (focused) H.light else if (chosen) H.surfaceHi else H.surface)
            .then(if (chosen && !focused) Modifier.border(1.5.dp, H.text.copy(alpha = 0.85f), shape) else Modifier)
            .onFocusChanged { focused = it.isFocused }
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 9.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else if (chosen) H.text else H.dim, fontSize = 16.sp_()), maxLines = 1)
    }
}

/**
 * Swaps `target`'s content with a fade-through: the old content fades out, then the new fades in.
 * They never overlap, and the fade modulates each draw instead of using an offscreen layer:
 * an overlapping crossfade cost the Mali-470 183 ms frames. Keys wait until the new content is in,
 * so a second press can't act on the screen that is leaving.
 */
@Composable
fun <T> FadeThrough(target: T, modifier: Modifier = Modifier, content: @Composable (T) -> Unit) {
    val fx = LocalFx.current
    var shown by remember { mutableStateOf(target) }
    val alpha = remember { androidx.compose.animation.core.Animatable(1f) }
    androidx.compose.runtime.LaunchedEffect(target) {
        if (target == shown) { alpha.animateTo(1f, tween(fx.fadeInMs)); return@LaunchedEffect }
        alpha.animateTo(0f, tween(fx.fadeOutMs, easing = androidx.compose.animation.core.FastOutLinearInEasing))
        shown = target
        alpha.animateTo(1f, tween(fx.fadeInMs, easing = androidx.compose.animation.core.LinearOutSlowInEasing))
    }
    Box(
        modifier
            .graphicsLayer { this.alpha = alpha.value; compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha }
            .onPreviewKeyEvent { shown != target },
    ) { content(shown) }
}
