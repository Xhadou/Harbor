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
import app.harbor.phone.pages.lists.shown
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
    PageFrame(service.name) {
        item("about") {
            Text(tr("The most-watched movies and series on {name} right now in {region}.", "name" to service.name, "region" to java.util.Locale("", region).displayCountry),
                Modifier.padding(horizontal = Theme.inset), Theme.inkMuted, style = Type.subheadline)
        }
        val shown = state?.shown
        val why = shown?.failure
        when {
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
