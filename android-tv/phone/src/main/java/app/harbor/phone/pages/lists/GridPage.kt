package app.harbor.phone.pages.lists

import app.harbor.tv.Meta
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.Text
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.*
import app.harbor.core.browse.RowNames
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.discover.BrowseDesk
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.phone.pages.discover.Segments
import app.harbor.phone.pages.discover.ServiceTile
import app.harbor.phone.pages.topRoom

/** All of one thing: a genre, a studio, a language, an addon's catalogue, or a row of another page in full. */
@Composable
fun GridPage(list: ListPage) {
    when (list) {
        is ListPage.Studio -> FilteredPage(list.name, TitleFilter.Studio(list.id, list.name), "movie")
        is ListPage.Network -> FilteredPage(list.name, TitleFilter.Network(list.id, list.name), "tv")
        is ListPage.Genre -> FilteredPage(Words.current.text(list.name), TitleFilter.Genre(list.id, list.name), list.kind)
        is ListPage.Filter -> QueryPage(list)
        is ListPage.Row -> RowPage(list)
        is ListPage.Catalogue -> CataloguePage(list)
        is ListPage.Home -> HomeList(list)
    }
}

/** Discover isn't one of the feeds: a row of it in full goes by this and its key. */
internal const val DISCOVER_ROW = "discover:"

/** The key one asking is kept under: the same filter chosen again asks nothing. */
internal fun gridKey(filter: TitleFilter, state: FilterState, kind: String, held: Set<String> = emptySet()) =
    "filter|$filter|$kind|$held|${state.genre}|${state.decade}|${state.sort}|${state.service}"

/** A list's titles down the page, or why there are none. */
@Composable
private fun Wall(title: String, id: String, grid: GridModel?, note: String? = null, end: @Composable RowScope.() -> Unit = {}) {
    val across = wallAcross()
    val state = grid?.state?.collectAsState()?.value
    LaunchedEffect(grid) { grid?.more() }
    PageFrame(title, note = note, end = end) { gridItems(id, grid, state, across) }
}

/** A grid's titles as a page's items, however it is got: its titles, or why there are none. */
internal fun LazyListScope.gridItems(id: String, grid: GridModel?, state: TitleGrid.Shown?, across: Int) {
    val why = state?.failure
    when {
        grid == null || state == null -> titleWall(id, emptyList(), across, going = true)
        why != null && state.items.isEmpty() -> item("failed") { Failed(why.shown()) { grid.more() } }
        state.done && state.items.isEmpty() -> item("empty") { Nothing("film.stack", tr("Nothing here yet."), text = tr("Nothing matches. Try something else.")) }
        else -> titleWall(id, state.items, across, going = !state.done, stuck = why != null && !state.loading, goesOn = grid::more)
    }
}

/**
 * Everything of a genre, a studio, a network: what stands out in it, in rows, or narrowed to one grid. Films or
 * shows a PIN holds aren't here, nor is there a switch to them.
 */
@Composable
private fun FilteredPage(name: String, filter: TitleFilter, first: String) {
    val desk = LocalBrowseDesk.current
    val held = desk.held
    val kinds = held.leaves(filter.kinds)
    var picked by rememberSaveable(filter.toString()) { mutableStateOf(first) }
    val kind = if (picked in kinds) picked else kinds.firstOrNull() ?: first
    var state by remember(filter) { mutableStateOf(FilterState()) }
    var asks by remember { mutableStateOf(false) }
    if (desk.kid) {
        PageFrame(name) { item { Nothing("film.stack", tr("Nothing here yet.")) } }
        return
    }
    val browsing = desk.browsing?.let { if ("anime" in held) it.withoutAnime else it }
    val asked = filter.asked(kind)
    val offer = FilterOffer(
        genres = if (filter is TitleFilter.Genre) emptyList() else FilterOffer.genres(listOf(kind)), years = filter !is TitleFilter.Year,
        services = desk.services,
    )
    LaunchedEffect(kind) { if (state.genre != null && state.genre !in offer.genres) state = state.copy(genre = null) }
    val applied = settled(state)
    val key = "rows|$filter|$kind|$held"
    val model = if (kinds.isEmpty()) null else remember(desk, key, browsing != null) { desk.rows(key) { browsing?.titlesBy(asked, kind) } }
    LaunchedEffect(model) { model?.start() }
    val rows = model?.state?.collectAsState()?.value
    val narrowedKey = gridKey(filter, applied, kind, held)
    val grid = if (applied.isClear || kinds.isEmpty()) null else remember(desk, narrowedKey) { desk.grid(narrowedKey) { browsing?.grid(applied.wish(listOf(kind)), asked) } }
    val shown = grid?.state?.collectAsState()?.value
    LaunchedEffect(grid) { grid?.more() }
    val waits = !state.isClear && applied != state

    // The head picture: a studio's or a network's own; with Anime held, one of the rows' own titles, as
    // whether the usual one is an anime isn't said.
    var head by remember(key) { mutableStateOf<Meta?>(null) }
    val pictured = if ("anime" in held && asked.hasFacts) rows?.rows?.firstNotNullOfOrNull { r -> r.shown.firstOrNull { it.background != null && !it.heldBy(held) } } else null
    LaunchedEffect(key, desk) {
        val b = desk.browsing
        if (b != null && "anime" !in held && kinds.isNotEmpty()) head = BrandHead.of(b.tmdb, asked, kind)?.let { h -> h.pictured?.let { Meta("tmdb:$kind:$it", kind, background = h.backdrop) } }
    }
    val art = wideArt(pictured ?: head)
    val across = wallAcross()
    PageFrame(name, art = true, until = 90.dp, end = {
        if (desk.browsing?.tmdb?.hasKey == true && kinds.isNotEmpty()) FilterButton(!state.isClear) { asks = true }
    }) {
        item("head") {
            val top = topRoom()
            Box {
                if (art != null) Box(Modifier.matchParentSize()) {
                    val under = Modifier.fillMaxWidth().wrapContentHeight(Alignment.Top, unbounded = true).height(420.dp)
                    Art(art, 420.dp, under.graphicsLayer { alpha = 0.45f })
                    Box(under.background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Theme.canvas)))
                }
                Column(Modifier.fillMaxWidth().padding(top = top, start = Theme.inset, end = Theme.inset), Arrangement.spacedBy(8.dp)) {
                    Text(name, Modifier.semantics { heading() }, style = Type.largeTitle)
                    if (!state.isClear) Text(state.words(), color = Theme.inkMuted, style = Type.subheadline)
                    Text(listLine(asked, kind, name), color = Theme.inkMuted, style = Type.subheadline)
                }
            }
        }
        if (kinds.size > 1) item("kinds") { Segments(kinds.map(::kindShown), kinds.indexOf(kind)) { picked = kinds[it] } }
        if (kinds.isEmpty()) item("none") { Nothing("film.stack", tr("Nothing here yet.")) }
        else if (grid != null || waits) gridItems(narrowedKey, grid.takeUnless { waits }, shown.takeUnless { waits }, across)
        else when (val s = rows?.state) {
            null, BrowsePage.State.Loading -> items(3, { "wait|$it" }) { ShelfWaiting(null) }
            is BrowsePage.State.Failed -> item("failed") { Failed(s.why.shown(), retry = model!!::retry) }
            BrowsePage.State.Empty -> item("empty") { Nothing("film.stack", tr("Nothing here yet.")) }
            // A film's genre has rows of shows too, and the other way round.
            BrowsePage.State.Ready -> items(rows.rows.filter { r -> r.shown.any { !it.heldBy(held) } }, { "row|" + it.key }) { r ->
                TitleShelf(r.key, RowNames.called(r, RowNames.title(r.row)), r.shown.filter { !it.heldBy(held) }, ranked = r.isTen, goesOn = if (r.isTen) null else ({ model!!.more(r.key) }))
            }
        }
    }
    FilterSheet(asks, { asks = false }, filterParts(state, offer) { state = it }, if (state.isClear) null else ({ state = FilterState() }))
}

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

@Composable
private fun RowPage(list: ListPage.Row) {
    val desk = LocalBrowseDesk.current
    RowList(remember(desk, list.feed) { desk.feed(list.feed) }, list.key, list.title)
}

/** A row in full. Its titles are the row's own, so what it has loaded is there at once. */
@Composable
private fun RowList(model: FeedModel?, rowKey: String, title: String) {
    if (model == null) { PageFrame(title) { item { WaitingPage() } }; return }
    LaunchedEffect(model) { model.start() }
    val state by model.state.collectAsState()
    val row = state.rows.firstOrNull { it.key == rowKey }?.row
    val across = wallAcross()
    PageFrame(title, note = row?.kicker?.let(RowNames::shown)) {
        if (row == null && state.state != BrowsePage.State.Loading) item("none") { Nothing("film.stack", tr("Nothing here yet.")) }
        else titleWall("row|$rowKey", row?.items.orEmpty(), across, going = row?.hasMore ?: true, goesOn = { model.more(rowKey) })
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
        if (catalogue.genres.isNotEmpty()) FilterButton(genre != null) { asks = true }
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
        list.id.startsWith(DISCOVER_ROW) -> RowList(remember(desk) { desk.discover() }, list.id.removePrefix(DISCOVER_ROW), list.title)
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
