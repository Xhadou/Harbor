package app.harbor.phone.pages.lists

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.Genres
import app.harbor.core.browse.StreamingService
import app.harbor.core.browse.TitleSort
import app.harbor.core.browse.TitleWish
import app.harbor.phone.look.*
import java.util.Calendar
import kotlinx.coroutines.delay

/** Ten years, in no language. */
fun decadeShown(first: Int): String = "$first–${first + 9}"

/** What a list is narrowed to; null is "any". `kind` is "movie" or "tv", `genre` its English name. */
data class FilterState(
    val kind: String? = null, val genre: String? = null, val decade: Int? = null, val sort: TitleSort = TitleSort.POPULAR,
    /** A streaming service's key. */
    val service: String? = null,
) {
    val isClear: Boolean get() = this == FilterState()

    fun wish(kinds: List<String>, on: StreamingService? = null, anime: Boolean = false) = TitleWish(
        kind?.let { listOf(it) } ?: kinds, genre, decade, on ?: StreamingService.all.firstOrNull { it.key == service }, sort, anime,
    )

    /** "Comedy · 1990–1999 · Netflix": what a narrowed page says of itself. */
    fun words(): String = listOfNotNull(
        kind?.let(::kindShown), genre?.let { Words.current.text(it) }, decade?.let(::decadeShown),
        StreamingService.all.firstOrNull { it.key == service }?.name, sort.takeIf { it != TitleSort.POPULAR }?.let { Words.current.text(it.label) },
    ).joinToString(" · ")
}

/** One line of a filter: what can be chosen, and what is. [none]: what it says while nothing is. */
class FilterPart(val title: String, val none: String?, val choices: List<Pair<String, String>>, val chosen: String?, val choose: (String?) -> Unit)

fun kindShown(kind: String): String = if (kind == "movie") tr("Movies") else tr("Shows")

/** What a page's list can be narrowed by. [kinds]: films and shows, where a list has both. */
data class FilterOffer(val kinds: List<String> = emptyList(), val genres: List<String> = emptyList(), val years: Boolean = true, val services: List<StreamingService> = emptyList()) {
    companion object {
        /** Films' genres; shows, which have fewer, are found by those too. */
        fun genres(kinds: List<String>): List<String> = (if ("movie" in kinds) Genres.movie else Genres.tv).map { it.name }
    }
}

fun filterParts(state: FilterState, offer: FilterOffer, change: (FilterState) -> Unit): List<FilterPart> = buildList {
    if (offer.kinds.size > 1) add(FilterPart(tr("Type"), tr("All"), offer.kinds.map { it to kindShown(it) }, state.kind) { change(state.copy(kind = it)) })
    if (offer.genres.isNotEmpty()) add(FilterPart(tr("Genre"), tr("Any genre"), offer.genres.map { it to Words.current.text(it) }, state.genre) { change(state.copy(genre = it)) })
    if (offer.years) {
        val now = Calendar.getInstance().get(Calendar.YEAR) / 10 * 10
        add(FilterPart(tr("Year"), tr("Any year"), (now downTo 1920 step 10).map { "$it" to decadeShown(it) }, state.decade?.toString()) { change(state.copy(decade = it?.toInt())) })
    }
    if (offer.services.isNotEmpty()) add(FilterPart(tr("Service"), tr("Any service"), offer.services.map { it.key to it.name }, state.service) { change(state.copy(service = it)) })
    add(FilterPart(tr("Sort"), null, TitleSort.entries.map { it.name to Words.current.text(it.label) }, state.sort.name) { change(state.copy(sort = TitleSort.valueOf(it!!))) })
}

/** [state] once it has stood for a moment: changed twice in a hurry, a page asks once, for the last. Cleared, at once. */
@Composable
fun settled(state: FilterState, clear: FilterState = FilterState()): FilterState {
    var applied by remember { mutableStateOf(state) }
    LaunchedEffect(state) { if (state != clear) delay(350); applied = state }
    return if (state == clear) state else applied
}

/** The button that opens a page's filter: filled while the page is narrowed. */
@Composable
fun FilterButton(on: Boolean = false, go: () -> Unit) {
    if (!on) return RoundButton("line.3.horizontal.decrease", tr("Filter"), size = 48.dp, go = go)
    Box(Modifier.press(to = 0.92f, go = go).size(48.dp).background(Color.White, pill).semantics { contentDescription = tr("Filter"); selected = true }, Alignment.Center) {
        Symbol("line.3.horizontal.decrease", size = 23.dp, tint = Color.Black)
    }
}

/** A page's filter: each choice on a line of its own, over the page, which follows at once. [clear] null: nothing to clear. */
@Composable
fun FilterSheet(open: Boolean, onClose: () -> Unit, parts: List<FilterPart>, clear: (() -> Unit)?) = HarborSheet(open, onClose, Detents.Half) {
    SheetHead(tr("Filter"), onClose) {
        if (clear != null) WordButton(tr("Clear"), go = clear)
        WordButton(tr("Done"), strong = true, go = onClose)
    }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(bottom = 32.dp)) {
        parts.forEach { p ->
            val said = p.choices.firstOrNull { it.first == p.chosen }?.second ?: p.none.orEmpty()
            MenuButton({
                listOfNotNull(p.none?.let { MenuItem.Deed(it, on = p.chosen == null) { p.choose(null) } }) +
                    p.choices.map { c -> MenuItem.Deed(c.second, on = c.first == p.chosen) { p.choose(c.first) } }
            }, said, Modifier.fillMaxWidth().padding(horizontal = Theme.inset).heightIn(min = 52.dp)) {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Text(p.title, Modifier.weight(1f), style = Type.body)
                    Text(said, color = Theme.inkMuted, style = Type.body)
                    Symbol("chevron.up.chevron.down", size = 16.dp, tint = Theme.inkMuted)
                }
            }
        }
    }
}
