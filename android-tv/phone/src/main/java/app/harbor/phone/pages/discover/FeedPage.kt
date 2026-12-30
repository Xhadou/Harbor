package app.harbor.phone.pages.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.browse.*
import app.harbor.core.browse.RowNames
import app.harbor.core.data.*
import androidx.compose.foundation.lazy.items
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.lists.FilterButton
import app.harbor.phone.pages.lists.FilterOffer
import app.harbor.phone.pages.lists.FilterSheet
import app.harbor.phone.pages.lists.FilterState
import app.harbor.phone.pages.lists.filterParts
import app.harbor.phone.pages.lists.gridItems
import app.harbor.phone.pages.lists.settled
import app.harbor.phone.pages.lists.shown
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import app.harbor.tv.Meta

/** Movies, Shows and Anime: the big picture, then rows; narrowed, one grid. A child's Home is one as well. */
@Composable
fun FeedPage(feed: Feed) {
    val desk = LocalBrowseDesk.current
    val name = when (feed) { Feed.Movies -> tr("Movies"); Feed.Shows -> tr("Shows"); Feed.Anime -> tr("Anime"); Feed.Kids -> tr("Kids") }
    val model = remember(desk, feed) { desk.feed(feed) }
    if (model == null) { PageFrame(name) { item { WaitingPage() } }; return }
    LaunchedEffect(model) { model.start() }
    val state by model.state.collectAsState()
    LaunchedEffect(Reach.on) { if (Reach.on && (state.state != BrowsePage.State.Ready || state.missing > 0)) model.retry() }
    val look = if (feed == Feed.Kids) PageRows() else desk.pageRows(feed.name.lowercase())
    var filter by remember(feed) { mutableStateOf(FilterState()) }
    var asks by remember { mutableStateOf(false) }
    val kinds = when (feed) { Feed.Movies -> listOf("movie"); Feed.Shows -> listOf("tv"); else -> listOf("tv", "movie") }
    val offers = feed != Feed.Kids && !desk.kid && desk.browsing?.tmdb?.hasKey == true
    val applied = settled(filter)
    val narrowedKey = "narrow|$feed|$applied"
    val grid = if (!offers || applied.isClear) null else remember(desk, narrowedKey) {
        desk.grid(narrowedKey) { desk.browsing?.grid(applied.wish(kinds, anime = feed == Feed.Anime)) }
    }
    val narrowed = grid?.state?.collectAsState()?.value
    LaunchedEffect(grid) { grid?.more() }
    val waits = offers && !filter.isClear && applied != filter
    val wall = grid != null || waits
    val visit = rememberSaveable { java.util.UUID.randomUUID().toString() }
    val picks = if (feed == Feed.Anime) desk.picks?.collectAsState()?.value.orEmpty() else emptyList()
    LaunchedEffect(desk, state.state == BrowsePage.State.Ready) { if (feed == Feed.Anime && state.state == BrowsePage.State.Ready) desk.loadPicks(visit, state.hero) }
    val art = !wall && state.hero.isNotEmpty() && state.state == BrowsePage.State.Ready
    val height = heroHeight(androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp.dp)
    val going = if (feed == Feed.Movies) emptyList() else desk.continueWatching(feed)
    val across = wallAcross()
    PageFrame(
        name, art = art, until = height / 2, again = { desk.anew(feed, model) }, note = filter.words().takeIf { !filter.isClear },
        end = { if (offers) FilterButton(!filter.isClear) { asks = true } },
    ) {
        if (wall) gridItems(narrowedKey, grid.takeUnless { waits }, narrowed.takeUnless { waits }, across)
        else {
            if (art) item("hero") { HeroPager(state.hero, height) }
            if (going.isNotEmpty()) item("continue") {
                val width = CardSize.continues(LocalPageWidth.current)
                Shelf(if (feed == Feed.Shows) tr("Pick up where you left off") else tr("Continue Watching"), going, { it.source }) { _, p ->
                    ContinueCard(p, width, menu = { desk.menu(p) }) { desk.resume(p) }
                }
            }
            if (picks.isNotEmpty()) item("picks") { TitleShelf("topPicks", tr("Top Picks for You"), picks) }
            if (state.state == BrowsePage.State.Ready) rowGaps(state.rows, model::retry)
            items(shownRows(state.rows, look), { "row|" + it.key }) { row ->
                FeedShelf(row, look.renamed[row.key], model) { title -> ListPage.Row(feed, row.key, title) }
            }
            when (val s = state.state) {
                BrowsePage.State.Loading -> items(4, { "wait|$it" }) { ShelfWaiting(null) }
                is BrowsePage.State.Failed -> item("failed") { Failed(s.why.shown(), retry = model::retry) }
                BrowsePage.State.Empty -> item("empty") {
                    Nothing("film.stack", tr("Nothing to show yet"), text = if (desk.kid) null else tr("Install an addon with catalogs, or add a TMDB key in Settings."))
                }
                BrowsePage.State.Ready -> if (state.missing > 0 && !mostFailed(state.rows)) item("missing") { Missing(tr("Some rows couldn't be loaded.")) { model.retry() } }
            }
        }
    }
    if (offers) {
        // Every anime is filed under animation.
        val offer = FilterOffer(kinds, FilterOffer.genres(kinds).filter { feed != Feed.Anime || it != "Animation" }, services = desk.services)
        FilterSheet(asks, { asks = false }, filterParts(filter, offer) { filter = it }, if (filter.isClear) null else ({ filter = FilterState() }))
    }
}

/** Pulled down, a page of rows is asked for from the start; what is there stays until the new rows are in. */
internal suspend fun BrowseDesk.anew(feed: Feed?, model: FeedModel) = coroutineScope {
    if (feed == Feed.Kids) launch { reloadHome() }
    browsing?.tmdb?.forget()
    val next = loader(feed) ?: return@coroutineScope
    if (!model.renew(next)) Says.now = Said(tr("Couldn't load this page"), if (Reach.on) "wifi.exclamationmark" else "wifi.slash")
}

/** Most rows didn't come: said once for the page instead of in each one's place. */
internal fun mostFailed(rows: List<FeedModel.Row>): Boolean = rows.count { it.failed } > rows.count { it.row.items.isNotEmpty() }

internal fun androidx.compose.foundation.lazy.LazyListScope.rowGaps(rows: List<FeedModel.Row>, retry: () -> Unit) {
    if (!mostFailed(rows)) return
    item("gaps") {
        if (rows.any { it.row.items.isNotEmpty() }) Missing(tr("Some rows couldn't be loaded."), retry = retry)
        else Failed(Failure.Unreachable, retry = retry)
    }
}

/** The page's rows as the profile arranged them; one that came back empty isn't there. */
internal fun shownRows(all: List<FeedModel.Row>, look: PageRows): List<FeedModel.Row> {
    val each = !mostFailed(all)
    val rows = all.filter { it.row.items.isNotEmpty() || each && it.failed }
    if (!look.changed) return rows
    val by = rows.associateBy { it.key }
    val keys = rows.map { it.key }
    val mine = look.splitting(keys)
    return mine.ordered(keys).filter { it !in mine.hidden }.mapNotNull { by[it] }
}

/** A page's row, or in its place that it couldn't be had. [list]: the page that has it in full. */
@Composable
internal fun FeedShelf(row: FeedModel.Row, name: String?, model: FeedModel, list: (title: String) -> ListPage) {
    val way = LocalWay.current
    val title = RowNames.called(row, name ?: RowNames.title(row.row))
    if (row.failed) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            ShelfHead(title)
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Text(tr("Could not load {name}. Try again.", "name" to title), Modifier.weight(1f), Theme.inkMuted, style = Type.subheadline)
                if (row.retrying) Working() else GlassButton(tr("common.retry")) { model.retry(row.key) }
            }
        }
    } else {
        val more: (() -> Unit)? = if (row.key != "awards" && (row.row.hasMore || row.row.items.size > 6)) {
            { way.open(Page.Grid(list(title))) }
        } else null
        val goesOn: (() -> Unit)? = if (row.isTen) null else { { model.more(row.key) } }
        TitleShelf(row.key, title, row.shown, note = row.row.addon, ranked = row.isTen, more = more, goesOn = goesOn)
    }
}
