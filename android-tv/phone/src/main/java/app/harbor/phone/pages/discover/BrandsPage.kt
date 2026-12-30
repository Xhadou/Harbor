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
import java.util.Locale

/** In the app's language, which needn't be the phone's. */
internal fun countryName(code: String): String = Locale("", code).getDisplayCountry(Locale.forLanguageTag(Words.current.language))

/** Every studio or network there is. */
@Composable
fun BrandsPage(kind: Brand.Kind) {
    val desk = LocalBrowseDesk.current
    var of by remember { mutableStateOf(kind) }
    var all by remember { mutableStateOf(emptyList<Brand>()) }
    var text by remember { mutableStateOf("") }
    var sort by remember { mutableStateOf(Brand.Sort.Popular) }
    var country by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(desk, of) { all = emptyList(); all = desk.lists?.brands(of, all = true).orEmpty() }
    val shown = Brand.sorted(all, sort, country, text)
    fun sortName(s: Brand.Sort) = when (s) {
        Brand.Sort.Popular -> tr("Most popular"); Brand.Sort.Titles -> tr("Most titles"); Brand.Sort.Rated -> tr("Highest rated"); Brand.Sort.Alpha -> tr("A to Z")
    }
    val across = if (bigText) 1 else 2
    PageFrame(if (of == Brand.Kind.Studio) tr("All studios") else tr("All networks"), spacing = Theme.gap, end = {
        MenuButton({
            listOf(
                MenuItem.Sub(tr("Country"), "globe", listOf(MenuItem.Deed(tr("Any country"), on = country == null) { country = null }) +
                    Brand.countries(all).map { c -> MenuItem.Deed(countryName(c), on = country == c) { country = c } }),
                MenuItem.Sub(tr("Sort"), "arrow.up.arrow.down", Brand.Sort.entries.map { s -> MenuItem.Deed(sortName(s), on = sort == s) { sort = s } }),
            )
        }, tr("Sort"), Modifier.size(48.dp)) { Symbol("line.3.horizontal.decrease", Modifier.align(Alignment.Center)) }
    }) {
        item("kind") {
            Segments(listOf(tr("Studios"), tr("Networks")), of.ordinal) { of = Brand.Kind.entries[it]; country = null }
        }
        item("search") { SearchLine(text, if (of == Brand.Kind.Studio) tr("Search studios") else tr("Search networks")) { text = it } }
        if (shown.isEmpty() && all.isNotEmpty()) item("none") { Nothing("building.2", tr("Nothing matches those filters yet."), text = text.ifEmpty { null }) }
        else items(shown.chunked(across), { it.first().id }) { line ->
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
                line.forEach { BrandTile(it, of, Modifier.weight(1f)) }
                repeat(across - line.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
internal fun Segments(names: List<String>, chosen: Int, choose: (Int) -> Unit) =
    Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).clip(Theme.cardShape).background(Theme.surface)) {
        names.forEachIndexed { i, n ->
            Box(Modifier.weight(1f).heightIn(min = 48.dp).press { choose(i) }.clip(Theme.cardShape).background(if (i == chosen) Theme.elevated else Theme.surface), Alignment.Center) {
                Fit(n, Type.subheadline.semibold, color = if (i == chosen) Theme.ink else Theme.inkMuted)
            }
        }
    }

@Composable
internal fun SearchLine(text: String, hint: String, change: (String) -> Unit) =
    androidx.compose.foundation.text.BasicTextField(
        text, change, Modifier.fillMaxWidth().padding(horizontal = Theme.inset), textStyle = Type.body.copy(color = Theme.ink), singleLine = true,
        cursorBrush = androidx.compose.ui.graphics.SolidColor(Theme.ink),
        decorationBox = { field ->
            Row(Modifier.heightIn(min = 48.dp).clip(Theme.cardShape).background(Theme.surface).padding(horizontal = 14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Symbol("magnifyingglass", size = 20.dp, tint = Theme.inkMuted)
                Box(Modifier.weight(1f)) { if (text.isEmpty()) Text(hint, color = Theme.inkMuted); field() }
            }
        },
    )
