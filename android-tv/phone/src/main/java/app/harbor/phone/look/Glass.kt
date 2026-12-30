package app.harbor.phone.look

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeInput
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.glass.GlassStyle
import dev.chrisbanes.haze.glass.OpticalSizeValue
import dev.chrisbanes.haze.glass.hazeGlass
import dev.chrisbanes.haze.hazeSource
import dev.chrisbanes.haze.rememberHazeState

/** What glass on this part of the screen lies over; null where nothing is behind it but black. */
val LocalBehind = compositionLocalOf<HazeState?> { null }

/** What glass is where there is none (before Android 12), or nothing behind it to be seen. */
private val fill = Color(0.13f, 0.13f, 0.14f, 0.86f)
/** Light words are read on it over any picture. */
private val shade = Color.Black.copy(alpha = 0.22f)
/** Haze leaves small glass nearly clear: a heading under the bar would be read through its names. */
private val frost = OpticalSizeValue.Fixed(16.dp)
private val through = OpticalSizeValue.Fixed(1f)

/**
 * A control's glass, over what [Behind] put behind it. Real glass from Android 13, a blur on 12 (Haze
 * takes the one the phone can do), a dark see-through fill below.
 */
@Composable
fun Modifier.glass(shape: RoundedCornerShape, tint: Color = shade): Modifier {
    val behind = LocalBehind.current
    if (behind == null || Build.VERSION.SDK_INT < 31) return clip(shape).background(fill)
    val style = remember(shape, tint) { GlassStyle.regular.then { shape(shape); tint(tint); optics { copy(blurRadius = frost, depth = through) } } }
    return hazeGlass(input = HazeInput.Sources(behind), style = style).clip(shape)
}

/** Pictures or a page, and over them controls whose glass shows them. */
@Composable
fun Behind(modifier: Modifier = Modifier, back: @Composable BoxScope.() -> Unit, over: @Composable BoxScope.() -> Unit) {
    val state = rememberHazeState()
    Box(modifier) {
        Box(Modifier.hazeSource(state), content = back)
        CompositionLocalProvider(LocalBehind provides state) { over() }
    }
}
