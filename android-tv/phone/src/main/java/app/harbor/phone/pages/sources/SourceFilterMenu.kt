package app.harbor.phone.pages.sources

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.picker.SourceTable
import app.harbor.core.streams.SourceSort
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.pill
import app.harbor.phone.sources.PickerWords
import app.harbor.phone.sources.SourceFinder

/** What narrows the list, and its order: whose sources, then whatever tells them apart. */
@Composable
internal fun SourceFilterMenu(finder: SourceFinder) {
    val on = finder.state.narrows
    val says = if (on) tr("On") else tr("Off")
    MenuButton({ items(finder) }, tr("Filters"), Modifier.size(48.dp).semantics { stateDescription = says }) {
        Box(Modifier.size(44.dp).background(if (on) Theme.ink else Color.White.copy(alpha = 0.13f), pill), Alignment.Center) {
            Symbol("line.3.horizontal.decrease", size = 21.dp, tint = if (on) Color.Black else Theme.ink)
        }
    }
}

private fun items(finder: SourceFinder): List<MenuItem> = buildList {
    val state = finder.state
    fun named(name: String, now: String?) = if (now == null) name else "$name · $now"
    fun choice(words: String, on: Boolean, set: () -> Unit) = MenuItem.Deed(words, on = on) { set(); finder.change(asked = true) }

    if (state.addons.size > 1) {
        fun name(a: SourceTable.AddonCount) = a.name.ifEmpty { tr("Source") }
        add(MenuItem.Sub(named(tr("Addon"), state.addons.firstOrNull { it.key == state.addon }?.let(::name)), items = buildList {
            add(choice(tr("All sources"), state.addon == null) { state.addon = null })
            for (a in state.addons) add(choice("${name(a)} (${a.count})", state.addon == a.key) { state.addon = a.key })
        }))
    }
    for (m in state.menus) {
        val now = state.filters[m.key]
        add(MenuItem.Sub(named(PickerWords.group(m.key), now?.let { PickerWords.choice(m.key, it) }), items = buildList {
            add(choice(tr("Any"), now == null) { state.filters -= m.key })
            for (o in m.options) add(choice("${PickerWords.choice(m.key, o.value)} (${o.count})", now == o.value) { state.filters += m.key to o.value })
        }))
    }
    if (isNotEmpty()) add(MenuItem.Line)
    add(MenuItem.Sub(named(tr("Sort"), state.sort.takeIf { it != SourceSort.default }?.let(PickerWords::sort)), items = SourceSort.entries.map { s -> choice(PickerWords.sort(s), state.sort == s) { state.sort(s) } }))
    if (state.narrows) add(MenuItem.Deed(tr("Clear filters"), "xmark") { state.sort(SourceSort.default); finder.clearFilters() })
    add(MenuItem.Line)
    add(MenuItem.Deed(tr("Refresh"), "arrow.clockwise", enabled = finder.desk.done) { finder.turn += 1 })
}
