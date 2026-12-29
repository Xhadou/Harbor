package app.harbor.phone.pages.search

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.data.Award
import app.harbor.phone.base.KindList
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.ShelfWaiting
import app.harbor.phone.look.TitleShelf
import app.harbor.phone.look.WaitingPage
import app.harbor.phone.look.titleWall
import app.harbor.phone.look.wallAcross
import app.harbor.phone.pages.PageFrame
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** All of a cinema or of ten years, or the films and shows of each prize. */
@Composable
fun KindPage(list: KindList) {
    val desk = LocalSearchDesk.current ?: return PageFrame(list.title) { item { WaitingPage() } }
    if (list == KindList.Awards) Prizes(desk) else KindGrid(desk, list)
}

/** Page after page; a page that didn't come is asked for again. */
private class Pages(private val ask: suspend (Int) -> List<Meta>) {
    var items by mutableStateOf<List<Meta>>(emptyList())
    var going by mutableStateOf(false)
    var stuck by mutableStateOf(false)
    var done by mutableStateOf(false)
    private var next = 0

    suspend fun more() {
        if (going || done) return
        going = true; stuck = false
        try {
            val found = ask(next)
            val new = found.filter { f -> items.none { it.id == f.id } }
            items = items + new
            next++
            done = new.isEmpty()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            stuck = true
        } finally {
            going = false
        }
    }
}

@Composable
private fun KindGrid(desk: SearchDesk, list: KindList) {
    val pages = remember(desk, list, desk.held) { Pages { desk.kindTitles(list, it) } }
    val scope = rememberCoroutineScope()
    androidx.compose.runtime.LaunchedEffect(pages) { pages.more() }
    val across = wallAcross()
    PageFrame(list.title, spacing = 0.dp) {
        val items = pages.items
        if (items.isEmpty() && pages.stuck) item("failed") { Failed(Failure.Unreachable) { scope.launch { pages.more() } } }
        else if (items.isEmpty() && pages.done) item("empty") { Nothing("film.stack", tr("Nothing here yet.")) }
        else titleWall("grid", items, across, going = pages.going || (items.isEmpty() && !pages.done), stuck = pages.stuck, goesOn = { scope.launch { pages.more() } })
    }
}

@Composable
private fun Prizes(desk: SearchDesk) {
    val way = LocalWay.current
    var shelves by remember(desk, desk.held) { mutableStateOf<List<Pair<Award, List<Meta>>>?>(null) }
    var failed by remember(desk, desk.held) { mutableStateOf(false) }
    var tries by remember { mutableStateOf(0) }
    androidx.compose.runtime.LaunchedEffect(desk, desk.held, tries) {
        failed = false
        try {
            shelves = desk.prizes()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failed = true
        }
    }
    PageFrame(KindList.Awards.title) {
        val all = shelves
        when {
            all == null && failed -> item("failed") { Failed(Failure.Unreachable) { tries++ } }
            all == null -> items(4, { "waiting$it" }) { ShelfWaiting(null) }
            all.isEmpty() -> item("empty") { Nothing("film.stack", tr("Nothing here yet.")) }
            else -> items(all.size, { "award ${all[it].first.type}" }) { n ->
                val (award, films) = all[n]
                TitleShelf("award-${award.type}", Words.current.text(award.name), films, more = { way.open(Page.Prize(award)) })
            }
        }
    }
}
