package app.harbor.phone.pages.lists

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.library.PeopleBand
import app.harbor.core.library.PeopleDepartment
import app.harbor.core.library.PeopleFilter
import app.harbor.core.library.PeopleManifest
import app.harbor.core.library.PeopleState
import app.harbor.core.library.RankedPerson
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PersonRef
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.Field
import app.harbor.phone.look.Fit
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bold
import app.harbor.phone.look.growsPage
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.discover.countryName
import app.harbor.phone.pages.title.LocalTitles
import app.harbor.phone.pages.title.PortraitArt

@Composable
fun PeoplePage(trade: PeopleDepartment? = null) {
    val desk = LocalTitles.current
    val way = LocalWay.current
    val scope = rememberCoroutineScope()
    val model = remember(desk) { desk.people(scope) }
    val state = model?.state?.collectAsState()?.value ?: PeopleState()
    var query by rememberSaveable { mutableStateOf("") }
    var genre by rememberSaveable { mutableStateOf<String?>(null) }
    var country by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(model) { model?.load(trade) }
    val all = state.list?.people.orEmpty()
    val filter = PeopleFilter(query, genre, country)
    val shown = filter(all)
    fun clear() { query = ""; genre = null; country = null }

    PageFrame(
        tr("Top People"), spacing = 0.dp, again = { model?.load()?.join() },
        end = {
            BarGroup {
                MenuButton({
                    val lists = if (state.sources.size > 1) state.sources.map { s -> MenuItem.Deed(s.label, on = s == state.source) { model?.pick(s) } } + MenuItem.Line else emptyList()
                    val genres = listOf(MenuItem.Deed(tr("Any genre"), on = genre == null) { genre = null }) +
                        PeopleFilter.genres.map { g -> MenuItem.Deed(Words.current.text(g), on = g == genre) { genre = g } }
                    val countries = listOf(MenuItem.Deed(tr("Any country"), on = country == null) { country = null }) +
                        state.countries.map { c -> MenuItem.Deed(countryShown(c), on = c.id == country) { country = c.id } }
                    lists + listOfNotNull(
                        MenuItem.Sub(tr("Genre"), items = genres),
                        if (state.countries.isEmpty()) null else MenuItem.Sub(tr("Country"), items = countries),
                    )
                }, tr("Filters"), Modifier.padding(13.dp)) { Symbol("line.3.horizontal.decrease") }
            }
        },
    ) {
        item("top") {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Field(query, { query = it }, tr("Search people"), Modifier.padding(horizontal = Theme.inset))
                Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).background(Theme.surface, Theme.cardShape).padding(2.dp)) {
                    PeopleDepartment.entries.forEach { d ->
                        val on = d == state.department
                        Text(
                            d.label,
                            Modifier.weight(1f).semantics { selected = on }.press { model?.pick(d) }.background(if (on) Theme.elevated else Theme.surface, Theme.cardShape).heightIn(min = 48.dp).padding(vertical = 13.dp),
                            if (on) Theme.ink else Theme.inkMuted, style = Type.footnote.semibold, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                state.source?.let { Text(it.about, Modifier.padding(horizontal = Theme.inset).padding(bottom = 6.dp), Theme.inkMuted, style = Type.footnote) }
            }
        }
        when {
            state.failed -> item("failed") { Failed(Failure.Unreachable) { model?.load() } }
            state.list == null && model != null -> items(8, { "wait$it" }) { LineWaiting() }
            shown.isEmpty() -> item("none") {
                Nothing("person.fill", tr("No people match these filters"), text = tr("Widen the department or country to see more."), action = if (filter.isEmpty) null else tr("Clear filters")) { clear() }
            }
            else -> shown.groupBy { PeopleBand.of(it.rank) }.forEach { (band, people) ->
                item("band ${band.name}") { Text(band.label, Modifier.padding(horizontal = Theme.inset).padding(top = 14.dp, bottom = 6.dp), style = Type.title3.bold) }
                items(people.size, { "person ${people[it].id}" }) { i -> Line(people[i]) { way.open(Page.Person(PersonRef(people[i].id.toLong(), people[i].name, people[i].photo)), "ranks|${people[i].id}") } }
            }
        }
    }
}

private fun countryShown(c: PeopleManifest.Country): String = countryName(c.id).takeIf { it != c.id } ?: c.name

@Composable
private fun Line(p: RankedPerson, open: () -> Unit) {
    Row(Modifier.fillMaxWidth().press(to = 0.98f, go = open).padding(horizontal = Theme.inset, vertical = 6.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Fit("${p.rank}", Type.title3.bold, Modifier.width(34.dp), if (p.rank <= 3) Theme.ink else Theme.inkMuted)
        PortraitArt(p.name, p.photo, 60.dp, Modifier.growsPage("ranks|${p.id}"))
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            val moved = (p.movement as? RankedPerson.Movement.Moved)?.by?.takeIf { it != 0 }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(p.name, Modifier.weight(1f, fill = false), style = Type.body.semibold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (moved != null) {
                    val said = if (moved > 0) tr("Up {n} spots this week", "n" to moved) else tr("Down {n} this week", "n" to -moved)
                    Symbol(if (moved > 0) "arrow.up" else "arrow.down", size = 12.dp, tint = Theme.inkMuted, label = said)
                    Text("${kotlin.math.abs(moved)}", color = Theme.inkMuted, style = Type.caption.semibold)
                }
            }
            Text(if (p.knownFor.isEmpty()) Words.current.text(p.department.one) else p.knownFor.take(3).joinToString(", ") { it.name }, color = Theme.inkMuted, style = Type.subheadline, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}
