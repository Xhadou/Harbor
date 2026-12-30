package app.harbor.phone.pages.search

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.TitleFilter
import app.harbor.core.browse.TitleWish
import app.harbor.core.browse.grid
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
import app.harbor.phone.look.wallAcross
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.phone.pages.lists.FilterButton
import app.harbor.phone.pages.lists.FilterOffer
import app.harbor.phone.pages.lists.FilterSheet
import app.harbor.phone.pages.lists.FilterState
import app.harbor.phone.pages.lists.filterParts
import app.harbor.phone.pages.lists.gridItems
import app.harbor.phone.pages.lists.settled
import app.harbor.tv.Meta
import kotlinx.coroutines.CancellationException

/** All of a cinema or of ten years, or the films and shows of each prize. */
@Composable
fun KindPage(list: KindList) {
    val desk = LocalSearchDesk.current ?: return PageFrame(list.title) { item { WaitingPage() } }
    if (list == KindList.Awards) Prizes(desk) else KindGrid(desk, list)
}

/** A cinema's list is of one language; ten years and prizes of none. */
val KindList.filter: TitleFilter? get() = when (this) {
    KindList.Bollywood -> TitleFilter.Language("hi", "Hindi")
    KindList.RegionalIndian -> TitleFilter.Language(regionalLanguages, "Regional Indian")
    else -> null
}

/** What is asked for: ten years stay the page's own, whatever else it is narrowed to. */
fun KindList.wish(s: FilterState, held: Set<Held> = emptySet()): TitleWish =
    s.wish(kinds(held)).let { if (this is KindList.Decade) it.copy(decade = from) else it }

@Composable
private fun KindGrid(desk: SearchDesk, list: KindList) {
    val browse = LocalBrowseDesk.current
    val held = desk.held
    var state by remember(list) { mutableStateOf(FilterState()) }
    var asks by remember { mutableStateOf(false) }
    val kinds = list.kinds(held)
    val offer = FilterOffer(kinds, FilterOffer.genres(kinds), years = list.filter != null, services = browse.services)
    val applied = settled(state)
    val browsing = browse.browsing?.let { if (Held.anime in held) it.withoutAnime else it }
    val key = "kind|$list|$held|$applied"
    val grid = remember(browse, key, browsing != null) { browse.grid(key) { browsing?.grid(list.wish(applied, held), list.filter) } }
    val shown = grid?.state?.collectAsState()?.value
    LaunchedEffect(grid) { grid?.more() }
    val across = wallAcross()
    PageFrame(list.title, note = state.words().takeIf { it.isNotEmpty() }, end = { if (desk.hasKey) FilterButton(!state.isClear) { asks = true } }) {
        val waits = !state.isClear && applied != state
        gridItems(key, grid.takeUnless { waits }, shown.takeUnless { waits }, across)
    }
    FilterSheet(asks, { asks = false }, filterParts(state, offer) { state = it }, if (state.isClear) null else ({ state = FilterState() }))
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
