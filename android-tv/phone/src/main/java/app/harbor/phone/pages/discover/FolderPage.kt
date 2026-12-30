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
import app.harbor.core.home.HomeArrangement
import app.harbor.core.home.SourceFolder
import app.harbor.core.home.grid
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.lists.shown
import app.harbor.tv.Meta

/** A folder of lists the profile brought to Home: each list a row, or one at a time as a grid; with [list], that one in full. */
@Composable
fun FolderPage(row: String, folder: String, list: String?) {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    var changed by remember { mutableStateOf(0) }
    val f = remember(desk, changed) { desk.home?.arrangement?.sources?.firstOrNull { it.id == row || it.key == row }?.folders?.firstOrNull { it.id == folder } }
    val lists = f?.sources.orEmpty().filter { it.list != SourceFolder.Kind.Unknown && (list == null || it.id == list) }
    var picked by remember { mutableStateOf<String?>(null) }
    val grids = remember(desk, folder, list, lists.size) {
        lists.mapNotNull { s ->
            desk.grid("folder|$row|$folder|${s.id}") { desk.browsing?.grid(s, desk.addons, desk.client) { desk.traktPage(it) } }?.let { s to it }
        }
    }
    LaunchedEffect(grids) { grids.forEach { it.second.more() } }
    val states = grids.map { (s, g) -> Triple(s, g, g.state.collectAsState().value) }
    fun name(s: SourceFolder.Source) = s.title ?: f?.title.orEmpty()
    val title = if (f == null) "" else if (list == null || f.sources.size == 1) f.title else lists.firstOrNull()?.let(::name) ?: f.title
    val asGrid = list != null || f?.isGrid == true
    val now = states.firstOrNull { it.first.id == picked } ?: states.firstOrNull()
    val across = wallAcross()
    PageFrame(title, end = {
        if (f != null && list == null) RoundButton(if (f.isGrid) "list.bullet" else "square.grid.2x2", if (f.isGrid) tr("Classic layout") else tr("Grid layout"), size = 48.dp) {
            desk.arrangeHome { HomeArrangement.lay(it, row.removePrefix("source-"), folder, !f.isGrid) }
            changed++
        }
    }) {
        if (f == null || lists.isEmpty()) item("none") { Nothing("folder", tr("Nothing here yet!")) }
        else if (asGrid) {
            if (list == null && lists.size > 1) item("pick") {
                MenuButton({ lists.map { s -> MenuItem.Deed(name(s), on = s.id == now?.first?.id) { picked = s.id } } }, now?.first?.let(::name), Modifier.padding(horizontal = Theme.inset).heightIn(min = 48.dp)) {
                    Row(Modifier.align(Alignment.CenterStart), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                        Text(now?.first?.let(::name).orEmpty(), style = Type.headline)
                        Symbol("chevron.up.chevron.down", size = 18.dp)
                    }
                }
            }
            if (now != null) {
                val (s, g, shown) = now
                val why = shown.failure
                if (why != null && shown.items.isEmpty()) item("failed") { Failed(why.shown()) { g.more() } }
                else if (shown.done && shown.items.isEmpty()) item("empty") { Nothing("folder", tr("Nothing here yet!")) }
                else titleWall(s.id, shown.items, across, going = !shown.done, stuck = why != null, goesOn = g::more)
            }
        } else {
            if (states.isNotEmpty() && states.all { it.third.items.isEmpty() && (it.third.done || it.third.failure != null) }) item("all") {
                val why = states.firstNotNullOfOrNull { it.third.failure }
                if (why != null) Failed(why.shown()) { states.forEach { it.second.more() } } else Nothing("folder", tr("Nothing here yet!"))
            }
            items(states, { it.first.id }) { (s, g, shown) ->
                if (shown.items.isNotEmpty()) TitleShelf(s.id, name(s), shown.items, more = { way.open(Page.Folder(row, folder, s.id)) }, goesOn = g::more)
                else if (!shown.done && shown.failure == null) ShelfWaiting(name(s))
            }
        }
    }
}
