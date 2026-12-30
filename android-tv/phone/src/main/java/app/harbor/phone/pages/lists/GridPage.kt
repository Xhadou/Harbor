package app.harbor.phone.pages.lists

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.*
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.discover.BrowseDesk
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.phone.pages.discover.ServiceTile

/** All of one thing: a genre, a studio, a language, an addon's catalogue, or a row of another page in full. */
@Composable
fun GridPage(list: ListPage) {
    when (list) {
        is ListPage.Studio -> FilteredPage(list.name, TitleFilter.Studio(list.id, list.name), listOf("movie", "tv"), "movie")
        is ListPage.Network -> FilteredPage(list.name, TitleFilter.Network(list.id, list.name), listOf("tv"), "tv")
        is ListPage.Genre -> FilteredPage(Words.current.text(list.name), TitleFilter.Genre(list.id, list.name), listOf(list.kind), list.kind)
        is ListPage.Filter -> QueryPage(list)
        is ListPage.Row -> RowPage(list)
        is ListPage.Catalogue -> CataloguePage(list)
        is ListPage.Home -> HomeList(list)
    }
}

/** A list's titles down the page, or why there are none. */
@Composable
private fun Wall(title: String, id: String, grid: GridModel?, note: String? = null, end: @Composable RowScope.() -> Unit = {}) {
    val across = wallAcross()
    val state = grid?.state?.collectAsState()?.value
    LaunchedEffect(grid) { grid?.more() }
    PageFrame(title, note = note, end = end) {
        val why = state?.failure
        when {
            state == null -> titleWall(id, emptyList(), across, going = true)
            why != null && state.items.isEmpty() -> item("failed") { Failed(why.shown()) { grid.more() } }
            state.done && state.items.isEmpty() -> item("empty") { Nothing("film.stack", tr("Nothing here yet."), text = tr("Nothing matches. Try something else.")) }
            else -> titleWall(id, state.items, across, going = !state.done, stuck = why != null && !state.loading, goesOn = grid::more)
        }
    }
}

/** The key one asking is kept under: the same filter chosen again asks nothing. */
internal fun gridKey(filter: TitleFilter, state: FilterState, kind: String) = "filter|$filter|$kind|${state.genre}|${state.decade}|${state.sort}"

internal fun BrowseDesk.filtered(filter: TitleFilter, state: FilterState, kind: String): GridModel? = grid(gridKey(filter, state, kind)) {
    // A child's profile gets none of TMDB's whole lists.
    val b = browsing?.takeUnless { it.isKid } ?: return@grid null
    // Shows have genres of their own, by other numbers.
    val asked = if (filter is TitleFilter.Genre) ((if (kind == "movie") Genres.movieId(filter.name) else Genres.tvId(filter.name))?.let { TitleFilter.Genre(it, filter.name) } ?: filter) else filter
    val genre = state.genre?.let { if (kind == "movie") Genres.movieId(it) else Genres.tvId(it) }
    titleGrid(asked, kind, b.tmdb, b.cinemeta, state.sort, genre, state.decade, b::shown)
}

@Composable
private fun FilteredPage(name: String, filter: TitleFilter, kinds: List<String>, first: String) {
    val desk = LocalBrowseDesk.current
    var state by remember { mutableStateOf(FilterState(kind = first)) }
    var asks by remember { mutableStateOf(false) }
    val kind = state.kind ?: first
    val grid = remember(desk, filter, state) { desk.filtered(filter, state, kind) }
    if (desk.kid) {
        PageFrame(name) { item { Nothing("film.stack", tr("Nothing here yet.")) } }
        return
    }
    val filters = desk.browsing?.tmdb?.hasKey == true
    Wall(name, gridKey(filter, state, kind), grid, end = { if (filters) FilterButton { asks = true } })
    FilterSheet(asks, { asks = false }, filterParts(state, kinds, filter !is TitleFilter.Genre, true) { state = it },
        if (state == FilterState(kind = first)) null else ({ state = FilterState(kind = first) }))
}

@Composable
private fun FilterButton(go: () -> Unit) = RoundButton("line.3.horizontal.decrease", tr("Filter"), size = 48.dp, go = go)

/** Any other of TMDB's questions, as a Discover rule asks it. */
@Composable
private fun QueryPage(list: ListPage.Filter) {
    val desk = LocalBrowseDesk.current
    val key = "query|${list.kind}|${list.query}"
    val grid = remember(desk, key) {
        desk.grid(key) {
            val b = desk.browsing?.takeUnless { it.isKid } ?: return@grid null
            TitleGrid { page, _ -> b.shown(b.tmdb.discover(list.kind, list.query, page).cards()) }
        }
    }
    Wall(list.name, key, grid)
}

/** A row in full. Its titles are the row's own, so what it has loaded is there at once. */
@Composable
private fun RowPage(list: ListPage.Row) {
    val desk = LocalBrowseDesk.current
    val model = remember(desk, list.feed) { desk.feed(list.feed) }
    if (model == null) { PageFrame(list.title) { item { WaitingPage() } }; return }
    LaunchedEffect(model) { model.start() }
    val state by model.state.collectAsState()
    val row = state.rows.firstOrNull { it.key == list.key }?.row
    val across = wallAcross()
    PageFrame(list.title, note = row?.kicker) {
        if (row == null && state.state != BrowsePage.State.Loading) item("none") { Nothing("film.stack", tr("Nothing here yet.")) }
        else titleWall("row|${list.key}", row?.items.orEmpty(), across, going = row?.hasMore ?: true, goesOn = { model.more(list.key) })
    }
}

/** An addon's catalogue, all of it or a genre of it. */
@Composable
private fun CataloguePage(list: ListPage.Catalogue) {
    val desk = LocalBrowseDesk.current
    val catalogue = remember(desk, list) { AddonCatalogue.of(desk.addons).firstOrNull { it.base == list.base && it.type == list.type && it.catalogId == list.id } }
    var genre by remember { mutableStateOf(list.genre) }
    var asks by remember { mutableStateOf(false) }
    val key = "catalogue|${list.base}|${list.type}|${list.id}|$genre"
    val grid = remember(desk, key, catalogue) {
        val c = catalogue ?: return@remember null
        desk.grid(key) { desk.browsing?.let { b -> c.grid(desk.client, genre) { b.allowed(b.shown(it)) } } }
    }
    if (catalogue == null) { PageFrame(list.name) { item { Nothing("film.stack", tr("Nothing here yet.")) } }; return }
    Wall(catalogue.name, key, grid, note = genre?.let { Words.current.text(it) } ?: catalogue.addon, end = {
        if (catalogue.genres.isNotEmpty()) FilterButton { asks = true }
    })
    FilterSheet(asks, { asks = false }, listOf(FilterPart(tr("Genre"), tr("Any genre"), catalogue.genres.map { it to Words.current.text(it) }, genre) { genre = it }),
        if (genre == null) null else ({ genre = null }))
}

/** One of Home's rows, or what its own headings lead to. */
@Composable
private fun HomeList(list: ListPage.Home) {
    val desk = LocalBrowseDesk.current
    val wide = LocalPageWidth.current - Theme.inset * 2
    when {
        list.id == "services" -> {
            val across = wallAcross() - 1
            val each = (wide - Theme.gap * (across - 1)) / across
            PageFrame(list.title, spacing = Theme.gap) {
                items(desk.services.chunked(across), { it.first().key }) { line ->
                    Row(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) { line.forEach { ServiceTile(it, each) } }
                }
            }
        }
        list.id == "new-episodes" || list.id.startsWith("continue-") -> {
            val items = if (list.id == "new-episodes") desk.newEpisodes() else desk.continueWatching()
            PageFrame(list.title, spacing = 16.dp) {
                if (items.isEmpty()) item("none") { Nothing("play.circle", tr("Nothing here yet."), text = tr("Nothing in progress yet. Press Play on something.")) }
                items(items, { it.source }) { p -> ContinueCard(p, wide, Modifier.padding(horizontal = Theme.inset), menu = { desk.menu(p) }) { desk.resume(p) } }
            }
        }
        else -> {
            val key = "home|${list.id}"
            val grid = remember(desk, list.id) { desk.grid(key) { desk.home?.grid(list.id) } }
            if (grid != null) Wall(list.title, key, grid)
            else {
                val items = desk.home?.state?.value?.content?.rows?.firstOrNull { it.id == list.id }?.items.orEmpty()
                val across = wallAcross()
                PageFrame(list.title) {
                    if (items.isEmpty()) item("none") { Nothing("film.stack", tr("Nothing here yet.")) } else titleWall(key, items, across)
                }
            }
        }
    }
}
