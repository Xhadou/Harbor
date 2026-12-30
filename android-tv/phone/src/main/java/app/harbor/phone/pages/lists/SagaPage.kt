package app.harbor.phone.pages.lists

import app.harbor.phone.look.pictured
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.PosterArt
import app.harbor.phone.look.Theme
import app.harbor.phone.look.TitleRow
import app.harbor.phone.look.Type
import app.harbor.phone.pages.BarAct
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.title.LocalTitles
import app.harbor.phone.pages.title.StoryPart
import app.harbor.tv.TmdbCollection
import kotlinx.coroutines.CancellationException

/** A film series: its films in their order, and the next one not yet seen under the name. */
@Composable
fun SagaPage(saga: SagaRef) {
    val desk = LocalTitles.current
    val cards = LocalCardDesk.current
    var asked by remember(saga.id) { mutableStateOf(0) }
    var found by remember(saga.id) { mutableStateOf<TmdbCollection?>(null) }
    var done by remember(saga.id) { mutableStateOf(false) }
    var failed by remember(saga.id) { mutableStateOf(false) }
    if (desk.holdsFilms) return PageFrame(saga.name) { item("locked") { Nothing("lock", tr("Locked by this profile's PIN")) } }
    LaunchedEffect(saga.id, asked) {
        failed = false
        found = try {
            desk.saga(saga.id)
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
        saga.name, art = true, until = tall - 210.dp, spacing = 16.dp,
        end = { if (!desk.kid && films.isNotEmpty() && !desk.hasCollection(saga.name)) BarGroup { BarAct("plus", tr("Add to my collections")) { desk.keepCollection(saga.name, films) } } },
    ) {
        item("head") {
            val usual = saga.backdrop ?: found?.backdrop
            Banner(wideArt(saga.pictured()) ?: usual, tall, or = usual) {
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
            !done -> items(4, { "wait$it" }) { LineWaiting() }
            films.isEmpty() -> item("none") { Nothing("rectangle.stack", tr("Nothing here yet.")) }
            else -> items(films.size, { "film ${films[it].id}" }) { i -> TitleRow(films[i], "saga ${saga.id}") }
        }
    }
}
