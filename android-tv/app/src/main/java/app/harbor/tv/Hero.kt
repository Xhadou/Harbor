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
import androidx.compose.foundation.focusGroup
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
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

/** Home leaves room for a complete Continue Watching tile. Other shelves also need their filters. */
@Composable
private fun heroHeight(compact: Boolean): Dp = (LocalConfiguration.current.screenHeightDp * if (compact) 0.62f else 0.80f).dp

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
)

internal fun Meta.stagePicture() = background ?: backdropOf(imdb_id ?: id) ?: ambientOf(poster)

internal fun Meta.spotlight() = Spotlight(
    id, name, logo ?: logoOf(imdb_id ?: id), stagePicture(), factsOf(this), listedScore(this),
    description?.takeIf { it.isNotBlank() }, this,
)

internal fun LibItem.stagePicture() = backdropOf(_id) ?: ambientOf(poster)

internal fun LibItem.spotlight() = Spotlight(
    _id, name, logoOf(_id), stagePicture(),
    listOfNotNull(if (type == "series") "Series" else "Film", episodeLabel(this), timeLeft(this)).joinToString("  ·  "),
    null, null, null,
)

internal fun NewEpisode.stagePicture() = backdropOf(seriesId) ?: still

internal fun NewEpisode.spotlight(due: String?) = Spotlight(
    key, seriesName, logoOf(seriesId), stagePicture(),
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
@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
fun HeroCarousel(
    slides: List<Meta>, edge: Dp, playFocus: Modifier, compact: Boolean, shown: Boolean, onFocus: () -> Unit, onSlide: (Meta) -> Unit,
    resumes: (Meta) -> Boolean, onPlay: (Meta) -> Unit, onInfo: (Meta) -> Unit, top: (@Composable () -> Unit)? = null, eyebrow: (Meta) -> String? = { null },
) {
    if (slides.isEmpty()) return
    val fx = LocalFx.current
    var index by remember { mutableIntStateOf(0) }
    if (index >= slides.size) index = 0
    val progress = remember { Animatable(0f) }
    val meta = slides[index]
    val play = remember { FocusRequester() }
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
    Box(Modifier.fillMaxWidth().height(heroHeight(compact))) {
        top?.let { Box(Modifier.align(Alignment.TopStart)) { it() } }
        Column(
            Modifier.align(Alignment.BottomStart).padding(start = edge, bottom = if (compact) 24.dp else 34.dp).fillMaxWidth()
                .graphicsLayer { alpha = presence; translationY = (1f - presence) * -24.dp.toPx(); compositingStrategy = CompositingStrategy.ModulateAlpha },
        ) {
            SoftSwap(meta) { m -> HeroWords(m, eyebrow(m), compact) }
            Spacer(Modifier.height(if (compact) 16.dp else 22.dp))
            // Coming back to the hero from anywhere (the rows, the sidebar, the filters above),
            // the focus lands on Play, never on More info because it happened to be nearer.
            Row(
                Modifier.focusProperties { enter = { play } }.focusGroup(),
                horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                PillButton(if (resumes(meta)) "Resume" else "Play", Icons.Filled.PlayArrow, primary = true, playFocus.focusRequester(play).onFocusChanged { if (it.isFocused) onFocus() }) { onPlay(meta) }
                PillButton(
                    "More info", NavigationIcons.about, primary = false,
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
private fun HeroWords(m: Meta, eyebrow: String?, compact: Boolean) {
    // Each part comes in its turn: the label, the logo, the facts, the words.
    Column(Modifier.widthIn(max = 500.dp)) {
        Box(Modifier.height(if (compact) 108.dp else 150.dp).fillMaxWidth(), contentAlignment = Alignment.BottomStart) {
            Column {
                eyebrow?.let { Box(Modifier.arrive(m.id, 0, rise = 8.dp)) { Eyebrow(it) }; Spacer(Modifier.height(12.dp)) }
                Box(Modifier.arrive(m.id, 1)) {
                    LogoOrName(m.name, m.logo ?: logoOf(m.imdb_id ?: m.id), maxHeight = if (compact) 76.dp else 104.dp, maxWidth = 380.dp, style = H.display)
                }
            }
        }
        Spacer(Modifier.height(if (compact) 12.dp else 18.dp))
        Box(Modifier.arrive(m.id, 2)) { FactsLine(factsOf(m), listedScore(m), mal = m.id.startsWith("mal:")) }
        Spacer(Modifier.height(10.dp))
        Text(
            m.description.orEmpty(), style = H.body.copy(color = H.text.copy(alpha = 0.78f), fontSize = 15.sp_(), lineHeight = 22.sp_()),
            maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.height(44.dp).arrive(m.id, 3),
        )
    }
}

/**
 * Over the rows while the focus is in them: what the focused card is. Its foot rests just above
 * the focused row's heading, however much it has to say, so the words belong to the row under
 * them instead of hanging at the top of the screen. The name follows focus immediately.
 * Logos load only once the remote rests. `brief`: one line about the
 * title instead of two, on a page whose filters share the room above.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun InfoPane(spot: Spotlight?, visible: Boolean, edge: Dp, modifier: Modifier = Modifier, brief: Boolean = false) {
    val fx = LocalFx.current
    val presence by animateFloatAsState(if (visible && spot != null) 1f else 0f, tween(fx.crossfadeMs + 140), label = "infoPresence")
    val showing by remember { androidx.compose.runtime.derivedStateOf { presence > 0f } }
    if (!showing || spot == null) return
    val line = (LocalConfiguration.current.screenHeightDp * FocusLine).dp
    Box(
        modifier.fillMaxWidth().height(line - RowHeadRoom - 20.dp).padding(start = edge, end = edge)
            .graphicsLayer { alpha = presence; translationY = (1f - presence) * 18.dp.toPx(); compositingStrategy = CompositingStrategy.ModulateAlpha },
        contentAlignment = Alignment.BottomStart,
    ) {
        Column(Modifier.widthIn(max = 560.dp)) {
            var logo by remember(spot.logo) { mutableStateOf<String?>(null) }
            if (spot.logo != null) LaunchedEffect(spot.logo) {
                kotlinx.coroutines.delay(STAGE_SETTLE_MS)
                logo = spot.logo
            }
            if (logo == null) {
                TitleName(spot.name, H.title, 72.dp, Modifier.heightIn(max = 72.dp).widthIn(max = 300.dp))
            } else androidx.compose.runtime.key(logo) {
                LogoOrName(spot.name, logo, maxHeight = 72.dp, maxWidth = 300.dp, style = H.title, showWhileLoading = true)
            }
            if (spot.facts.isNotBlank() || spot.rating != null) {
                Spacer(Modifier.height(12.dp))
                FactsLine(spot.facts, spot.rating, mal = spot.key.startsWith("mal:"))
            }
            spot.text?.let {
                Spacer(Modifier.height(6.dp))
                Text(it, style = H.body.copy(color = H.text.copy(alpha = 0.74f)), maxLines = if (brief) 1 else 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** "2025  ·  53 min  ·  Crime, Drama", then the IMDb badge and rating. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun FactsLine(facts: String, rating: String?, mal: Boolean = false) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.height(22.dp)) {
        if (facts.isNotBlank()) Text(facts, style = H.label.copy(color = H.text.copy(alpha = 0.82f), fontWeight = FontWeight.Medium), maxLines = 1)
        rating?.let { r ->
            if (facts.isNotBlank()) Spacer(Modifier.width(14.dp))
            if (mal) MalBadge() else ImdbBadge()
            Spacer(Modifier.width(6.dp))
            Text(r, style = H.label)
        }
    }
}

/** Kept for the callers that write facts from a whole meta. */
@Composable
internal fun Facts(m: Meta) = FactsLine(factsOf(m), listedScore(m), mal = m.id.startsWith("mal:"))

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun ImdbBadge() {
    Box(Modifier.background(Color(0xFFF5C518), RoundedCornerShape(4.dp)).padding(horizontal = 5.dp, vertical = 1.dp)) {
        Text("IMDb", style = H.label.copy(color = Color.Black, fontSize = 11.sp_(), fontWeight = FontWeight.ExtraBold))
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun MalBadge() {
    Box(Modifier.background(Color(0xFF2E51A2), RoundedCornerShape(4.dp)).padding(horizontal = 5.dp, vertical = 1.dp)) {
        Text("MAL", style = H.label.copy(color = Color.White, fontSize = 11.sp_(), fontWeight = FontWeight.ExtraBold))
    }
}

/**
 * A logo cut down to its own ink. The logos come centred on a wide transparent sheet, so drawn
 * as they come they sit small and inset from the margin every line under them starts at. Trimmed,
 * a logo starts on that margin and fills the room it is given. Done once as the image loads.
 */
internal class TrimMargins : coil.transform.Transformation {
    override val cacheKey = "harbor.trimMargins.v1"
    override suspend fun transform(input: android.graphics.Bitmap, size: coil.size.Size): android.graphics.Bitmap {
        val src = if (input.config == android.graphics.Bitmap.Config.HARDWARE) input.copy(android.graphics.Bitmap.Config.ARGB_8888, false) else input
        if (!src.hasAlpha()) return src
        val w = src.width; val h = src.height
        // A line at a time: the whole logo at once was up to a megabyte on this TV's small heap,
        // and set it collecting garbage as the focus moved along a row.
        val line = IntArray(w)
        var l = w; var t = h; var r = -1; var b = -1
        for (y in 0 until h) {
            src.getPixels(line, 0, w, 0, y, w, 1)
            for (x in 0 until w) if ((line[x] ushr 24) > 24) {
                if (x < l) l = x
                if (x > r) r = x
                if (y < t) t = y
                if (y > b) b = y
            }
        }
        if (r < l || b < t || (l == 0 && t == 0 && r == w - 1 && b == h - 1)) return src
        return android.graphics.Bitmap.createBitmap(src, l, t, r - l + 1, b - t + 1)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TitleName(name: String, style: TextStyle, maxHeight: Dp, modifier: Modifier) {
    // A long name takes a size whose two lines fit in the logo's height, instead of running
    // out of it over whatever sits below.
    val fitted = remember(name, style, maxHeight) {
        val most = maxHeight.value / 2.4f
        fun sp(v: Float) = androidx.compose.ui.unit.TextUnit(v, androidx.compose.ui.unit.TextUnitType.Sp)
        if (name.length > 16 && style.fontSize.isSp && style.fontSize.value > most) style.copy(fontSize = sp(most), lineHeight = sp(most * 1.12f)) else style
    }
    Text(name, style = fitted, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = modifier)
}

/**
 * A title's logo, or its name set large where it has none. The name waits a moment, so a logo on
 * its way doesn't flash the name first; either fades in.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun LogoOrName(name: String, logo: String?, maxHeight: Dp, maxWidth: Dp, style: TextStyle, pending: Boolean = false, showWhileLoading: Boolean = false) {
    val fx = LocalFx.current
    val context = LocalContext.current
    var ready by remember(logo) { mutableStateOf(false) }
    var failed by remember(logo) { mutableStateOf(logo == null) }
    var settled by remember(logo) { mutableStateOf(logo == null) }
    /** The logo's width over its height, once it is in. */
    var shape by remember(logo) { mutableStateOf<Float?>(null) }
    LaunchedEffect(logo) { if (!showWhileLoading && logo != null) { kotlinx.coroutines.delay(600); settled = true } }
    // `pending`: the title's details are still on their way and may bring a logo, so the name waits.
    val words = !pending && (if (showWhileLoading) !ready else failed && settled)
    val logoAlpha by animateFloatAsState(if (ready && !failed) 1f else 0f, tween(fx.fadeInMs * 2), label = "logo")
    val nameAlpha by animateFloatAsState(if (words) 1f else 0f, tween(fx.fadeInMs * 2), label = "name")
    Box(Modifier.heightIn(max = maxHeight).widthIn(max = maxWidth), contentAlignment = Alignment.BottomStart) {
        val showingName by remember { androidx.compose.runtime.derivedStateOf { nameAlpha > 0f } }
        if (showingName) TitleName(
            name, style, maxHeight,
            modifier = Modifier.graphicsLayer { alpha = nameAlpha; compositingStrategy = CompositingStrategy.ModulateAlpha },
        )
        if (logo != null && !failed) {
            val request = remember(logo) { coil.request.ImageRequest.Builder(context).data(logo).size(860, 320).transformations(TrimMargins()).allowHardware(true).build() }
            // As large as its room allows, in its own shape: a wide logo runs the width, a tall
            // one the height, and what sits over it (a label) rests on the logo itself.
            val w = shape?.let { minOf(maxWidth, maxHeight * it) } ?: 0.dp
            AsyncImage(
                request, name,
                Modifier.size(w, shape?.let { w / it } ?: 0.dp)
                    .graphicsLayer { alpha = logoAlpha; compositingStrategy = CompositingStrategy.ModulateAlpha },
                contentScale = ContentScale.Fit, alignment = Alignment.BottomStart,
                onSuccess = {
                    val d = it.result.drawable
                    if (d.intrinsicWidth > 0 && d.intrinsicHeight > 0) shape = d.intrinsicWidth.toFloat() / d.intrinsicHeight
                    ready = true
                },
                onError = { failed = true },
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
    // Glass until it has the focus, the primary one a little brighter: on tvOS the white button
    // is the focused one, and a white primary left nothing to say where the focus was.
    val fill = androidx.compose.animation.animateColorAsState(
        when {
            focused -> H.light
            primary -> Color.White.copy(alpha = 0.3f)
            else -> H.glass
        },
        tween(fx.liftMs), label = "pillFill",
    )
    val ink = if (focused) H.onLight else H.text
    Row(
        modifier
            .controlLift(focused, by = 0.7f)
            .roundFill(fill, 12.dp)
            .onFocusChanged { focused = it.isFocused }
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
    val widths = List(count) { i ->
        animateDpAsState(if (i == active) 34.dp else 7.dp, tween(LocalFx.current.liftMs + 120), label = "marker")
    }
    // The active marker trades width with the previous one. Keep the strip fixed during the swap.
    Box(modifier.width((34 + (count - 1) * 14).dp).height(7.dp).drawBehind {
        val corner = androidx.compose.ui.geometry.CornerRadius(size.height / 2)
        var x = 0f
        widths.forEachIndexed { i, width ->
            val w = width.value.toPx()
            val start = androidx.compose.ui.geometry.Offset(x, 0f)
            drawRoundRect(H.text, start, Size(w, size.height), corner, alpha = 0.32f)
            if (i == active) drawRoundRect(H.text, start, Size(w * progress(), size.height), corner)
            x += w + 7.dp.toPx()
        }
    })
}
