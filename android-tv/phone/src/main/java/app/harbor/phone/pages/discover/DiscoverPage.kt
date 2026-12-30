package app.harbor.phone.pages.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.*
import app.harbor.core.data.*
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.hasSettings
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.lists.DISCOVER_ROW
import app.harbor.phone.pages.lists.shown
import app.harbor.tv.COLLECTIONS_CATALOG
import app.harbor.tv.Meta

/** Kinds of title, the services, rows by taste, and what others chose. */
@Composable
fun DiscoverPage() {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val name = tr("nav.discover")
    val model = remember(desk) { desk.discover() }
    val extras = remember(desk) { desk.extras }
    if (model == null || extras == null || desk.kid) { PageFrame(name) { item { WaitingPage() } }; return }
    LaunchedEffect(model) { model.start(); extras.load() }
    val state by model.state.collectAsState()
    val more by extras.state.collectAsState()
    val hasKey = desk.browsing?.tmdb?.hasKey == true
    var people by remember(desk) { mutableStateOf(emptyList<PersonRef>()) }
    LaunchedEffect(desk, hasKey) { if (hasKey) people = desk.topPeople() }
    LaunchedEffect(Reach.on) { if (Reach.on && (state.state != BrowsePage.State.Ready || state.missing > 0)) model.retry() }
    val look = desk.pageRows("discover")
    val rows = model.let { state.rows.filter { r -> r.row.items.isNotEmpty() || r.failed && !mostFailed(state.rows) } }
    val loaded = state.state != BrowsePage.State.Loading
    // Rows by taste come first and between; each of the others after so many of them.
    val places = listOf(
        Triple(2, "special:awards", more.awards.isNotEmpty()), Triple(3, "special:nyt-tv", more.rows.firstOrNull()?.head?.isNotEmpty() == true),
        Triple(4, "special:canon", more.shelf.isNotEmpty()), Triple(5, "special:people", hasKey && people.isNotEmpty()),
        Triple(6, "special:studios", hasKey && more.studios.isNotEmpty()), Triple(7, "special:film-registry", more.rows.size > 1),
        Triple(8, "special:networks", hasKey && more.networks.isNotEmpty()),
    ).filter { loaded && it.third }
    val order = rows.map { it.key }.toMutableList()
    places.forEachIndexed { n, (at, id, _) -> order.add(minOf(at, rows.size) + n, id) }
    val parts = if (!look.changed) order else look.splitting(order).let { mine -> mine.ordered(order).filter { it !in mine.hidden } }

    PageFrame(name, again = { desk.anew(null, model) }) {
        item("places") { PlaceTiles() }
        if (desk.services.isNotEmpty()) item("services") {
            val width = CardSize.poster(LocalPageWidth.current) * 1.24f
            val title = tr("Your Streaming")
            Shelf(title, desk.services, { it.key }, more = { way.open(Page.Grid(ListPage.Home("services", title))) }) { _, s -> ServiceTile(s, width) }
        }
        if (state.state == BrowsePage.State.Ready) rowGaps(state.rows, model::retry)
        items(parts, { "part|$it" }) { id ->
            val renamed = look.renamed[id]
            val width = CardSize.poster(LocalPageWidth.current) * 1.32f
            when (id) {
                "special:nyt-tv" -> more.rows.firstOrNull()?.let { ListShelf(it, renamed) }
                "special:film-registry" -> more.rows.lastOrNull()?.let { ListShelf(it, renamed) }
                "special:awards" -> Shelf(renamed ?: tr("Browse by Award"), more.awards, { it.type }) { _, a -> AwardTile(a, extras.history, width) }
                "special:canon" -> Shelf(renamed ?: tr("The canon"), more.shelf, { it.id }) { _, l ->
                    val from = "canon|${l.id}"
                    NameTile(l.title, wideArt(l.head.firstOrNull()?.let { l.card(it) }), from, or = l.backdrops.firstOrNull(), note = Words.current.text(l.curator), width = width * 1.3f) { way.open(Page.Curated(l.id), from) }
                }
                "special:studios" -> BrandShelf(renamed ?: tr("Top studios"), more.studios, Brand.Kind.Studio)
                "special:networks" -> BrandShelf(renamed ?: tr("Top networks"), more.networks, Brand.Kind.Network)
                "special:people" -> Shelf(renamed ?: tr("Top People"), people, { it.number }, more = { way.open(Page.People()) }) { _, p -> DiscoverFace(p) }
                else -> rows.firstOrNull { it.key == id }?.let { row -> FeedShelf(row, renamed, model) { ListPage.Home(DISCOVER_ROW + row.key, it) } }
            }
        }
        when (val s = state.state) {
            BrowsePage.State.Loading -> items(3, { "wait|$it" }) { ShelfWaiting(null) }
            is BrowsePage.State.Failed -> item("failed") { Failed(s.why.shown(), retry = model::retry) }
            BrowsePage.State.Ready -> if (state.missing > 0 && !mostFailed(state.rows)) item("missing") { Missing(tr("Some rows couldn't be loaded.")) { model.retry() } }
            BrowsePage.State.Empty -> {}
        }
        val noKey = (state.state as? BrowsePage.State.Failed)?.why == BrowseFailure.NoKey
        if (loaded && !noKey && !hasKey) item("key") {
            Nothing("key", tr("Add a TMDB key for the full Harbor"), text = tr("It is free. Add one in Settings."), action = if (hasSettings()) tr("Open Settings") else null) { way.settings = SettingsOpening("advanced") }
        }
        item("catalogs") {
            Row(
                Modifier.padding(horizontal = Theme.inset).fillMaxWidth().press { way.open(Page.Catalogues) }.heightIn(min = 56.dp)
                    .clip(Theme.cardShape).background(Theme.surface).padding(horizontal = 18.dp),
                Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
            ) {
                Symbol("square.grid.2x2")
                Text(tr("nav.catalogs"), Modifier.weight(1f), style = Type.headline)
                Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle)
            }
        }
    }
}

@Composable
private fun PlaceTiles() {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val places = listOf<Triple<String, String, Page>>(
        Triple("movies", tr("Movies"), Page.OfFeed(Feed.Movies)), Triple("shows", tr("Shows"), Page.OfFeed(Feed.Shows)),
        Triple("anime", tr("Anime"), Page.OfFeed(Feed.Anime)), Triple("collections", tr("Collections"), Page.Collections),
    ).filter { it.first !in desk.held }
    val faces = places.map { (_, _, page) ->
        val model = (page as? Page.OfFeed)?.let { p -> remember(desk, p) { desk.feed(p.feed) } }
        LaunchedEffect(model) { model?.start() }
        model?.state?.collectAsState()?.value
    }
    // The first film series of Harbor's own choice is pictured on Collections; with Movies held there is none.
    var series by remember(desk) { mutableStateOf<String?>(null) }
    LaunchedEffect(desk, desk.held) {
        if ("movies" in desk.held) return@LaunchedEffect
        series = desk.sagaPicture(COLLECTIONS_CATALOG.first().id)
    }
    val taken = HashSet<String>()
    val art = faces.map { s ->
        val t = (s?.rows?.firstOrNull()?.row?.items ?: s?.hero).orEmpty().firstOrNull { it.background != null && it.name !in taken }
        t?.also { taken.add(it.name) }
    }
    Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
        places.indices.chunked(if (bigText) 1 else 2).forEach { line ->
            Row(horizontalArrangement = Arrangement.spacedBy(Theme.gap)) {
                line.forEach { i ->
                    val (key, title, page) = places[i]
                    NameTile(title, wideArt(art[i]) ?: series.takeIf { page == Page.Collections }, "place|$key", Modifier.weight(1f), or = art[i]?.backdrop, font = Type.title3.bold) { way.open(page, "place|$key") }
                }
            }
        }
    }
}

@Composable
private fun ListShelf(l: CuratedList, name: String?) {
    val way = LocalWay.current
    TitleShelf("list-${l.id}", name ?: l.title, l.head.map { l.card(it) }, note = Words.current.text(l.curator), more = { way.open(Page.Curated(l.id)) })
}

internal fun CuratedList.card(i: CuratedList.Item) = Meta(id = i.imdb, type = type(i), name = i.title, poster = poster(i), releaseInfo = i.year?.toString())

@Composable
internal fun ServiceTile(s: StreamingService, width: Dp) {
    val way = LocalWay.current
    val from = "service|${s.key}"
    Box(
        Modifier.width(width).heightIn(min = 80.dp).press { way.open(Page.Service(ServiceRef(s.key, s.name, s.numbers)), from) }
            .growsPage(from, Theme.card).clip(Theme.cardShape).background(Brush.verticalGradient(listOf(lerp(cssColor(s.tint), Color.Black, 0.62f), Theme.surface))).padding(10.dp),
        Alignment.Center,
    ) { ServiceMark(s, width = 118.dp) }
}

/** A prize, over a film that won it. */
@Composable
private fun AwardTile(a: Award, awards: Awards, width: Dp) {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val held = desk.held
    var film by remember(a, held) { mutableStateOf<Meta?>(null) }
    LaunchedEffect(a, held) { film = awards.summary(a).first.firstOrNull { !it.heldBy(held) } }
    val from = "award|${a.type}"
    NameTile(Words.current.text(a.name), wideArt(film), from, or = film?.backdrop, width = width) { way.open(Page.Prize(a), from) }
}

@Composable
private fun BrandShelf(title: String, brands: List<Brand>, kind: Brand.Kind) {
    val way = LocalWay.current
    val width = CardSize.poster(LocalPageWidth.current) * 1.24f
    Shelf(title, brands, { it.id }, more = { way.open(Page.Brands(kind)) }) { _, b -> BrandTile(b, kind, Modifier.width(width)) }
}

@Composable
internal fun BrandTile(b: Brand, kind: Brand.Kind, modifier: Modifier = Modifier) {
    val way = LocalWay.current
    val from = "brands|${b.id}"
    val list = if (kind == Brand.Kind.Studio) ListPage.Studio(b.number, b.name) else ListPage.Network(b.number, b.name)
    Box(
        modifier.heightIn(min = 84.dp).press { way.open(Page.Grid(list), from) }.growsPage(from, Theme.card).clip(Theme.cardShape).background(Theme.elevated).padding(horizontal = 12.dp),
        Alignment.Center,
    ) { TitleMark(b.name, b.logo, width = 104.dp, height = 40.dp, font = Type.subheadline.semibold, side = Alignment.Center) }
}

/** Someone, round, with their name under it. */
@Composable
internal fun DiscoverFace(p: PersonRef, row: String = "people") {
    val way = LocalWay.current
    val from = "$row|${p.number}"
    Column(Modifier.width(104.dp).press { way.open(Page.Person(p), from) }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Art(p.photo, 144.dp, Modifier.size(96.dp).growsPage(from, 48.dp).clip(androidx.compose.foundation.shape.CircleShape), keeps = Alignment.TopCenter,
            without = p.name.split(" ").mapNotNull { it.firstOrNull() }.take(2).joinToString(""))
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Fit(p.name, Type.caption.medium, lines = 2)
            p.note?.let { Fit(it, Type.caption2, color = Theme.inkMuted, lines = 2) }
        }
    }
}
