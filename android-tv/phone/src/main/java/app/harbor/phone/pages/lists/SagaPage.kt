package app.harbor.phone.pages.lists

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.clearAndSetSemantics
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.PosterArt
import app.harbor.phone.look.bigText
import app.harbor.phone.look.growsPage
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.pictured
import app.harbor.phone.look.sinks
import app.harbor.phone.look.titleMenu
import app.harbor.phone.look.waits
import app.harbor.phone.look.wideArt
import app.harbor.phone.look.bold
import app.harbor.phone.look.medium
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.SagaRef
import app.harbor.phone.look.Banner
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.pages.BarAct
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.title.LocalTitles
import app.harbor.phone.pages.title.StoryPart
import app.harbor.phone.pages.title.TitleLine
import app.harbor.tv.Meta
import app.harbor.tv.TmdbCollection
import kotlinx.coroutines.CancellationException

/** A film series: its films in their order, and the next one not yet seen under the name. */
@Composable
fun SagaPage(saga: SagaRef) {
    val desk = LocalTitles.current
    val cards = LocalCardDesk.current
    val way = LocalWay.current
    var asked by remember(saga.key) { mutableStateOf(0) }
    var found by remember(saga.key) { mutableStateOf<TmdbCollection?>(null) }
    var done by remember(saga.key) { mutableStateOf(false) }
    var failed by remember(saga.key) { mutableStateOf(false) }
    if (desk.holdsFilms) return PageFrame(saga.name) { item("locked") { Nothing("lock", tr("Locked by this profile's PIN")) } }
    LaunchedEffect(saga.key, asked) {
        failed = false
        found = try {
            desk.saga(saga.id, saga.name)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failed = true
            null
        }
        done = true
    }
    val films = found?.parts.orEmpty()
    val width = LocalPageWidth.current
    val tall = min(480.dp, width * 1.05f)

    PageFrame(
        saga.name, art = true, until = tall - 210.dp, spacing = 22.dp,
        end = { if (!desk.kid && films.isNotEmpty() && !desk.hasCollection(saga.name)) BarGroup { BarAct("plus", tr("Add to my collections")) { desk.keepCollection(saga.name, films) } } },
    ) {
        item("head") {
            val usual = saga.backdrop ?: found?.backdrop
            val art = wideArt(saga.copy(id = saga.id.takeIf { it > 0 } ?: found?.id ?: 0L).pictured()) ?: usual
            // The first there was, that of the tile it was opened from: a better one that comes later would be a jump.
            var first by remember(saga.key) { mutableStateOf<String?>(null) }
            if (first == null) first = art
            Banner(first, tall, or = usual) {
                Column(Modifier.align(Alignment.BottomCenter).padding(horizontal = Theme.inset).widthIn(max = 520.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                    Text(saga.name, Modifier.semantics { heading() }, style = Type.largeTitle.bold, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    val count = films.size.takeIf { it > 0 } ?: saga.count
                    Text(count?.let { tr("{count} films", "count" to it) }.orEmpty(), color = Color.White.copy(alpha = 0.72f), style = Type.subheadline.medium)
                    (films.firstOrNull { !cards.isWatched(it) } ?: films.firstOrNull())?.let { next ->
                        MainButton(tr("Play {name}", "name" to next.name), Modifier.padding(top = 4.dp), symbol = "play.fill", wide = false) { cards.play(next) }
                    }
                }
            }
        }
        found?.overview?.takeIf { it.isNotBlank() }?.let { o -> item("story") { StoryPart(o) } }
        when {
            failed -> item("failed") { Nothing("wifi.exclamationmark", tr("Couldn't load this page"), action = tr("Try again")) { asked++ } }
            !done -> items(4, { "wait$it" }) { FilmWaiting() }
            films.isEmpty() -> item("none") { Nothing("rectangle.stack", tr("Nothing here yet."), action = tr("Collections")) { way.open(Page.Collections) } }
            else -> items(films.size, { "film ${films[it].id}" }) { i -> FilmLine(films[i], "saga ${saga.key}") }
        }
    }
}

/** One of its films, with what it is about. */
@Composable
private fun FilmLine(film: Meta, row: String) {
    val desk = LocalCardDesk.current
    val way = LocalWay.current
    val from = "$row|${film.id}"
    val press = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth().sinks(press).holdMenu(press, items = { titleMenu(film, desk) }) { way.open(film, from) }.padding(horizontal = Theme.inset),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
    ) {
        PosterArt(film, 135.dp, Modifier.size(90.dp, 135.dp).growsPage(from).clip(Theme.posterShape))
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(film.name, style = Type.headline)
            val line = TitleLine.joined(film.releaseInfo, if (desk.isWatched(film)) tr("Watched") else null)
            if (line.isNotEmpty()) Text(line, color = Theme.inkMuted, style = Type.subheadline)
            film.description?.takeIf { it.isNotBlank() && !bigText }?.let { Text(it, color = Theme.inkMuted, style = Type.footnote, maxLines = 3, overflow = TextOverflow.Ellipsis) }
        }
    }
}

@Composable
private fun FilmWaiting() = Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).waits().clearAndSetSemantics { }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
    Box(Modifier.size(90.dp, 135.dp).background(Theme.surface, Theme.posterShape))
    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) { for (w in listOf(170.dp, 60.dp, 210.dp)) Box(Modifier.size(w, 12.dp).background(Theme.surface, RoundedCornerShape(4.dp))) }
}
