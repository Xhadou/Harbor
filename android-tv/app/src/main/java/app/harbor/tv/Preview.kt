package app.harbor.tv

import android.os.SystemClock
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import kotlin.math.roundToInt
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.transform.RoundedCornersTransformation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The Mac's card previews (`lib/card-preview/policy.ts`): a poster the focus rests on opens wide
 * in place onto the title's picture, with its trailer where the tier plays them. Resting is long,
 * so moving along a row opens nothing; once one has been open the next opens sooner.
 */
object Previews {
    /** How long focus rests on a card before the first preview opens (`PREVIEW_REST_MS`). */
    private const val REST_MS = 3_000L
    /** The wait on the next card while a preview is, or has just been, open (`PREVIEW_HANDOFF_MS`). */
    private const val HANDOFF_MS = 1_000L
    /** How long after a preview closes the next card still counts as the next (`PREVIEW_WARM_MS`). */
    private const val WARM_MS = 1_200L
    /** When the trailer is looked up, well before the card opens (`PREVIEW_LOOKUP_MS`). */
    const val LOOKUP_MS = 300L

    /** A card's trailer is on screen: the hero's own waits for it, as on the Mac. */
    var playing by mutableStateOf(false)
    private var lastOpenAt = Long.MIN_VALUE / 2

    fun touch() { lastOpenAt = SystemClock.uptimeMillis() }
    fun waitMs(): Long = if (SystemClock.uptimeMillis() - lastOpenAt <= WARM_MS) HANDOFF_MS else REST_MS
}

/**
 * A row's poster that opens into its preview. Opened, it is as tall as before and 16:9 wide:
 * the poster gives way to the title's wide picture (and trailer), and the line under it gains
 * the year, runtime, genres and rating. The row keeps its height, so nothing below moves.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
internal fun PreviewCard(meta: Meta, width: Dp, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    var open by remember { mutableStateOf(false) }
    val height = width * 1.5f
    val wide = height * 16f / 9f
    val density = LocalDensity.current
    val context = LocalContext.current
    val whole = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()

    LaunchedEffect(focused) {
        if (!focused) {
            if (open) Previews.touch()
            open = false
            return@LaunchedEffect
        }
        val wait = Previews.waitMs()
        delay(Previews.LOOKUP_MS)
        Trailers.warm(meta, fx.trailerHeight)
        delay(wait - Previews.LOOKUP_MS)
        open = true
        // The opened card is wider than the room left at the row's end: the row makes way.
        scope.launch { whole.bringIntoView(with(density) { Rect(0f, 0f, wide.toPx(), height.toPx()) }) }
        while (true) { Previews.touch(); delay(500) }
    }
    // Read only while laying out and drawing: a frame of the opening moves and fades, and
    // composes nothing. Composing every frame cost Lite 34 ms frames.
    val progress = animateFloatAsState(
        if (open) 1f else 0f,
        tween(if (open) fx.previewOpenMs else fx.previewCloseMs, easing = FastOutSlowInEasing),
        label = "preview",
    )
    val shown by remember { derivedStateOf { progress.value > 0f } }
    val covered by remember { derivedStateOf { progress.value >= 1f } }
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "lift")
    val closedPx = with(density) { width.roundToPx() }
    val openPx = with(density) { wide.roundToPx() }
    val widthNow = { closedPx + ((openPx - closedPx) * progress.value).roundToInt() }

    val posterPx = with(density) { (width.toPx() * fx.imageScale).toInt() }
    val radius = with(density) { 10.dp.toPx() }
    val poster = remember(meta.poster, posterPx) {
        ImageRequest.Builder(context).data(meta.poster).size(posterPx, (posterPx * 1.5f).toInt())
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    val pictureUrl = meta.background ?: imdbOf(meta.id)?.let { "https://images.metahub.space/background/medium/$it/img" }
    val widePx = with(density) { (wide.toPx() * fx.imageScale).toInt() }
    val picture = remember(pictureUrl, widePx) {
        ImageRequest.Builder(context).data(pictureUrl).size(widePx, (widePx * 9 / 16))
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).build()
    }

    Column {
        Box(
            Modifier
                .layout { m, _ ->
                    val w = widthNow()
                    val h = height.roundToPx()
                    val p = m.measure(Constraints.fixed(w, h))
                    layout(w, h) { p.place(0, 0) }
                }
                .bringIntoViewRequester(whole)
                .then(modifier)
                .graphicsLayer {
                    scaleX = lift; scaleY = lift
                    shadowElevation = if (fx.shadows && focused) 28f else 0f
                    ambientShadowColor = Color.Black; spotShadowColor = Color.Black
                }
                // A trailer's picture has square corners; Lite plays none and is spared the clip.
                .then(if (fx.trailerHeight > 0 && shown) Modifier.clip(RoundedCornerShape(10.dp)) else Modifier)
                .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
                .clickable(interactionSource = null, indication = null, onClick = onClick),
        ) {
            if (!covered) AsyncImage(poster, meta.name, Modifier.fillMaxSize().graphicsLayer { alpha = 1f - progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha }, contentScale = ContentScale.Crop)
            // The wide picture is fetched as soon as focus arrives, so it is there when the card opens.
            if (focused || shown) AsyncImage(picture, null, Modifier.fillMaxSize().graphicsLayer { alpha = progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha }, contentScale = ContentScale.Crop)
            if (open) TrailerLayer(meta, waitMs = 0, onShowing = { Previews.playing = it })
        }
        Spacer(Modifier.height(8.dp))
        // Each line is laid out once at its own width; the card's changing width only uncovers it.
        Box(
            Modifier
                .layout { m, c ->
                    val p = m.measure(c.copy(minWidth = 0, maxWidth = openPx))
                    layout(widthNow(), p.height) { p.place(0, 0) }
                }
                .clipToBounds(),
        ) {
            if (!covered) {
                Text(
                    meta.name, style = H.label.copy(color = if (focused) H.text else H.dim),
                    maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.width(width).graphicsLayer { alpha = 1f - progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
                )
            }
            if (shown) {
                Row(
                    Modifier.width(wide).graphicsLayer { alpha = progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
                    verticalAlignment = Alignment.CenterVertically,
                ) { OpenLine(meta, titleMax = width) }
            }
        }
    }
}

/** The opened card's line: the title, then the year, runtime and genre, then the IMDb rating. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun RowScope.OpenLine(meta: Meta, titleMax: Dp) {
    Text(meta.name, style = H.label, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = titleMax))
    val facts = listOfNotNull(meta.releaseInfo, meta.runtime, meta.genres.firstOrNull()).joinToString("  ·  ")
    if (facts.isNotEmpty()) {
        Spacer(Modifier.width(14.dp))
        Text(facts, style = H.body.copy(color = H.text.copy(alpha = 0.8f)), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
    }
    meta.imdbRating?.takeIf { it.isNotBlank() }?.let { r ->
        Spacer(Modifier.width(12.dp))
        ImdbBadge()
        Spacer(Modifier.width(6.dp))
        Text(r, style = H.label)
    }
}
