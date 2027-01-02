package app.harbor.phone.pages.player

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.look.LazyRow
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Pictures
import app.harbor.phone.look.Text
import app.harbor.phone.player.FilmModel
import app.harbor.phone.player.PlayerPrompt
import app.harbor.phone.player.SourceError
import app.harbor.phone.player.StreamPill
import app.harbor.phone.player.clockText
import app.harbor.tv.Meta
import app.loaf.cat.CoverMoves
import app.loaf.cat.FarBackdrop
import app.loaf.cat.FilmCover
import coil.compose.AsyncImage
import kotlinx.coroutines.delay

/** The film under it feels no finger. Nothing is consumed: that would take the press from the buttons on it. */
internal fun Modifier.wall(touched: () -> Unit = {}) = pointerInput(Unit) { awaitPointerEventScope { while (true) { awaitPointerEvent(); touched() } } }

/** What stands in the film's place until it comes, and where it doesn't. */
@Composable
internal fun BoxScope.Cover(film: FilmModel, edges: Edges, there: (Boolean) -> Unit) {
    val context = LocalContext.current
    val r = film.request
    val quick = move<Float>(QUICK)
    val art = remember(r.id) { listOfNotNull(r.episode?.thumbnail, r.title.background, r.title.poster) }
    val load: suspend (String) -> android.graphics.Bitmap? = { Pictures.get(context, it, 512) }
    val waits = film.awaiting && film.failure == null
    val stuck = film.pill == StreamPill.Failed
    val slow = stuck || film.pill == StreamPill.Stalled
    val close = @Composable { Tool(Icons.Rounded.Close, tr("Close"), Modifier.padding(start = edges.side, top = edges.top), glass = true, drawn = 26.dp) { film.close() } }

    FilmCover(waits, art, load, CoverMoves(on = !Motion.reduced(context)), stuck = stuck, quiet = film.prompt != null || film.failure != null, there = there, above = { close() }) {
        AnimatedContent(
            when {
                stuck -> tr("Stream failed to load")
                slow -> tr("Stream is taking a while")
                film.gaveWay > 0 -> tr("Trying source {n}", "n" to film.gaveWay + 1)
                else -> LOAFING
            },
            Modifier.align(Alignment.TopCenter).padding(top = edges.top, start = edges.side + if (edges.upright) 56.dp else 0.dp, end = edges.side + if (edges.upright) 56.dp else 0.dp).semantics { liveRegion = LiveRegionMode.Polite },
            transitionSpec = { fadeIn(quick) togetherWith fadeOut(quick) }, contentAlignment = Alignment.TopCenter, label = "says",
        ) { Text(it, style = words(16, FontWeight.Medium), color = Color.White.copy(alpha = 0.85f), textAlign = TextAlign.Center) }
        NowPlaying(film, remember { BarsFoot() }, Modifier.align(Alignment.BottomStart).fillMaxWidth(0.5f).padding(start = edges.side, bottom = 24.dp), marked = false)
        AnimatedVisibility(slow && r.hasOthers, Modifier.align(Alignment.BottomEnd).padding(end = edges.side, bottom = 26.dp), fadeIn(quick), fadeOut(quick)) {
            WordsButton(tr("Choose another source")) { choose(film) }
        }
    }
    val bad = remember { mutableStateOf<SourceError?>(null) }.apply { film.failure?.let { value = it } }.value
    AnimatedVisibility(film.failure != null, Modifier.fillMaxSize(), fadeIn(quick), fadeOut(quick)) {
        Box(Modifier.fillMaxSize()) {
            FarBackdrop(art, load)
            Box(Modifier.fillMaxSize(), Alignment.Center) { bad?.let { Failure(film, it) } }
            close()
        }
    }
}

/** The app's own word, in every language. */
private const val LOAFING = "Loafing…"

private fun choose(film: FilmModel) { val r = film.request; film.close(); film.host.chooseSource(r) }

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Failure(film: FilmModel, bad: SourceError) = Column(
    Modifier.widthIn(max = 560.dp).verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 16.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally,
) {
    Text(bad.title, style = words(22, FontWeight.Bold), textAlign = TextAlign.Center)
    Text(bad.detail, style = words(15), color = Muted, textAlign = TextAlign.Center)
    FlowRow(Modifier.padding(top = 10.dp), Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally), Arrangement.spacedBy(10.dp)) {
        if (film.request.hasOthers) WordsButton(tr("Choose another source"), white = true) { choose(film) }
        if (bad.wantsService) WordsButton(tr("Open settings")) { film.close(); film.host.openDebridSettings() }
        else if (bad.retries || !film.request.hasOthers) WordsButton(tr("Retry"), white = !film.request.hasOthers) { film.retry() }
    }
}

/** Where to go on, and whether anybody is still there. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun BoxScope.Question(film: FilmModel) {
    val quick = move<Float>(QUICK)
    val asked = remember { mutableStateOf<PlayerPrompt?>(null) }.apply { film.prompt?.let { value = it } }.value
    AnimatedVisibility(film.prompt != null && !film.closed, Modifier.fillMaxSize(), fadeIn(quick), fadeOut(quick)) {
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.7f)).wall(), Alignment.Center) {
            Column(Modifier.widthIn(max = 560.dp).verticalScroll(rememberScrollState()).padding(24.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                val r = film.request
                Text(
                    when (asked) {
                        is PlayerPrompt.Resume -> tr("Pick up where you left off")
                        PlayerPrompt.Mobile -> tr("Your mobile data limit is reached")
                        else -> tr("Still watching?")
                    }, style = words(26, FontWeight.Bold), textAlign = TextAlign.Center)
                Text(r.episode?.let { r.title.name + " · " + numbered(it) } ?: r.title.name, style = words(16), color = Muted, textAlign = TextAlign.Center)
                FlowRow(Modifier.padding(top = 12.dp), Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally), Arrangement.spacedBy(10.dp)) {
                    when (asked) {
                        is PlayerPrompt.Resume -> {
                            WordsButton(asked.at?.let { tr("Resume from {time}", "time" to clockText(it)) } ?: tr("Resume"), white = true) { film.answer(true) }
                            WordsButton(tr("Start Over")) { film.answer(false) }
                        }
                        is PlayerPrompt.StillWatching -> {
                            var left by remember { mutableStateOf(45L) }
                            LaunchedEffect(asked) { while (true) { left = ((asked.until - System.currentTimeMillis() + 999) / 1_000).coerceAtLeast(0); delay(250) } }
                            WordsButton(tr("Keep watching"), white = true) { film.answer(true) }
                            WordsButton(tr("Stop ({n})", "n" to left)) { film.answer(false) }
                        }
                        PlayerPrompt.Mobile -> {
                            WordsButton(tr("Play anyway"), white = true) { film.answer(true) }
                            WordsButton(tr("common.cancel")) { film.answer(false) }
                        }
                        null -> {}
                    }
                }
            }
        }
    }
}

/** After a film that nothing follows: more like it, and the way back into it. */
@Composable
internal fun BoxScope.EndPage(film: FilmModel, edges: Edges) {
    val fade = move<Float>(FILM)
    AnimatedVisibility(film.atEnd && !film.closed, Modifier.fillMaxSize(), fadeIn(fade), fadeOut(fade)) {
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.78f)).wall(film::touchEnd)) {
            Column(Modifier.align(Alignment.CenterStart).fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
                Row(Modifier.padding(horizontal = edges.side), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Text(tr("More like this"), Modifier.weight(1f, fill = false), style = words(26, FontWeight.Bold))
                    film.endLeft?.let { Glass { Text(it.toString(), Modifier.padding(horizontal = 14.dp, vertical = 6.dp), style = words(16, FontWeight.SemiBold)) } }
                }
                LazyRow(contentPadding = PaddingValues(horizontal = edges.side), horizontalArrangement = Arrangement.spacedBy(14.dp)) { items(film.more) { EndCard(it) { film.open(it) } } }
                WordsButton(tr("Return to playback"), Modifier.padding(start = edges.side)) { film.touchEnd(); film.settle(0); film.run() }
            }
            Tool(Icons.Rounded.Close, tr("Close"), Modifier.padding(start = edges.side, top = edges.top), glass = true, drawn = 26.dp) { film.close() }
        }
    }
}

@Composable
private fun EndCard(m: Meta, go: () -> Unit) = Column(Modifier.width(224.dp).pressed(to = 0.97f, go = go), Arrangement.spacedBy(8.dp)) {
    AsyncImage(pictureOf(m), null, Modifier.size(224.dp, 126.dp).clip(RoundedCornerShape(14.dp)).background(Color(0.16f, 0.16f, 0.16f)), contentScale = ContentScale.Crop)
    Text(m.name, style = words(15, FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis)
}

/** A short word at the top. */
@Composable
internal fun BoxScope.Says(film: FilmModel) {
    val quick = move<Float>(QUICK)
    // Below the controls while they are up.
    val low by animateDpAsState(if (film.controlsShown && film.cameUp) 84.dp else 24.dp, move(QUICK), label = "low")
    val text = remember { mutableStateOf("") }.apply { film.toast?.let { value = it } }.value
    AnimatedVisibility(film.toast != null && !film.inWindow, Modifier.align(Alignment.TopCenter).padding(top = low), fadeIn(quick) + scaleIn(quick, 0.9f), fadeOut(quick)) {
        Glass(Modifier.widthIn(max = 460.dp).semantics { liveRegion = LiveRegionMode.Polite }, RoundedCornerShape(24.dp)) { Text(text, Modifier.padding(horizontal = 18.dp, vertical = 11.dp), style = words(15, FontWeight.Medium), textAlign = TextAlign.Center) }
    }
}
