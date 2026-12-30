package app.harbor.phone.look

import android.graphics.Bitmap
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.phone.base.Reach
import app.harbor.tv.Meta
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private class Got(val url: String, val image: Bitmap, val band: Bitmap? = null)

/**
 * A picture from the web that fills its place, over the page's grey until it is there. Decoded at the
 * size it is shown at; one that is in memory is there in the first frame.
 *
 * [side]: the longer side it is shown at. [or]: asked for where the first leads to nothing. [first]: the
 * same picture as a smaller file, shown until this one is there. [before]: another picture of the same,
 * that of the card the page grows out of. [waits]: only the smaller file is fetched for now. [keeps]: the
 * part that stays where the picture is taller or wider than its place. [without]: words in its place where
 * there is none. [melts]: its lower edge goes over into a soft band of its own colours, for a line of words.
 */
@Composable
fun Art(
    url: String?, side: Dp, modifier: Modifier = Modifier, or: String? = null, first: String? = null, before: String? = null,
    waits: Boolean = false, keeps: Alignment = Alignment.Center, without: String? = null, melts: Boolean = false,
) {
    val context = LocalContext.current
    val px = Pictures.bucket(with(LocalDensity.current) { side.toPx() })
    val own = listOfNotNull(first, url, before)
    val held = remember(url, or, px) {
        listOfNotNull(url, or).firstNotNullOfOrNull { a -> Pictures.held(context, a, px)?.let { Got(a, it, if (melts) SoftBand.cached(a) else null) } }
    }
    // What there is of it in memory at another size: a page that grows out of a card has its picture from the first frame.
    val small = remember(url, px) { if (held != null || url == null) null else own.firstNotNullOfOrNull { a -> Pictures.largest(context, a)?.let { Got(a, it) } } }
    var got by remember(url, or, px) { mutableStateOf(held) }
    var early by remember(url, px) { mutableStateOf(small) }
    var missing by remember(url) { mutableStateOf(url == null) }
    val shown = remember(url, or, px) { Animatable(if (held != null) 1f else 0f) }

    LaunchedEffect(url, or, px, waits, if (missing) Reach.returns else 0) {
        if (url == null) return@LaunchedEffect
        val ready = got
        if (ready != null) {
            if (melts && ready.band == null) got = Got(ready.url, ready.image, withContext(Dispatchers.Default) { SoftBand.of(ready.image, ready.url) })
            return@LaunchedEffect
        }
        coroutineScope {
            val quick = if (first != null && first != url && early?.url != first) launch {
                val b = Pictures.get(context, first, minOf(px, 1280)) ?: return@launch
                if (got == null) early = Got(first, b)
            } else null
            if (waits && first != null && first != url) return@coroutineScope
            for (address in listOfNotNull(url, or)) {
                val b = Pictures.get(context, address, px) ?: continue
                val band = if (melts) withContext(Dispatchers.Default) { SoftBand.of(b, address) } else null
                quick?.cancel()
                got = Got(address, b, band)
                missing = false
                launch { shown.animateTo(1f, tween(250)); early = null }
                return@coroutineScope
            }
            quick?.join()
            if (early == null) missing = true
        }
    }

    Box(modifier.background(Theme.surface).clipToBounds().clearAndSetSemantics { }, Alignment.Center) {
        early?.let { Image(remember(it) { it.image.asImageBitmap() }, null, Modifier.fillMaxSize(), keeps, ContentScale.Crop) }
        got?.let { g ->
            Box(Modifier.fillMaxSize().graphicsLayer { alpha = shown.value }) {
                Image(remember(g) { g.image.asImageBitmap() }, null, Modifier.fillMaxSize(), keeps, ContentScale.Crop)
                g.band?.let { Image(remember(it) { it.asImageBitmap() }, null, Modifier.fillMaxSize(), contentScale = ContentScale.FillBounds, filterQuality = FilterQuality.High) }
            }
        }
        if (missing && got == null && early == null && without != null) {
            Fit(without, Type.footnote.semibold, Modifier.padding(10.dp), Theme.inkMuted, lines = 5, align = TextAlign.Center)
        }
    }
}

private val shadow = Shadow(Color.Black.copy(alpha = 0.35f), androidx.compose.ui.geometry.Offset(0f, 8f), 26f)

private class Lettering(val image: ImageBitmap, val black: Boolean)

/** A title in its own lettering, or in type where it has none. Black lettering is drawn white: the page is dark. */
@Composable
fun TitleMark(
    name: String, logo: String?, modifier: Modifier = Modifier, width: Dp = 260.dp, height: Dp = 92.dp,
    font: TextStyle = Type.largeTitle, side: Alignment = Alignment.BottomCenter,
) {
    val context = LocalContext.current
    val px = Pictures.bucket(with(LocalDensity.current) { width.toPx() })
    var got by remember(name, logo) { mutableStateOf(logo?.let { l -> Pictures.knownBlack(l)?.let { black -> Pictures.held(context, l, px)?.let { Lettering(it.asImageBitmap(), black) } } }) }
    // The name is never waited for longer than a blink.
    var type by remember(name, logo) { mutableStateOf(logo == null) }
    var lost by remember(name, logo) { mutableStateOf(false) }
    LaunchedEffect(name, logo, if (lost) Reach.returns else 0) {
        if (logo == null || got != null) return@LaunchedEffect
        val late = launch { delay(150); type = true }
        val b = Pictures.get(context, logo, px)?.let { withContext(Dispatchers.Default) { Lettering(it.asImageBitmap(), Pictures.isBlack(it, logo)) } }
        late.cancel()
        if (b != null) { got = b; type = false; lost = false } else { type = true; lost = true }
    }
    // Words that stand in for the lettering may be higher than it is, where they are set large.
    Box(modifier.widthIn(max = width).then(if (got != null) Modifier.height(height) else Modifier.heightIn(min = height)).clearAndSetSemantics { contentDescription = name; heading() }, side) {
        val here = got
        AnimatedVisibility(here != null, enter = fadeIn(Motion.quick.here()), exit = fadeOut(Motion.quick.here())) {
            if (here != null) Image(here.image, null, Modifier.widthIn(max = width).height(height), side, ContentScale.Fit, colorFilter = if (here.black) ColorFilter.tint(Theme.ink) else null)
        }
        AnimatedVisibility(here == null && type, enter = fadeIn(Motion.quick.here()), exit = fadeOut(Motion.quick.here())) {
            Fit(name, font.whole(name, width).copy(shadow = shadow), lines = 3, least = 0.6f, align = TextAlign.Center, color = Theme.ink)
        }
    }
}

@Composable
fun TitleMark(title: Meta, modifier: Modifier = Modifier, logo: String? = null, width: Dp = 260.dp, height: Dp = 92.dp, font: TextStyle = Type.largeTitle, side: Alignment = Alignment.BottomCenter) =
    TitleMark(title.name, logo ?: title.logoArt, modifier, width, height, font, side)

// What a card and a page ask of a title (TitleRef on the iPhone).

val Meta.isMovie: Boolean get() = type == "movie"
private val Meta.imdb: String? get() = id.takeIf { it.startsWith("tt") }?.substringBefore(':')

/** Stremio's art service has a backdrop and a logo for every IMDb title; others carry their own. */
val Meta.backdrop: String? get() = background ?: imdb?.let { "https://images.metahub.space/background/medium/$it/img" } ?: poster
val Meta.logoArt: String? get() = logo ?: imdb?.let { "https://images.metahub.space/logo/medium/$it/img" }

private val tmdbWidth = Regex("/t/p/(w\\d+|original)/")

/** TMDB's file of a picture at another of its sizes ("w1280", "original"); any other address is as large as it comes. */
fun tmdbSize(url: String?, size: String): String? = url?.replace(tmdbWidth, "/t/p/$size/")

/** TMDB's file of a lying picture for a place `px` wide: it keeps none between 1280 and the picture as it was sent in. */
fun sharpBackdrop(url: String?, px: Float): String? = tmdbSize(url, if (px > 1280 * 1.1f) "original" else "w1280")
