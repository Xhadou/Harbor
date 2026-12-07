package app.harbor.tv

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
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

/** The hero's height: nearly the whole screen, so only the first row's top shows under it. */
@Composable
fun heroHeight(): Dp = (LocalConfiguration.current.screenHeightDp * 0.80f).dp

/** metahub's pictures by IMDb id: the wide backdrop and the transparent logo. */
internal fun backdropOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/background/large/$it/img" }
internal fun logoOf(id: String): String? = imdbOf(id)?.let { "https://images.metahub.space/logo/medium/$it/img" }

/**
 * What the top of a page says about the card the focus is on, after the Apple TV app: the
 * title's logo, one line of facts, a few lines about it; and the picture the stage shows behind.
 */
data class Spotlight(
    val key: String,
    val name: String,
    val logo: String?,
    val picture: String?,
    val facts: String,
    val rating: String?,
    val text: String?,
    /** The title whose trailer may play behind, where it has one. */
    val trailer: Meta?,
    /** Small capitals over the logo: where the card sits ("No. 3 · Popular movies", "New episode"). */
    val eyebrow: String? = null,
)

internal fun factsOf(m: Meta) = listOfNotNull(
    m.releaseInfo?.takeIf { it.isNotBlank() }, m.runtime?.takeIf { it.isNotBlank() },
    m.genres.take(2).joinToString(", ").ifBlank { null },
).joinToString("  ·  ")

internal fun Meta.spotlight() = Spotlight(
    id, name, logo ?: logoOf(imdb_id ?: id), background ?: backdropOf(imdb_id ?: id) ?: ambientOf(poster), factsOf(this), imdbRating?.takeIf { it.isNotBlank() },
    description?.takeIf { it.isNotBlank() }, this,
)

internal fun LibItem.spotlight() = Spotlight(
    _id, name, logoOf(_id), backdropOf(_id) ?: ambientOf(poster),
    listOfNotNull(if (type == "series") "Series" else "Film", episodeLabel(this), timeLeft(this)).joinToString("  ·  "),
    null, null, null,
)

internal fun NewEpisode.spotlight(due: String?) = Spotlight(
    key, seriesName, logoOf(seriesId), backdropOf(seriesId) ?: still,
    listOfNotNull("S$season · E$episode", due).joinToString("  ·  "), null,
    // "Episode 11" says nothing the line above doesn't.
    title.takeIf { it.isNotBlank() && !Regex("(?i)episode \\d+").matches(it.trim()) }, null,
)

/**
 * The featured carousel at the top of a page: the slide's logo, its facts and a line about it,
 * Play and More info, the slide markers. The picture itself is on the stage behind the page.
 * The words change with a soft fade and lift; the buttons stay put, so the one that has focus
 * keeps it. Right from More info goes to the next slide. `top`: what sits above it (filters).
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun HeroCarousel(
    slides: List<Meta>, edge: Dp, playFocus: Modifier, shown: Boolean, onFocus: () -> Unit, onSlide: (Meta) -> Unit,
    onPlay: (Meta) -> Unit, onInfo: (Meta) -> Unit, top: (@Composable () -> Unit)? = null, eyebrow: (Meta) -> String? = { null },
) {
    if (slides.isEmpty()) return
    val fx = LocalFx.current
    var index by remember { mutableIntStateOf(0) }
    if (index >= slides.size) index = 0
    val progress = remember { Animatable(0f) }
    val meta = slides[index]
    LaunchedEffect(meta.id) { onSlide(meta) }
    LaunchedEffect(index, slides.size, shown) {
        if (!shown) return@LaunchedEffect
        progress.snapTo(0f)
        // As on the Mac, a slide whose trailer is playing holds until it has finished.
        fun playing() = Stage.playing && Stage.trailer?.id == slides[index].id
        while (progress.value < 1f) {
            snapshotFlow { playing() }.first { !it }
            coroutineScope {
                val run = launch { progress.animateTo(1f, tween(((1f - progress.value) * ROTATE_MS).toInt().coerceAtLeast(1), easing = LinearEasing)) }
                val hold = launch { snapshotFlow { playing() }.first { it }; run.cancel() }
                run.join()
                hold.cancel()
            }
        }
        if (slides.size > 1) index = (index + 1) % slides.size
    }
    // Leaving for the rows, the words go up and out; coming back, they settle in again.
    val presence by animateFloatAsState(if (shown) 1f else 0f, tween(fx.crossfadeMs + 140), label = "heroPresence")
    Box(Modifier.fillMaxWidth().height(heroHeight())) {
        top?.let { Box(Modifier.align(Alignment.TopStart).padding(top = 28.dp)) { it() } }
        Column(
            Modifier.align(Alignment.BottomStart).padding(start = edge, bottom = 34.dp).fillMaxWidth()
                .graphicsLayer { alpha = presence; translationY = (1f - presence) * -24.dp.toPx(); compositingStrategy = CompositingStrategy.ModulateAlpha },
        ) {
            SoftSwap(meta) { m -> HeroWords(m, eyebrow(m)) }
            Spacer(Modifier.height(22.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                PillButton("Play", Icons.Filled.PlayArrow, primary = true, playFocus.onFocusChanged { if (it.isFocused) onFocus() }) { onPlay(meta) }
                PillButton(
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
                Spacer(Modifier.weight(1f))
                if (slides.size > 1) Markers(slides.size, index, { progress.value }, Modifier.padding(end = edge))
            }
        }
    }
}

/** Logo (or the name where there is none), the facts, two lines about it: fixed heights, so nothing under them moves. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HeroWords(m: Meta, eyebrow: String?) {
    // Each part comes in its turn: the label, the logo, the facts, the words.
    Column(Modifier.widthIn(max = 500.dp)) {
        Box(Modifier.height(150.dp).fillMaxWidth(), contentAlignment = Alignment.BottomStart) {
            Column {
                eyebrow?.let { Box(Modifier.arrive(m.id, 0, rise = 8.dp)) { Eyebrow(it) }; Spacer(Modifier.height(12.dp)) }
                Box(Modifier.arrive(m.id, 1)) {
                    LogoOrName(m.name, m.logo ?: logoOf(m.imdb_id ?: m.id), maxHeight = 120.dp, maxWidth = 430.dp, style = H.display)
                }
            }
        }
        Spacer(Modifier.height(18.dp))
        Box(Modifier.arrive(m.id, 2)) { FactsLine(factsOf(m), m.imdbRating?.takeIf { it.isNotBlank() }) }
        Spacer(Modifier.height(10.dp))
        Text(
            m.description.orEmpty(), style = H.body.copy(color = H.text.copy(alpha = 0.78f), fontSize = 15.sp_(), lineHeight = 22.sp_()),
            maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.height(44.dp).arrive(m.id, 3),
        )
    }
}

/**
 * The top of a page while focus is in its rows: what the focused card is. It fades with the
 * focus between cards, never holding a key back, so moving fast along a row stays fast.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun InfoPane(spot: Spotlight?, visible: Boolean, edge: Dp, modifier: Modifier = Modifier) {
    val fx = LocalFx.current
    val presence by animateFloatAsState(if (visible && spot != null) 1f else 0f, tween(fx.crossfadeMs + 140), label = "infoPresence")
    if (presence <= 0f || spot == null) return
    Box(
        modifier.padding(start = edge, top = 22.dp, end = edge)
            .graphicsLayer { alpha = presence; translationY = (1f - presence) * 18.dp.toPx(); compositingStrategy = CompositingStrategy.ModulateAlpha },
    ) {
        SoftSwap(spot) { s ->
            Column(Modifier.widthIn(max = 540.dp)) {
                // The label sits just over the logo, however tall the logo is.
                Box(Modifier.height(100.dp).fillMaxWidth(), contentAlignment = Alignment.BottomStart) {
                    Column {
                        s.eyebrow?.let { Eyebrow(it); Spacer(Modifier.height(10.dp)) }
                        LogoOrName(s.name, s.logo, maxHeight = 74.dp, maxWidth = 360.dp, style = H.title)
                    }
                }
                Spacer(Modifier.height(10.dp))
                FactsLine(s.facts, s.rating)
                s.text?.let {
                    Spacer(Modifier.height(6.dp))
                    Text(it, style = H.body.copy(color = H.text.copy(alpha = 0.72f)), maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

/** "2025  ·  53 min  ·  Crime, Drama", then the IMDb badge and rating. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun FactsLine(facts: String, rating: String?) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.height(22.dp)) {
        if (facts.isNotBlank()) Text(facts, style = H.label.copy(color = H.text.copy(alpha = 0.82f), fontWeight = FontWeight.Medium), maxLines = 1)
        rating?.let { r ->
            if (facts.isNotBlank()) Spacer(Modifier.width(14.dp))
            ImdbBadge()
            Spacer(Modifier.width(6.dp))
            Text(r, style = H.label)
        }
    }
}

/** Kept for the callers that write facts from a whole meta. */
@Composable
internal fun Facts(m: Meta) = FactsLine(factsOf(m), m.imdbRating?.takeIf { it.isNotBlank() })

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun ImdbBadge() {
    Box(Modifier.background(Color(0xFFF5C518), RoundedCornerShape(4.dp)).padding(horizontal = 5.dp, vertical = 1.dp)) {
        Text("IMDb", style = H.label.copy(color = Color.Black, fontSize = 11.sp_(), fontWeight = FontWeight.ExtraBold))
    }
}

/**
 * A title's logo, or its name set large where it has none. The name waits a moment, so a logo on
 * its way doesn't flash the name first; either fades in.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun LogoOrName(name: String, logo: String?, maxHeight: Dp, maxWidth: Dp, style: TextStyle) {
    val fx = LocalFx.current
    val context = LocalContext.current
    var ready by remember(logo) { mutableStateOf(false) }
    var failed by remember(logo) { mutableStateOf(logo == null) }
    var settled by remember(logo) { mutableStateOf(logo == null) }
    LaunchedEffect(logo) { if (logo != null) { kotlinx.coroutines.delay(600); settled = true } }
    val words = failed && settled || (failed && logo == null)
    val logoAlpha by animateFloatAsState(if (ready && !failed) 1f else 0f, tween(fx.fadeInMs * 2), label = "logo")
    val nameAlpha by animateFloatAsState(if (words) 1f else 0f, tween(fx.fadeInMs * 2), label = "name")
    Box(Modifier.heightIn(max = maxHeight).widthIn(max = maxWidth), contentAlignment = Alignment.BottomStart) {
        // A long name takes a size whose two lines fit in the logo's height, instead of running
        // out of it over whatever sits below.
        val fitted = remember(name, style, maxHeight) {
            val most = maxHeight.value / 2.4f
            fun sp(v: Float) = androidx.compose.ui.unit.TextUnit(v, androidx.compose.ui.unit.TextUnitType.Sp)
            if (name.length > 16 && style.fontSize.isSp && style.fontSize.value > most) style.copy(fontSize = sp(most), lineHeight = sp(most * 1.12f)) else style
        }
        if (nameAlpha > 0f) Text(
            name, style = fitted, maxLines = 2, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.graphicsLayer { alpha = nameAlpha; compositingStrategy = CompositingStrategy.ModulateAlpha },
        )
        if (logo != null && !failed) {
            val request = remember(logo) { coil.request.ImageRequest.Builder(context).data(logo).size(860, 320).allowHardware(true).build() }
            AsyncImage(
                request, name,
                Modifier.heightIn(max = maxHeight).widthIn(max = maxWidth)
                    .graphicsLayer { alpha = logoAlpha; compositingStrategy = CompositingStrategy.ModulateAlpha },
                contentScale = ContentScale.Fit, alignment = Alignment.BottomStart,
                onSuccess = { ready = true }, onError = { failed = true },
            )
        }
    }
}

/**
 * A button on artwork, after the Apple TV app: Play white, the others glass; focus fills a
 * button white and lifts it.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PillButton(label: String, icon: ImageVector?, primary: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.7f else 1f, tween(fx.liftMs), label = "pill")
    val squish = pressSquish(focused)
    val fill by androidx.compose.animation.animateColorAsState(
        when {
            focused -> H.light
            primary -> H.light.copy(alpha = 0.88f)
            else -> H.glass
        },
        tween(fx.liftMs), label = "pillFill",
    )
    val ink = if (focused || primary) H.onLight else H.text
    Row(
        modifier
            .graphicsLayer { scaleX = scale * squish.value; scaleY = scale * squish.value }
            .background(fill, RoundedCornerShape(12.dp))
            .onFocusChanged { focused = it.isFocused }
            .then(squish.keys)
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(start = if (icon != null) 20.dp else 26.dp, end = 26.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Image(icon, null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
            Spacer(Modifier.width(9.dp))
        }
        Text(label, style = H.label.copy(color = ink, fontSize = 16.sp_()))
    }
}

/** The slide markers: the one on show is long and fills as its time runs. */
@Composable
private fun Markers(count: Int, active: Int, progress: () -> Float, modifier: Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
        repeat(count) { i ->
            val w by animateDpAsState(if (i == active) 34.dp else 7.dp, tween(LocalFx.current.liftMs + 120), label = "marker")
            Box(
                Modifier.width(w).height(7.dp).background(H.text.copy(alpha = 0.32f), RoundedCornerShape(4.dp))
                    .drawBehind { if (i == active) drawRoundRect(H.text, size = Size(size.width * progress(), size.height), cornerRadius = androidx.compose.ui.geometry.CornerRadius(size.height / 2)) },
            )
        }
    }
}
