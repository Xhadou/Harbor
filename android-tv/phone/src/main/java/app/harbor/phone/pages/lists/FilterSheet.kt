package app.harbor.phone.pages.lists

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.browse.Genres
import app.harbor.core.browse.TitleSort
import app.harbor.phone.look.*
import java.util.Calendar

/** Ten years, in no language. */
fun decadeShown(first: Int): String = "$first–${first + 9}"

/** What a list is narrowed to; null is "any". `kind` is "movie" or "tv", `genre` its English name. */
data class FilterState(val kind: String? = null, val genre: String? = null, val decade: Int? = null, val sort: TitleSort = TitleSort.POPULAR) {
    val isClear: Boolean get() = this == FilterState()
}

/** One line of a filter: what can be chosen, and what is. [none]: what it says while nothing is. */
class FilterPart(val title: String, val none: String?, val choices: List<Pair<String, String>>, val chosen: String?, val choose: (String?) -> Unit)

fun kindShown(kind: String): String = if (kind == "movie") tr("Movies") else tr("Shows")

/** What a filtered list can be narrowed by. */
fun filterParts(state: FilterState, kinds: List<String>, genres: Boolean, years: Boolean, change: (FilterState) -> Unit): List<FilterPart> = buildList {
    val kind = state.kind ?: kinds.first()
    if (kinds.size > 1) add(FilterPart(tr("Type"), null, kinds.map { it to kindShown(it) }, kind) { change(state.copy(kind = it, genre = null)) })
    if (genres) {
        val names = (if (kind == "movie") Genres.movie else Genres.tv).map { it.name }
        add(FilterPart(tr("Genre"), tr("Any genre"), names.map { it to Words.current.text(it) }, state.genre) { change(state.copy(genre = it)) })
    }
    if (years) {
        val now = Calendar.getInstance().get(Calendar.YEAR) / 10 * 10
        add(FilterPart(tr("Year"), tr("Any year"), (now downTo 1920 step 10).map { "$it" to decadeShown(it) }, state.decade?.toString()) { change(state.copy(decade = it?.toInt())) })
    }
    add(FilterPart(tr("Sort"), null, TitleSort.entries.map { it.name to Words.current.text(it.label) }, state.sort.name) { change(state.copy(sort = TitleSort.valueOf(it!!))) })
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
