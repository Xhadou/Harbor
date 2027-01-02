package app.harbor.tv

import androidx.compose.ui.draw.drawBehind
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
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
import kotlinx.coroutines.launch
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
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

/** Inter, the Mac app's face, in the weights the TV uses (static cuts: variable fonts need API 26). */
val Inter = FontFamily(
    androidx.compose.ui.text.font.Font(R.font.inter_regular, FontWeight.Normal),
    androidx.compose.ui.text.font.Font(R.font.inter_medium, FontWeight.Medium),
    androidx.compose.ui.text.font.Font(R.font.inter_semibold, FontWeight.SemiBold),
    androidx.compose.ui.text.font.Font(R.font.inter_bold, FontWeight.Bold),
    androidx.compose.ui.text.font.Font(R.font.inter_extrabold, FontWeight.ExtraBold),
)

/**
 * The TV's look, after the Apple TV app: near-black, white type in two strengths, and focus shown
 * by lifting the thing itself rather than by outlines. Sizes are for a 960 dp wide screen.
 */
object H {
    val bg = Color(0xFF0B0C0E)
    val surface = Color(0xFF17191D)
    val surfaceHi = Color(0xFF25282D)
    val text = Color(0xFFF5F5F7)
    /** Secondary words: white at about 60%, as tvOS sets its secondary label. */
    val dim = Color(0xFF9C9FA6)
    val faint = Color(0xFF63666D)
    val light = Color(0xFFF5F5F7)
    val onLight = Color(0xFF0B0C0E)
    /** Glass: a control resting on artwork. */
    val glass = Color(0x33FFFFFF)
    val display = TextStyle(fontFamily = Inter, fontWeight = FontWeight.Bold, fontSize = 46.sp, lineHeight = 50.sp, letterSpacing = (-0.8).sp, color = text)
    val title = TextStyle(fontFamily = Inter, fontWeight = FontWeight.Bold, fontSize = 34.sp, lineHeight = 40.sp, letterSpacing = (-0.5).sp, color = text)
    val headline = TextStyle(fontFamily = Inter, fontWeight = FontWeight.SemiBold, fontSize = 19.sp, lineHeight = 24.sp, letterSpacing = (-0.2).sp, color = text)
    val body = TextStyle(fontFamily = Inter, fontWeight = FontWeight.Normal, fontSize = 15.sp, color = dim, lineHeight = 22.sp)
    val label = TextStyle(fontFamily = Inter, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, color = text)
    val caption = TextStyle(fontFamily = Inter, fontWeight = FontWeight.Medium, fontSize = 13.sp, lineHeight = 17.sp, color = dim)
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun HarborTheme(content: @Composable () -> Unit) {
    val fx = Device.profile?.fx ?: fxFor(Tier.LITE)
    CompositionLocalProvider(LocalFx provides fx) {
        MaterialTheme(colorScheme = darkColorScheme(background = H.bg, surface = H.surface, onSurface = H.text), typography = interTypography()) {
            Box(Modifier.fillMaxSize().background(H.bg)) { content() }
        }
    }
}

/** A button that fills light when focused, like the selected row in Loaf on the Mac. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun FocusButton(label: String, modifier: Modifier = Modifier, primary: Boolean = false, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    // The primary one a little brighter at rest, as a pill button's is; focus fills either.
    val fill = androidx.compose.animation.animateColorAsState(
        if (focused) H.light else if (primary) Color.White.copy(alpha = 0.3f) else H.glass, tween(fx.liftMs), label = "btnFill",
    )
    Box(
        modifier
            .controlLift(focused)
            .roundFill(fill, 12.dp)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 26.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else H.text))
    }
}

/**
 * A filter on a page's filter row, after tvOS's segmented bars: the ones not chosen are plain
 * words, the chosen one rests on glass, and focus fills whichever it is on, as it does a button.
 * Focus only shows it: a press chooses.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun FilterChip(label: String, chosen: Boolean, modifier: Modifier = Modifier, pad: androidx.compose.ui.unit.Dp = 18.dp, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val fill = androidx.compose.animation.animateColorAsState(
        if (focused) H.light else if (chosen) Color.White.copy(alpha = 0.2f) else Color.Transparent, tween(fx.liftMs), label = "chipFill",
    )
    Box(
        modifier
            .controlLift(focused)
            .roundFill(fill)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = pad, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else if (chosen) H.text else H.text.copy(alpha = 0.62f), fontSize = 16.sp_()), maxLines = 1, softWrap = false)
    }
}

/**
 * Swaps `target`'s content with a fade-through: the old content fades out, then the new fades in.
 * They never overlap, and the fade modulates each draw instead of using an offscreen layer:
 * an overlapping crossfade cost the Mali-470 183 ms frames. Keys wait until the new content is in,
 * so a second press can't act on the screen that is leaving.
 */
@Composable
fun <T> FadeThrough(target: T, modifier: Modifier = Modifier, depth: Int = 0, content: @Composable (T) -> Unit) {
    val fx = LocalFx.current
    var shown by remember { mutableStateOf(target) }
    val alpha = remember { androidx.compose.animation.core.Animatable(1f) }
    // Going in, the new screen settles from a little small; coming back, from a little large, as
    // tvOS moves between levels. Scale and fade are a layer's own: nothing lays out again.
    val zoom = remember { androidx.compose.animation.core.Animatable(1f) }
    var lastDepth by remember { mutableStateOf(depth) }
    androidx.compose.runtime.LaunchedEffect(target) {
        if (target == shown) {
            if (alpha.value != 1f) alpha.animateTo(1f, tween(fx.fadeInMs))
            if (zoom.value != 1f) zoom.animateTo(1f, tween(fx.fadeInMs))
            return@LaunchedEffect
        }
        val forward = depth >= lastDepth
        lastDepth = depth
        val dir = if (forward) 1f else -1f
        kotlinx.coroutines.coroutineScope {
            launch { alpha.animateTo(0f, tween(fx.fadeOutMs, easing = androidx.compose.animation.core.FastOutLinearInEasing)) }
            launch { zoom.animateTo(1f + 0.03f * dir, tween(fx.fadeOutMs, easing = androidx.compose.animation.core.FastOutLinearInEasing)) }
        }
        shown = target
        zoom.snapTo(1f - 0.04f * dir)
        awaitPage()
        kotlinx.coroutines.coroutineScope {
            launch { alpha.animateTo(1f, tween(fx.fadeInMs, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) }
            launch { zoom.animateTo(1f, tween(fx.fadeInMs + 160, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) }
        }
    }
    Box(
        modifier
            .graphicsLayer {
                this.alpha = alpha.value
                scaleX = zoom.value; scaleY = zoom.value
                compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha
            }
            .onPreviewKeyEvent { shown != target },
    ) { content(shown) }
}

/** Every Material text style in Inter, so text drawn without one of ours still matches. */
@OptIn(ExperimentalTvMaterial3Api::class)
private fun interTypography(): androidx.tv.material3.Typography {
    val t = androidx.tv.material3.Typography()
    fun TextStyle.inter() = copy(fontFamily = Inter)
    return t.copy(
        displayLarge = t.displayLarge.inter(), displayMedium = t.displayMedium.inter(), displaySmall = t.displaySmall.inter(),
        headlineLarge = t.headlineLarge.inter(), headlineMedium = t.headlineMedium.inter(), headlineSmall = t.headlineSmall.inter(),
        titleLarge = t.titleLarge.inter(), titleMedium = t.titleMedium.inter(), titleSmall = t.titleSmall.inter(),
        bodyLarge = t.bodyLarge.inter(), bodyMedium = t.bodyMedium.inter(), bodySmall = t.bodySmall.inter(),
        labelLarge = t.labelLarge.inter(), labelMedium = t.labelMedium.inter(), labelSmall = t.labelSmall.inter(),
    )
}

/**
 * Swaps `target`'s content softly: the old fades out rising a little, the new fades in settling
 * from below. Unlike [FadeThrough] it never holds a key back, so it can follow the focus as it
 * runs along a row; a change mid-way just carries on toward the newest.
 */
@Composable
fun <T> SoftSwap(target: T, modifier: Modifier = Modifier, content: @Composable (T) -> Unit) {
    val fx = LocalFx.current
    var shown by remember { mutableStateOf(target) }
    val alpha = remember { androidx.compose.animation.core.Animatable(1f) }
    val rise = remember { androidx.compose.animation.core.Animatable(0f) }
    androidx.compose.runtime.LaunchedEffect(target) {
        if (target == shown) {
            if (alpha.value != 1f) alpha.animateTo(1f, tween(fx.fadeInMs))
            if (rise.value != 0f) rise.animateTo(0f, tween(fx.fadeInMs))
            return@LaunchedEffect
        }
        kotlinx.coroutines.coroutineScope {
            launch { alpha.animateTo(0f, tween(fx.fadeOutMs, easing = androidx.compose.animation.core.FastOutLinearInEasing)) }
            launch { rise.animateTo(-1f, tween(fx.fadeOutMs)) }
        }
        shown = target
        rise.snapTo(1f)
        kotlinx.coroutines.coroutineScope {
            launch { alpha.animateTo(1f, tween(fx.fadeInMs + 60, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) }
            launch { rise.animateTo(0f, tween(fx.fadeInMs + 120, easing = androidx.compose.animation.core.LinearOutSlowInEasing)) }
        }
    }
    Box(
        modifier.graphicsLayer {
            this.alpha = alpha.value
            translationY = rise.value * 8.dp.toPx()
            compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha
        },
    ) { content(shown) }
}

/** The gap between parts of one arrival: logo, then facts, then words, then buttons. */
internal const val ARRIVE_STAGGER_MS = 70

/**
 * Part of a screen arriving in its turn, after the Apple TV app's entrances: it fades in and
 * rises a little, `order` beats after the first part, each time `key` changes. Only the layer's
 * alpha and position move, so it costs the same on every tier.
 */
@Composable
internal fun Modifier.arrive(key: Any?, order: Int, rise: androidx.compose.ui.unit.Dp = 14.dp): Modifier {
    val fx = LocalFx.current
    val a = remember { androidx.compose.animation.core.Animatable(0f) }
    androidx.compose.runtime.LaunchedEffect(key) {
        a.snapTo(0f)
        kotlinx.coroutines.delay((order * ARRIVE_STAGGER_MS).toLong())
        a.animateTo(1f, tween(fx.fadeInMs + 220, easing = androidx.compose.animation.core.CubicBezierEasing(0.2f, 0f, 0f, 1f)))
    }
    return graphicsLayer {
        alpha = a.value
        translationY = (1f - a.value) * rise.toPx()
        compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha
    }
}

/** Small capitals over a title, as the Apple TV app labels what it features ("NO. 3 IN FILMS"). */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun Eyebrow(text: String, modifier: Modifier = Modifier) {
    Text(
        text.uppercase(), modifier = modifier, maxLines = 1,
        style = H.caption.copy(color = H.text.copy(alpha = 0.72f), fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold, fontSize = 12.sp_(), letterSpacing = androidx.compose.ui.unit.TextUnit(1.6f, androidx.compose.ui.unit.TextUnitType.Sp)),
    )
}

/**
 * A rounded fill read while drawing (the default radius makes a pill, or a circle). A colour on
 * its way, as a button takes the focus, then only redraws; read by `background`, it rebuilt the
 * control on every frame of the change.
 */
internal fun Modifier.roundFill(color: androidx.compose.runtime.State<Color>, radius: androidx.compose.ui.unit.Dp = androidx.compose.ui.unit.Dp.Infinity): Modifier = drawBehind {
    val r = minOf(radius.toPx(), size.minDimension / 2)
    drawRoundRect(color.value, cornerRadius = androidx.compose.ui.geometry.CornerRadius(r))
}

/** Brightness read while drawing, so words on their way to lit are not composed again each frame. */
internal fun Modifier.litBy(alpha: () -> Float): Modifier = graphicsLayer {
    this.alpha = alpha()
    compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha
}
