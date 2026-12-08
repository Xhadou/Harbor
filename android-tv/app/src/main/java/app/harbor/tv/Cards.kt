package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.animateFloat
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.transform.RoundedCornersTransformation

/** Cards' corners: the Apple TV app's are soft but not round. */
internal val CardRadius = 12.dp
private val CardShape = RoundedCornerShape(CardRadius)

/** The space between cards in a row: tvOS's 40 pt. */
internal val CardGap = 20.dp

/**
 * How a card shows focus, after the Apple TV app: it lifts toward you, larger, with a soft
 * shadow falling under it, and catches the light along its edge. No outline, on any tier: the
 * shadow is [focusShadow]'s baked one, which every GPU affords.
 */
@Composable
internal fun Modifier.cardLift(focused: Boolean): Modifier {
    val fx = LocalFx.current
    val squish = pressSquish(focused)
    val lift = animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "cardLift")
    return this
        .graphicsLayer { val s = (1f + (fx.lift - 1f) * lift.value) * squish.value; scaleX = s; scaleY = s }
        .drawBehind { focusShadow(lift.value) }
        .then(squish.keys)
}

/** A press felt in the hand: the scale while OK is held, and the key listener that drives it. */
internal class Squish(val value: Float, val keys: Modifier)

/**
 * The focused thing dips a little while OK is held and springs back as it is let go, as a
 * tvOS card gives under a click. It only watches the key, never takes it: the click, and a hold
 * that opens a menu, go on exactly as before. Put `keys` before the clickable in the chain.
 */
@Composable
internal fun pressSquish(focused: Boolean): Squish {
    var pressed by remember { mutableStateOf(false) }
    // A hold that opens a menu takes the focus before the key comes up: let go of the dip then.
    androidx.compose.runtime.LaunchedEffect(focused) { if (!focused) pressed = false }
    val v by animateFloatAsState(
        if (pressed) 0.95f else 1f,
        if (pressed) tween(90) else androidx.compose.animation.core.spring(dampingRatio = 0.45f, stiffness = 700f),
        label = "squish",
    )
    val keys = Modifier.onPreviewKeyEvent { e ->
        val select = e.key == androidx.compose.ui.input.key.Key.DirectionCenter || e.key == androidx.compose.ui.input.key.Key.Enter || e.key == androidx.compose.ui.input.key.Key.NumPadEnter
        if (select) pressed = e.type == androidx.compose.ui.input.key.KeyEventType.KeyDown
        false
    }
    return Squish(v, keys)
}

/**
 * Light catching a lifted card: a soft sheen over its top, and once, as the focus lands, a band
 * of light sweeping across it corner to corner, as tvOS's cards catch the light when they tilt.
 * Drawn as one rounded rectangle on the card itself: no layer, no offscreen pass, on every tier.
 */
@Composable
private fun Sheen(focused: Boolean) {
    val fx = LocalFx.current
    val a by animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs + 60), label = "sheen")
    val sweep = remember { androidx.compose.animation.core.Animatable(0f) }
    androidx.compose.runtime.LaunchedEffect(focused) {
        if (!focused) return@LaunchedEffect
        sweep.snapTo(0f)
        kotlinx.coroutines.delay(fx.liftMs / 2L)
        sweep.animateTo(1f, tween(GLINT_MS, easing = androidx.compose.animation.core.FastOutSlowInEasing))
    }
    if (a <= 0f) return
    Box(
        Modifier.fillMaxSize().drawBehind {
            val r = androidx.compose.ui.geometry.CornerRadius(CardRadius.toPx())
            drawRoundRect(Brush.verticalGradient(0f to Color.White.copy(alpha = 0.14f * a), 0.4f to Color.Transparent), cornerRadius = r)
            // The card's edge catches the light: a hairline, brightest along the top, not a ring.
            val hair = 1.dp.toPx()
            drawRoundRect(
                Brush.verticalGradient(0f to Color.White.copy(alpha = 0.55f * a), 0.5f to Color.White.copy(alpha = 0.16f * a), 1f to Color.White.copy(alpha = 0.26f * a)),
                topLeft = androidx.compose.ui.geometry.Offset(hair / 2, hair / 2), size = androidx.compose.ui.geometry.Size(size.width - hair, size.height - hair),
                cornerRadius = r, style = androidx.compose.ui.graphics.drawscope.Stroke(hair),
            )
            val t = sweep.value
            if (t in 0.001f..0.999f) {
                // A diagonal band, a third of the card wide, from beyond its left edge to beyond its right.
                val w = size.width; val h = size.height
                val x = -w * 0.6f + t * w * 2.2f
                drawRoundRect(
                    Brush.linearGradient(
                        0f to Color.Transparent, 0.5f to Color.White.copy(alpha = 0.22f * a), 1f to Color.Transparent,
                        start = androidx.compose.ui.geometry.Offset(x, 0f), end = androidx.compose.ui.geometry.Offset(x + w * 0.45f, h * 0.45f),
                    ),
                    cornerRadius = r,
                )
            }
        },
    )
}

/**
 * A card still waiting for its picture: the quiet panel with a faint band of light passing
 * over it, so a slow picture reads as on its way rather than missing. One rounded rectangle and
 * one gradient a frame, drawn only until the picture covers it.
 */
@Composable
internal fun Modifier.shimmer(): Modifier {
    val t by androidx.compose.animation.core.rememberInfiniteTransition(label = "shimmer").animateFloat(
        0f, 1f, androidx.compose.animation.core.infiniteRepeatable(tween(1400, easing = androidx.compose.animation.core.LinearEasing)), label = "shimmerT",
    )
    return drawBehind {
        val r = androidx.compose.ui.geometry.CornerRadius(CardRadius.toPx())
        drawRoundRect(H.surface, cornerRadius = r)
        val x = -size.width + t * size.width * 3f
        drawRoundRect(
            Brush.linearGradient(
                0f to Color.Transparent, 0.5f to Color.White.copy(alpha = 0.06f), 1f to Color.Transparent,
                start = androidx.compose.ui.geometry.Offset(x, 0f), end = androidx.compose.ui.geometry.Offset(x + size.width, size.height * 0.3f),
            ),
            cornerRadius = r,
        )
    }
}

/** How long the light takes to cross a focused card. */
private const val GLINT_MS = 720

/**
 * A poster. `label`: the name under it, for grids; rows leave it out, as the title's details
 * are shown above them. Until the picture comes the card shows the name on a quiet panel.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PosterTile(
    name: String, poster: String?, width: Dp, modifier: Modifier = Modifier, label: Boolean = false, sub: String? = null,
    progress: Float = 0f, onFocus: () -> Unit = {}, onClick: () -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val widthPx = with(density) { (width.toPx() * fx.imageScale * fx.lift).toInt() }
    val radius = with(density) { CardRadius.toPx() }
    val request = remember(poster, widthPx) {
        ImageRequest.Builder(context).data(poster).size(widthPx, (widthPx * 1.5f).toInt())
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    var loaded by remember(poster) { mutableStateOf(false) }
    // No picture coming: the plain panel with the name, not a shimmer that never ends.
    var missing by remember(poster) { mutableStateOf(poster == null) }
    // The lifted card and its shadow lie over its neighbours, whichever side they are on.
    Column(Modifier.width(width).zIndex(if (focused) 1f else 0f)) {
        Box(
            Modifier.fillMaxWidth().height(width * 1.5f)
                .then(modifier)
                .cardLift(focused)
                .morphSource(focused, request)
                .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
                .clickable(interactionSource = null, indication = null, onClick = onClick),
        ) {
            if (!loaded) Box(
                Modifier.fillMaxSize().then(if (missing) Modifier.background(H.surface, CardShape) else Modifier.shimmer()).padding(12.dp),
                contentAlignment = Alignment.BottomStart,
            ) {
                Text(name, style = H.label.copy(color = H.dim, fontSize = 14.sp_()), maxLines = 3, overflow = TextOverflow.Ellipsis)
            }
            if (poster != null) AsyncImage(request, name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, onSuccess = { loaded = true }, onError = { missing = true })
            if (progress > 0f) ProgressLine(progress, Modifier.align(Alignment.BottomStart).padding(10.dp))
            Sheen(focused)
        }
        if (label) {
            Spacer(Modifier.height(12.dp))
            Text(name, style = H.label.copy(color = if (focused) H.text else H.dim, fontSize = 14.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
            sub?.let { Text(it, style = H.caption.copy(color = H.faint), maxLines = 1, overflow = TextOverflow.Ellipsis) }
        }
    }
}

/**
 * A wide card: the title's picture with its logo on it, the progress along its foot, `caption`
 * under it and `badge` ("+2", "New", a day) in its corner. Where there is no logo the name is
 * set on the picture instead.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun LandscapeTile(
    picture: String?, logo: String?, name: String, caption: String?, progress: Float, badge: String?,
    width: Dp, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val widthPx = with(density) { (width.toPx() * fx.imageScale * fx.lift).toInt() }
    val radius = with(density) { CardRadius.toPx() }
    val request = remember(picture, widthPx) {
        ImageRequest.Builder(context).data(picture).size(widthPx, widthPx * 9 / 16)
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    var logoFailed by remember(logo) { mutableStateOf(logo == null) }
    var pictureIn by remember(picture) { mutableStateOf(false) }
    Column(Modifier.width(width).zIndex(if (focused) 1f else 0f)) {
        Box(
            Modifier.fillMaxWidth().height(width * 9f / 16f)
                .then(modifier)
                .cardLift(focused)
                .morphSource(focused, request)
                .then(if (!pictureIn) Modifier.shimmer() else Modifier.background(H.surface, CardShape))
                .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
                .clickable(interactionSource = null, indication = null, onClick = onClick),
        ) {
            AsyncImage(request, name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, onSuccess = { pictureIn = true }, onError = { pictureIn = true })
            // The foot darkens under the logo so it reads on any picture; a small area, cheap on every tier.
            Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().fillMaxHeight(0.55f).background(Brush.verticalGradient(0f to Color.Transparent, 1f to Color(0xB3000000)), RoundedCornerShape(bottomStart = CardRadius, bottomEnd = CardRadius)))
            if (!logoFailed) {
                val logoRequest = remember(logo) { ImageRequest.Builder(context).data(logo).size(480, 180).transformations(TrimMargins()).allowHardware(true).build() }
                AsyncImage(
                    logoRequest, null, contentScale = ContentScale.Fit, alignment = Alignment.BottomStart,
                    onError = { logoFailed = true },
                    modifier = Modifier.align(Alignment.BottomStart).padding(start = 14.dp, bottom = if (progress > 0f) 20.dp else 14.dp)
                        .fillMaxWidth(0.58f).height(width * 0.17f),
                )
            } else Text(
                name, style = H.label.copy(fontSize = 16.sp_(), fontWeight = FontWeight.Bold), maxLines = 2, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.align(Alignment.BottomStart).padding(start = 14.dp, end = 14.dp, bottom = if (progress > 0f) 20.dp else 12.dp),
            )
            if (progress > 0f) ProgressLine(progress, Modifier.align(Alignment.BottomStart).padding(horizontal = 14.dp, vertical = 10.dp))
            badge?.let {
                Text(
                    it, style = H.label.copy(color = H.onLight, fontSize = 12.sp_(), fontWeight = FontWeight.Bold),
                    modifier = Modifier.align(Alignment.TopEnd).padding(10.dp).background(H.light, RoundedCornerShape(6.dp)).padding(horizontal = 7.dp, vertical = 2.dp),
                )
            }
            Sheen(focused)
        }
        if (caption != null) {
            Spacer(Modifier.height(12.dp))
            Text(caption, style = H.caption.copy(color = if (focused) H.text else H.dim, fontSize = 14.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** How far through: a thin white line on a faint track, rounded, as the Apple TV app draws it. */
@Composable
internal fun ProgressLine(progress: Float, modifier: Modifier) {
    Box(modifier.fillMaxWidth().height(4.dp).background(Color(0x59FFFFFF), RoundedCornerShape(2.dp))) {
        Box(Modifier.fillMaxWidth(progress.coerceIn(0.03f, 1f)).fillMaxHeight().background(H.light, RoundedCornerShape(2.dp)))
    }
}

/**
 * A row still on its way: a faint heading bar and a line of empty posters with the shimmer
 * passing over them, in the place the real row will take, so a page never opens on bare words.
 */
@Composable
internal fun ShimmerRow(width: Dp, modifier: Modifier = Modifier, count: Int = 8, edge: Dp = PageEdge) {
    Column(modifier) {
        Box(Modifier.padding(start = edge, bottom = 18.dp).size(180.dp, 22.dp).shimmer())
        Row(Modifier.padding(start = edge), horizontalArrangement = Arrangement.spacedBy(CardGap)) {
            repeat(count) { Box(Modifier.size(width, width * 1.5f).shimmer()) }
        }
    }
}
