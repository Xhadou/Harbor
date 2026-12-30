package app.harbor.phone.pages.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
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
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.hasSettings
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.lists.FilterButton
import app.harbor.phone.pages.lists.FilterPart
import app.harbor.phone.pages.lists.FilterSheet
import app.harbor.phone.pages.lists.shown
import app.harbor.tv.Meta

/** Everything the installed addons can be browsed by, a row for each catalogue: the pinned ones, then each addon's. */
@Composable
fun CataloguesPage() {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val kept = desk.catalogues
    var filter by remember { mutableStateOf(CatalogueList.Filter()) }
    var changed by remember { mutableStateOf(0) }
    var asks by remember { mutableStateOf(false) }
    var arranges by remember { mutableStateOf(false) }
    val list = remember(desk, filter, changed, desk.addons) { kept?.list(desk.addons, filter) }
    val all = list?.all.orEmpty()
    PageFrame(tr("nav.catalogs"), end = {
        if (all.isNotEmpty()) {
            RoundButton("slider.horizontal.3", tr("Customize"), size = 48.dp) { arranges = true }
            FilterButton(filter.type != null || filter.addon != null) { asks = true }
        }
    }) {
        if (all.isNotEmpty()) item("search") { SearchLine(filter.query, tr("Search catalogs")) { filter = filter.copy(query = it) } }
        if (all.isEmpty()) item("none") {
            Nothing("square.grid.2x2", tr("Nothing to show yet"), text = tr("Install an addon with catalogs, or add a TMDB key in Settings."), action = if (hasSettings()) tr("nav.addons") else null) { way.settings = SettingsOpening("addons") }
        } else {
            val shown = list!!.pinned + list.shown.flatMap { it.catalogues }
            if (shown.isEmpty()) item("nomatch") { Nothing("magnifyingglass", tr("Nothing here yet."), text = tr("Nothing matches. Try something else.")) }
            else items(shown, { it.key }) { CatalogueShelf(it) }
        }
    }
    if (list != null) FilterSheet(asks, { asks = false }, listOf(
        FilterPart(tr("Type"), tr("All"), list.types.map { it to typeName(it) }, filter.type) { filter = filter.copy(type = it) },
        FilterPart(tr("Addon"), tr("All"), list.addons.map { it.name to it.name }, filter.addon) { filter = filter.copy(addon = it) },
    ), if (filter.type == null && filter.addon == null) null else ({ filter = filter.copy(type = null, addon = null) }))
    HarborSheet(arranges, { arranges = false }, Detents.Large) {
        SheetHead(tr("Customize"), { arranges = false }) { WordButton(tr("Done"), strong = true) { arranges = false } }
        if (kept != null && list != null) LazyColumn(Modifier.fillMaxWidth()) {
            fun line(c: AddonCatalogue) = item(c.key) {
                val pinned = list.pinned.any { it.key == c.key }
                val hidden = kept.isHidden(c)
                Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).heightIn(min = 56.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(c.name, color = if (hidden) Theme.inkSubtle else Theme.ink)
                        Text("${c.addon} · ${typeName(c.type)}", color = Theme.inkMuted, style = Type.footnote)
                    }
                    if (hidden) Symbol("eye.slash", tint = Theme.inkSubtle, label = tr("Hidden"))
                    MenuButton({
                        val on = kept.pins.sections(c.key)
                        buildList {
                            add(MenuItem.Deed(if (pinned) tr("Unpin") else tr("Pin to top"), "pin") { kept.pin(c); changed++ })
                            if (pinned) {
                                add(MenuItem.Deed(tr("Move up"), "arrow.up") { kept.move(c, -1, list.pinned); changed++ })
                                add(MenuItem.Deed(tr("Move down"), "arrow.down") { kept.move(c, 1, list.pinned); changed++ })
                            }
                            add(MenuItem.Deed(if (hidden) tr("Show this catalog") else tr("Hide this catalog"), if (hidden) "eye" else "eye.slash") { kept.hide(c); changed++ })
                            add(MenuItem.Sub(tr("Show in"), "plus", PinnedCatalogues.Section.entries.map { s ->
                                val words = when (s) { PinnedCatalogues.Section.HOME -> tr("Home"); PinnedCatalogues.Section.MOVIES -> tr("Movies"); PinnedCatalogues.Section.SHOWS -> tr("Shows"); PinnedCatalogues.Section.ANIME -> tr("Anime") }
                                MenuItem.Deed(words, on = s in on) {
                                    if (!kept.toggle(c, s)) Says.say(tr("You can add up to {count} catalogs. Remove one first.", "count" to PinnedCatalogues.MOST), "exclamationmark.triangle")
                                    changed++
                                }
                            }))
                        }
                    }, "${tr("More")}: ${c.name}", Modifier.size(48.dp)) { Symbol("ellipsis", Modifier.align(Alignment.Center)) }
                }
            }
            if (list.pinned.isNotEmpty()) {
                item("pinned") { ShelfHead(tr("Pinned to top")) }
                list.pinned.forEach { line(it) }
            }
            list.rest.forEach { s ->
                item("src|${s.name}") { ShelfHead(s.name) }
                s.catalogues.forEach { line(it) }
            }
        }
    }
}

private fun typeName(type: String) = when (type) {
    "movie" -> tr("Movies"); "series" -> tr("Shows"); "anime" -> tr("Anime")
    else -> type.replaceFirstChar { it.uppercase() }
}

/** One catalogue's first titles, asked for when its row comes near. */
@Composable
private fun CatalogueShelf(c: AddonCatalogue) {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val grid = remember(desk, c.key) { desk.grid("catalogue|${c.key}") { c.grid(desk.client) { desk.browsing?.allowed(it) ?: emptyList() } } }
    LaunchedEffect(grid) { if (grid?.state?.value?.items?.isEmpty() == true) grid.more() }
    val shown = grid?.state?.collectAsState()?.value
    if (grid != null && shown != null && shown.items.isNotEmpty()) {
        TitleShelf(c.key, c.name, shown.items, note = "${c.addon} · ${typeName(c.type)}",
            more = { way.open(Page.Grid(ListPage.Catalogue(c.base, c.type, c.catalogId, c.name))) }, goesOn = grid::more)
    } else if (grid != null && shown != null && (shown.done || shown.failure != null)) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            ShelfHead(c.name, note = c.addon)
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Text(if (shown.failure == null) tr("Nothing here yet.") else tr("Could not load {name}. Try again.", "name" to c.name), Modifier.weight(1f), Theme.inkMuted, style = Type.subheadline)
                if (shown.failure != null) GlassButton(tr("common.retry")) { grid.more() }
            }
        }
    } else ShelfWaiting(c.name)
}
