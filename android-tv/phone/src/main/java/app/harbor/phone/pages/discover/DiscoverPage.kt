package app.harbor.phone.pages.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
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
import app.harbor.phone.pages.LocalMe
import app.harbor.phone.pages.PageFrame
import androidx.compose.ui.semantics.semantics
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.text.style.TextOverflow
import java.text.NumberFormat
import java.util.Locale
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

    val me = LocalMe.current
    PageFrame(name, glow = me?.let { cssColor(it.profile.color) }, again = { desk.anew(null, model) }) {
        item("places") { PlaceTiles() }
        if (desk.services.isNotEmpty()) item("services") {
            val width = CardSize.poster(LocalPageWidth.current) * 1.24f
            val title = tr("Your Streaming")
            Shelf(title, desk.services, { it.key }, more = { way.open(Page.Grid(ListPage.Home("services", title))) }) { _, s -> ServiceTile(s, width) }
        }
        if (state.state == BrowsePage.State.Ready) rowGaps(state.rows, model::retry)
        items(parts, { "part|$it" }) { id ->
            val renamed = look.renamed[id]
            when (id) {
                "special:nyt-tv" -> more.rows.firstOrNull()?.let { ListShelf(it, renamed) }
                "special:film-registry" -> more.rows.lastOrNull()?.let { ListShelf(it, renamed) }
                "special:awards" -> Shelf(renamed ?: tr("Browse by Award"), more.awards, { it.type }) { _, a -> AwardCard(a, CardSize.poster(LocalPageWidth.current) * 1.24f) }
                "special:canon" -> CanonPanel(renamed ?: tr("The canon"), more.shelf)
                "special:studios" -> BrandChips(renamed ?: tr("Top studios"), more.studios, Brand.Kind.Studio)
                "special:networks" -> BrandChips(renamed ?: tr("Top networks"), more.networks, Brand.Kind.Network)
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
            Nothing("key", tr("Add a TMDB key for the full Loaf"), text = tr("It is free. Add one in Settings."), action = if (hasSettings()) tr("Open Settings") else null) { way.settings = SettingsOpening("advanced") }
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

/**
 * The doors: the columns of the top block, then Collections wide beneath. Movies stands tall with Shows and
 * Anime stacked beside it; with one of them missing the two left stand side by side.
 */
internal fun doors(places: List<String>): List<List<String>> {
    val kinds = places.filter { it != "collections" }
    val top = if (kinds.size == 3) listOf(listOf(kinds[0]), listOf(kinds[1], kinds[2])) else kinds.map { listOf(it) }
    return if ("collections" in places) top + listOf(listOf("collections")) else top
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
    // The first film series of Loaf's own choice is pictured on Collections; with Movies held there is none.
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
    val tile: @Composable (String, Dp, Modifier) -> Unit = { key, tall, modifier ->
        val i = places.indexOfFirst { it.first == key }
        val (_, title, page) = places[i]
        NameTile(title, wideArt(art[i]) ?: series.takeIf { page == Page.Collections }, "place|$key", modifier, or = art[i]?.background, height = tall, font = Type.title3.bold) { way.open(page, "place|$key") }
    }
    val all = doors(places.map { it.first })
    val top = all.filter { it != listOf("collections") }
    val stacked = top.any { it.size > 1 }
    Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
        if (bigText) places.forEach { tile(it.first, 110.dp, Modifier) }
        else {
            if (top.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(Theme.gap)) {
                top.forEach { column ->
                    Column(Modifier.weight(1f), Arrangement.spacedBy(Theme.gap)) {
                        column.forEach { tile(it, if (!stacked) 128.dp else if (column.size > 1) 96.dp else 96.dp * 2 + Theme.gap, Modifier) }
                    }
                }
            }
            if (places.any { it.first == "collections" }) tile("collections", 108.dp, Modifier)
        }
    }
}

@Composable
private fun ListShelf(l: CuratedList, name: String?) {
    val way = LocalWay.current
    val items = l.head.map { l.card(it) }
    TitleShelf("list-${l.id}", name ?: l.title, items, note = Words.current.text(l.curator), more = { way.open(Page.Curated(l.id)) }, deck = DeckSource("list-${l.id}", { items }))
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

/** A prize by its name and what it honours. */
@Composable
private fun AwardCard(a: Award, width: Dp) {
    val way = LocalWay.current
    val from = "award|${a.type}"
    val press = remember { MutableInteractionSource() }
    Column(
        Modifier.width(width).sinks(press).semantics(mergeDescendants = true) {}.holdMenu(press, items = { emptyList() }) { way.open(Page.Prize(a), from) }
            .growsPage(from, Theme.card).clip(Theme.cardShape).background(Theme.surface).border(1.dp, Theme.ink.copy(alpha = 0.1f), Theme.cardShape).heightIn(min = 132.dp).padding(14.dp),
        Arrangement.spacedBy(4.dp),
    ) {
        Symbol("trophy.fill", Modifier.padding(bottom = 6.dp), 26.dp, cssColor(a.tint))
        Text(Words.current.text(a.name), style = Type.subheadline.bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(Words.current.text(a.sub), color = Theme.inkMuted, style = Type.caption, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** The lists others keep, numbered, in one panel: the first few, and the rest on asking. */
@Composable
private fun CanonPanel(title: String, lists: List<CuratedList>) {
    val way = LocalWay.current
    var all by rememberSaveable { mutableStateOf(false) }
    val few = 5
    val numbers = NumberFormat.getIntegerInstance(Locale.forLanguageTag(Words.current.language))
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ShelfHead(title)
        Column(Modifier.padding(horizontal = Theme.inset).fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Theme.surface).animateContentSize(Motion.open.here()).padding(horizontal = 14.dp, vertical = 4.dp)) {
            (if (all) lists else lists.take(few)).forEachIndexed { n, l ->
                if (n > 0) Box(Modifier.padding(start = 40.dp).fillMaxWidth().height(0.5.dp).background(Theme.elevated))
                val from = "canon|${l.id}"
                val press = remember(l.id) { MutableInteractionSource() }
                Row(
                    Modifier.fillMaxWidth().sinks(press).semantics(mergeDescendants = true) {}.holdMenu(press, items = { emptyList() }) { way.open(Page.Curated(l.id), from) }.padding(vertical = 10.dp),
                    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
                ) {
                    Text(numbers.format(n + 1), Modifier.widthIn(min = 22.dp), Theme.inkSubtle, Type.title3.bold)
                    Art(wideArt(l.head.firstOrNull()?.let { l.card(it) }), 64.dp, Modifier.size(64.dp, 40.dp).growsPage(from, 8.dp).clip(RoundedCornerShape(8.dp)), or = l.backdrops.firstOrNull())
                    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                        Text(l.title, style = Type.subheadline.semibold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(Words.current.text(l.curator), color = Theme.inkMuted, style = Type.caption, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                    Symbol("chevron.forward", size = 18.dp, tint = Theme.inkSubtle)
                }
            }
            if (lists.size > few) {
                Box(Modifier.fillMaxWidth().height(0.5.dp).background(Theme.elevated))
                Box(Modifier.fillMaxWidth().press { all = !all }.heightIn(min = 48.dp), Alignment.Center) {
                    Text(if (all) tr("Show less") else tr("Show all"), style = Type.subheadline.semibold)
                }
            }
        }
    }
}

/** Studios or networks by their marks, six as chips; the head opens all of them. */
@Composable
private fun BrandChips(title: String, brands: List<Brand>, kind: Brand.Kind) {
    val way = LocalWay.current
    val across = if (bigText) 2 else 3
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ShelfHead(title, more = { way.open(Page.Brands(kind)) })
        Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
            brands.take(6).chunked(across).forEach { line ->
                Row(horizontalArrangement = Arrangement.spacedBy(Theme.gap)) {
                    line.forEach { BrandTile(it, kind, Modifier.weight(1f), 60.dp) }
                    repeat(across - line.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable
internal fun BrandTile(b: Brand, kind: Brand.Kind, modifier: Modifier = Modifier, height: Dp = 84.dp) {
    val way = LocalWay.current
    val from = "brands|${b.id}"
    val list = if (kind == Brand.Kind.Studio) ListPage.Studio(b.number, b.name) else ListPage.Network(b.number, b.name)
    Box(
        modifier.heightIn(min = height).press { way.open(Page.Grid(list), from) }.growsPage(from, Theme.card).clip(Theme.cardShape).background(Theme.elevated).padding(horizontal = 12.dp, vertical = 8.dp),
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
