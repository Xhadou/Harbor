package app.harbor.tv

import android.os.SystemClock
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.transform.RoundedCornersTransformation
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * When a rested poster opens (the Mac's `lib/card-preview/policy.ts`, timed for a remote). The
 * Mac waits 3 s for a resting pointer, which on a D-pad reads as nothing happening; Netflix's TV
 * cards open as focus lands and their video follows within about a second, which reviewers
 * called restless. Between the two: a short rest, so moving along a row opens nothing on the
 * way, and once one card has been open the next opens almost at once.
 */
object Previews {
    /** How long focus rests on a card before the first one opens. */
    private const val REST_MS = 700L
    /** The wait on the next card while one is, or has just been, open (`PREVIEW_HANDOFF_MS`). */
    private const val HANDOFF_MS = 350L
    /** How long after a card closes the next still counts as the next (`PREVIEW_WARM_MS`). */
    private const val WARM_MS = 1_200L
    /** When the trailer is looked up, well before the card opens (`PREVIEW_LOOKUP_MS`). */
    const val LOOKUP_MS = 200L
    /** From the card opening to its trailer being fetched: the film comes in as the card settles. */
    const val TRAILER_AFTER_MS = 450L

    /** A card's trailer is on screen. */
    var playing by mutableStateOf(false)
    /** The card open now, if any: the stage steps further back behind it. */
    var opened by mutableStateOf<String?>(null)
    private var lastOpenAt = Long.MIN_VALUE / 2

    fun touch() { lastOpenAt = SystemClock.uptimeMillis() }
    fun waitMs(): Long = if (SystemClock.uptimeMillis() - lastOpenAt <= WARM_MS) HANDOFF_MS else REST_MS
}

/**
 * A title's poster in a row. `opens`: rested on, it widens in place to the title's 16:9 picture,
 * the cards after it making way, and its trailer plays inside it (Netflix's TV cards, the Mac's
 * card previews); the title's details stay above the row. Grids leave it shut, since a card
 * that widens there would push a line apart. `label`: its name under it.
 */
@Composable
internal fun PreviewCard(meta: Meta, width: Dp, modifier: Modifier, label: Boolean = true, opens: Boolean = false, onFocus: () -> Unit, onClick: () -> Unit) {
    val wide = meta.background ?: backdropOf(meta.imdb_id ?: meta.id)
    if (opens && !label && wide != null) OpeningCard(meta, wide, width, modifier, onFocus, onClick)
    else PosterTile(meta.name, meta.poster, width, modifier, label = label, sub = if (label) meta.releaseInfo else null, onFocus = onFocus, onClick = onClick)
}

/**
 * The poster that opens. Opened, it is as tall as before and 16:9 wide: the poster gives way to
 * the wide picture, then the trailer. Its lift eases off as it opens, so a wide card doesn't loom
 * over the row. Every frame of the opening only lays out and draws; nothing composes.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun OpeningCard(meta: Meta, wideUrl: String, width: Dp, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    var focused by remember { mutableStateOf(false) }
    var open by remember { mutableStateOf(false) }
    val height = width * 1.5f
    val wide = height * 16f / 9f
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
        if (Trailers.mode != TrailerMode.Off) Trailers.warm(meta, fx.trailerHeight)
        delay(wait - Previews.LOOKUP_MS)
        open = true
        // At the row's end the opened card is wider than the room left: the row makes way.
        scope.launch { whole.bringIntoView(with(density) { Rect(0f, 0f, wide.toPx(), height.toPx()) }) }
        while (true) { Previews.touch(); delay(500) }
    }
    LaunchedEffect(open) {
        if (open) Previews.opened = meta.id
        else if (Previews.opened == meta.id) Previews.opened = null
    }
    // Left open (its title opened, the page gone): the stage mustn't stay stepped back for it.
    androidx.compose.runtime.DisposableEffect(meta.id) { onDispose { if (Previews.opened == meta.id) Previews.opened = null } }
    val progress = animateFloatAsState(
        if (open) 1f else 0f,
        tween(if (open) fx.previewOpenMs else fx.previewCloseMs, easing = Settle),
        label = "opening",
    )
    val shown by remember { derivedStateOf { progress.value > 0f } }
    val covered by remember { derivedStateOf { progress.value >= 1f } }
    // The trailer stays while the card closes, so its sound and picture fade instead of cutting.
    var trailerLive by remember { mutableStateOf(false) }
    LaunchedEffect(open, shown) { if (open) trailerLive = true else if (!shown) trailerLive = false }
    val lift = animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "cardLift")
    val squish = pressSquish(focused)
    val closedPx = with(density) { width.roundToPx() }
    val openPx = with(density) { wide.roundToPx() }
    val widthNow = { closedPx + ((openPx - closedPx) * progress.value).roundToInt() }

    val radius = with(density) { CardRadius.toPx() }
    val posterPx = with(density) { (width.toPx() * fx.imageScale * fx.lift).toInt() }
    val poster = remember(meta.poster, posterPx) {
        ImageRequest.Builder(context).data(meta.poster).size(posterPx, (posterPx * 1.5f).toInt())
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    val widePx = with(density) { (wide.toPx() * fx.imageScale).toInt() }
    val picture = remember(wideUrl, widePx) {
        ImageRequest.Builder(context).data(wideUrl).size(widePx, widePx * 9 / 16)
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).build()
    }
    var posterIn by remember(meta.poster) { mutableStateOf(false) }

    Box(Modifier.zIndex(if (focused) 1f else 0f)) {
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
                    // Lifted while focused, easing most of the way back as it opens wide.
                    val s = (1f + (fx.lift - 1f) * lift.value * (1f - 0.7f * progress.value)) * squish.value
                    scaleX = s; scaleY = s
                }
                .drawBehind { focusShadow(lift.value) }
                .then(squish.keys)
                // Opened, the card goes to its title from its wide picture, which the page then fills the screen with.
                .morphSource(focused, if (open) picture else poster)
                .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
                .clickable(interactionSource = null, indication = null, onClick = onClick),
        ) {
            if (!posterIn) Box(Modifier.fillMaxSize().shimmer().padding(12.dp), contentAlignment = Alignment.BottomStart) {
                Text(meta.name, style = H.label.copy(color = H.dim, fontSize = 14.sp_()), maxLines = 3, overflow = TextOverflow.Ellipsis)
            }
            if (!covered) AsyncImage(
                poster, meta.name,
                Modifier.fillMaxSize().graphicsLayer { alpha = 1f - progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
                contentScale = ContentScale.Crop, onSuccess = { posterIn = true }, onError = { posterIn = true },
            )
            // The wide picture is fetched as focus arrives, so it is there when the card opens.
            if (focused || shown) AsyncImage(
                picture, null,
                Modifier.fillMaxSize().graphicsLayer { alpha = progress.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
                contentScale = ContentScale.Crop,
            )
            if (trailerLive) TrailerLayer(meta, waitMs = Previews.TRAILER_AFTER_MS, paused = !open, corner = CardRadius) { Previews.playing = it }
            Sheen(focused)
        }
    }
}
