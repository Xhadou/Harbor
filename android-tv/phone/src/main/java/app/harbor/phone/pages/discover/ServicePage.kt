package app.harbor.phone.pages.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.*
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
import app.harbor.tv.Region
import app.harbor.phone.pages.topRoom
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import app.harbor.tv.Meta

/** What a streaming service has in the profile's country: the ten most watched films and shows and the rest. */
@Composable
fun ServicePage(service: ServiceRef) {
    val desk = LocalBrowseDesk.current
    val known = StreamingService.all.firstOrNull { it.key == service.key }
    val model = remember(desk, service.key) {
        val b = desk.browsing
        val scope = desk.scope
        if (b == null || scope == null || known == null) null else ServiceModel(ServiceTitles(b.tmdb, known, ServiceCategory.all[0]), scope)
    }
    LaunchedEffect(model) { model?.more() }
    val state = model?.state?.collectAsState()?.value
    val region = desk.browsing?.options?.region.orEmpty().ifEmpty { "US" }
    var filter by remember(service.key) { mutableStateOf(FilterState()) }
    var asks by remember { mutableStateOf(false) }
    val kinds = listOf("movie", "tv")
    val applied = settled(filter)
    val narrowedKey = "narrow|${service.key}|$applied"
    val grid = if (applied.isClear || known == null) null else remember(desk, narrowedKey) {
        desk.grid(narrowedKey) { desk.browsing?.grid(applied.wish(kinds, on = known)) }
    }
    val narrowed = grid?.state?.collectAsState()?.value
    LaunchedEffect(grid) { grid?.more() }
    val waits = !filter.isClear && applied != filter
    val across = wallAcross()
    val tint = known?.let { cssColor(it.tint) } ?: Theme.canvas
    PageFrame(service.name, art = true, until = 70.dp, end = { if (known != null) FilterButton(!filter.isClear) { asks = true } }) {
        item("mark") {
            val top = topRoom()
            // The service's own colour, faint, from above its name.
            Column(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(tint.copy(alpha = 0.34f), Color.Transparent))).padding(top = top, start = Theme.inset, end = Theme.inset)) {
                Box(Modifier.heightIn(min = 60.dp).semantics { heading() }, Alignment.CenterStart) {
                    if (known != null) ServiceMark(known, width = 240.dp, height = 44.dp, side = Alignment.CenterStart)
                    else Text(service.name, style = Type.largeTitle)
                }
                if (!filter.isClear) Text(filter.words(), color = Theme.inkMuted, style = Type.subheadline)
            }
        }
        if (grid != null || waits) gridItems(narrowedKey, grid.takeUnless { waits }, narrowed.takeUnless { waits }, across)
        else item("about") {
            Text(tr("The most-watched movies and series on {name} right now in {region}.", "name" to service.name, "region" to Region.name(region, Words.current.language)),
                Modifier.padding(horizontal = Theme.inset), Theme.inkMuted, style = Type.subheadline)
        }
        val shown = state?.shown
        val why = shown?.failure
        if (grid == null && !waits) when {
            state == null || state.loading -> items(3, { "wait|$it" }) { ShelfWaiting(null) }
            why != null && shown!!.together.isEmpty() -> item("failed") { Failed(why.shown()) { model?.more() } }
            shown!!.done && shown.together.isEmpty() -> item("empty") { Nothing("film.stack", tr("Nothing here yet.")) }
            else -> {
                item("films") {
                    TenAndMore("films", shown!!.films, tr("Top 10 Movies on {name}", "name" to service.name), tr("Movies on {name}", "name" to service.name), tr("More Movies")) { model?.more(shows = false) }
                }
                item("shows") {
                    TenAndMore("shows", shown!!.shows, tr("Top 10 Series on {name}", "name" to service.name), tr("Series on {name}", "name" to service.name), tr("More Series")) { model?.more(films = false) }
                }
            }
        }
    }
    FilterSheet(asks, { asks = false }, filterParts(filter, FilterOffer(kinds, FilterOffer.genres(kinds))) { filter = it }, if (filter.isClear) null else ({ filter = FilterState() }))
}

/** Fewer than ten are one row without places. */
@Composable
private fun TenAndMore(id: String, list: List<Meta>, ten: String, few: String, more: String, goesOn: () -> Unit) {
    if (list.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(Theme.rows)) {
        if (list.size < 10) TitleShelf("$id|few", few, list, goesOn = goesOn)
        else {
            TitleShelf("$id|ten", ten, list.take(10), ranked = true)
            if (list.size > 10) TitleShelf("$id|more", more, list.drop(10), goesOn = goesOn)
        }
    }
}
