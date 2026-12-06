package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Info
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.clickable
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** The Mac's hero turns over every 13 s (`ROTATE_MS` in hero-carousel.tsx). */
private const val ROTATE_MS = 13_000
/** A page features its first few titles, as the Mac's does (`MAX_SLIDES`). */
const val HERO_SLIDES = 8

/** Titles worth a slide: the hero is drawn from the backdrop, so a title without one is left out. */
fun heroSlides(metas: List<Meta>): List<Meta> = metas.filter { it.background != null }.take(HERO_SLIDES)

/** The hero's height: most of the screen, as the Mac's runs nearly the window's height. */
@Composable
fun heroHeight(): Dp = (LocalConfiguration.current.screenHeightDp * 0.72f).dp

/**
 * The Mac's hero carousel for the TV: the featured title's backdrop across the whole width
 * (under the closed rail too), its logo, two lines of synopsis, the facts with the IMDb badge,
 * Play and More info, and the slide markers. The backdrop and the words fade through when the
 * slide changes; the buttons stay put, so the one that has focus keeps it. Right from More info
 * goes to the next slide.
 */
@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun HeroCarousel(slides: List<Meta>, edge: Dp, playFocus: Modifier, onFocus: () -> Unit, onPlay: (Meta) -> Unit, onInfo: (Meta) -> Unit) {
    if (slides.isEmpty()) return
    var index by remember { mutableIntStateOf(0) }
    if (index >= slides.size) index = 0
    val progress = remember { Animatable(0f) }
    // The title whose trailer is on screen. As on the Mac, its slide holds until the trailer
    // has finished, then carries on with the time that was left.
    var trailerFor by remember { mutableStateOf<String?>(null) }
    val meta = slides[index]
    LaunchedEffect(index, slides.size) {
        progress.snapTo(0f)
        while (progress.value < 1f) {
            snapshotFlow { trailerFor == slides[index].id }.first { !it }
            coroutineScope {
                val run = launch { progress.animateTo(1f, tween(((1f - progress.value) * ROTATE_MS).toInt().coerceAtLeast(1), easing = LinearEasing)) }
                val hold = launch { snapshotFlow { trailerFor == slides[index].id }.first { it }; run.cancel() }
                run.join()
                hold.cancel()
            }
        }
        if (slides.size > 1) index = (index + 1) % slides.size
    }
    // Coming back up to the buttons brings the whole hero back, not just enough to show them.
    val whole = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    Box(
        Modifier.fillMaxWidth().height(heroHeight()).bringIntoViewRequester(whole)
            .onFocusChanged { if (it.hasFocus) scope.launch { whole.bringIntoView() } },
    ) {
        FadeThrough(meta, Modifier.fillMaxSize()) { m ->
            HeroBackdrop(m) {
                key(m.id) {
                    TrailerLayer(m, waitMs = 1_000, paused = Previews.playing) { on -> if (on) trailerFor = m.id else if (trailerFor == m.id) trailerFor = null }
                }
            }
        }
        Column(Modifier.align(Alignment.BottomStart).padding(start = edge, bottom = 22.dp).fillMaxWidth()) {
            FadeThrough(meta) { m -> HeroWords(m) }
            Spacer(Modifier.height(18.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                HeroButton("Play", Icons.Filled.PlayArrow, primary = true, playFocus.onFocusChanged { if (it.isFocused) onFocus() }) { onPlay(meta) }
                HeroButton(
                    "More info", Icons.Outlined.Info, primary = false,
                    Modifier.onFocusChanged { if (it.isFocused) onFocus() }.onPreviewKeyEvent {
                        // On the press, not the release: the release of the Right that moved focus
                        // here from Play arrives here too, and must not also turn the slide.
                        if (it.key == Key.DirectionRight && slides.size > 1) {
                            if (it.type == KeyEventType.KeyDown) index = (index + 1) % slides.size
                            true
                        } else false
                    },
                ) { onInfo(meta) }
            }
            Spacer(Modifier.height(20.dp))
            if (slides.size > 1) Markers(slides.size, index, { progress.value }, Modifier.align(Alignment.CenterHorizontally).padding(end = edge))
        }
    }
}

@Composable
private fun HeroBackdrop(m: Meta, trailer: @Composable () -> Unit) {
    val fx = LocalFx.current
    Box(Modifier.fillMaxSize()) {
        // Lite draws the picture dimmed and no gradients: one layer, which its GPU can afford.
        AsyncImage(m.background, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = if (fx.backdropGradients) 1f else 0.5f)
        trailer()
        if (fx.backdropGradients) {
            Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color(0xE60A0B0C), 0.55f to Color(0x330A0B0C), 1f to Color.Transparent)))
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to H.bg)))
        }
    }
}

/** Logo (or the name when there is none), synopsis, facts: fixed heights, so the buttons below never move. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HeroWords(m: Meta) {
    val context = LocalContext.current
    Column(Modifier.widthIn(max = 520.dp)) {
        Box(Modifier.height(96.dp).fillMaxWidth(0.9f), contentAlignment = Alignment.BottomStart) {
            if (m.logo != null) {
                val request = remember(m.logo) {
                    coil.request.ImageRequest.Builder(context).data(m.logo).size(720, 270).allowHardware(true).build()
                }
                AsyncImage(request, m.name, Modifier.heightIn(max = 96.dp).widthIn(max = 380.dp), contentScale = ContentScale.Fit, alignment = Alignment.BottomStart)
            } else {
                Text(m.name, style = H.title.copy(fontSize = 40.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        Spacer(Modifier.height(14.dp))
        Text(m.description.orEmpty(), style = H.body.copy(color = H.text.copy(alpha = 0.85f), fontSize = 16.sp_(), lineHeight = 23.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.height(46.dp))
        Spacer(Modifier.height(10.dp))
        Facts(m)
    }
}

/** "2025– · 53 min · Crime, Drama" then the IMDb badge and rating, as the Mac's hero writes them. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun Facts(m: Meta) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.height(24.dp)) {
        val line = listOfNotNull(m.releaseInfo, m.runtime, m.genres.take(2).joinToString(", ").ifBlank { null }).joinToString("  ·  ")
        Text(line, style = H.body.copy(color = H.text.copy(alpha = 0.8f), fontSize = 15.sp_()), maxLines = 1)
        m.imdbRating?.takeIf { it.isNotBlank() }?.let { r ->
            Spacer(Modifier.width(14.dp))
            ImdbBadge()
            Spacer(Modifier.width(6.dp))
            Text(r, style = H.label.copy(fontSize = 15.sp_()))
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun ImdbBadge() {
    Box(Modifier.clip(RoundedCornerShape(3.dp)).background(Color(0xFFF5C518)).padding(horizontal = 4.dp, vertical = 1.dp)) {
        Text("IMDb", style = H.label.copy(color = Color.Black, fontSize = 11.sp_(), fontWeight = FontWeight.Black))
    }
}

/** The Mac's two hero buttons: Play filled, More info quiet. Focus fills a button light and lifts it. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HeroButton(label: String, icon: ImageVector, primary: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by androidx.compose.animation.core.animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.6f else 1f, tween(fx.liftMs), label = "heroBtn")
    val fill = when {
        focused -> H.light
        primary -> H.light.copy(alpha = 0.82f)
        else -> Color(0x5C2A2D33)
    }
    val ink = if (focused || primary) H.onLight else H.text
    Row(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(RoundedCornerShape(10.dp)).background(fill)
            .onFocusChanged { focused = it.isFocused }
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(start = 18.dp, end = 22.dp, top = 11.dp, bottom = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Image(icon, null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
        Spacer(Modifier.width(8.dp))
        Text(label, style = H.label.copy(color = ink, fontSize = 16.sp_()))
    }
}

/** The slide markers: the one on show is long and fills as its time runs, as on the Mac. */
@Composable
private fun Markers(count: Int, active: Int, progress: () -> Float, modifier: Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        repeat(count) { i ->
            val w by animateDpAsState(if (i == active) 40.dp else 16.dp, tween(LocalFx.current.liftMs + 80), label = "marker")
            Box(
                Modifier.width(w).height(4.dp).clip(RoundedCornerShape(2.dp)).background(H.text.copy(alpha = 0.3f))
                    .drawBehind { if (i == active) drawRect(H.text, size = Size(size.width * progress(), size.height)) },
            )
        }
    }
}
