package app.harbor.phone.pages.search

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.library.SearchState
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Reach
import app.harbor.phone.look.Art
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.Fit
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.bigText
import app.harbor.phone.look.growsPage
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.medium
import app.harbor.phone.look.semibold
import app.harbor.phone.look.sinks

/** What the start needs that only a composable can say. */
class Start(val kinds: List<SearchKind>, val across: Int)

@Composable
fun rememberStart(desk: SearchDesk): Start {
    val held = desk.held
    val shelves = if (desk.kid) desk.kidShelves else emptyList()
    val kinds = SearchKinds.offered(desk.movies, desk.anime, desk.catalogs, held, desk.kid, desk.hasKey, shelves)
    val pictures = desk.pictures
    LaunchedEffect(kinds.map { it.id }, pictures, Reach.on) { pictures?.fill(kinds) }
    return Start(kinds, if (bigText) 2 else CardSize.across(LocalPageWidth.current))
}

/** Before anything is typed: what was looked for last, and the kinds of title there are. */
fun LazyListScope.start(desk: SearchDesk, state: SearchState, start: Start, look: (String) -> Unit) {
    if (state.recent.isNotEmpty()) item("recent") { RecentRow(desk, state.recent, look) }
    if (start.kinds.isEmpty()) item("hint") { Hint(desk) }
    val lines = start.kinds.chunked(start.across)
    items(lines.size, { "kinds " + lines[it].first().id }) { n ->
        Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset).padding(top = if (n == 0) 10.dp else 0.dp, bottom = Theme.gap), Arrangement.spacedBy(Theme.gap)) {
            repeat(start.across) { i -> Box(Modifier.weight(1f)) { lines[n].getOrNull(i)?.let { KindTile(it, desk.pictures?.file(it)?.toURI()?.toString()) } } }
        }
    }
}

@Composable
private fun Hint(desk: SearchDesk) = when {
    desk.kid -> Nothing("magnifyingglass", tr("What would you like to watch?"))
    desk.hasKey -> Nothing("magnifyingglass", tr("Search movies, shows, people..."))
    else -> Nothing(
        "magnifyingglass", tr("Search any show or movie"), text = tr("With a TMDB key, search also finds people, genres and titles your addons don't list."),
        action = if (desk.canOpenSettings) tr("Open Settings") else null,
    ) { desk.openSettings() }
}

/** What this profile looked for last, on one line that goes sideways, and at its end the way to forget it. */
@Composable
private fun RecentRow(desk: SearchDesk, recent: List<String>, look: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Theme.inset), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Symbol("clock", size = 18.dp, tint = Theme.inkSubtle, label = tr("Recent searches"))
        for (q in recent) {
            val press = remember(q) { MutableInteractionSource() }
            Box(Modifier.sinks(press).holdMenu(press, items = { listOf(MenuItem.Deed(tr("Remove"), "trash", danger = true) { desk.model.forget(q) }) }) { look(q) }.heightIn(min = 48.dp), Alignment.Center) {
                Text(q, Modifier.widthIn(max = 220.dp).background(Theme.surface, app.harbor.phone.look.pill).padding(horizontal = 14.dp, vertical = 7.dp), style = Type.subheadline, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        WordButton(tr("Clear")) { desk.model.forget(null) }
    }
}

/** A kind of title: one of its own in the tile's two colours, and its name. Until the picture is there the colours stand alone. */
@Composable
private fun KindTile(kind: SearchKind, file: String?) {
    val way = LocalWay.current
    val from = "kind|${kind.id}"
    val press = remember { MutableInteractionSource() }
    val deep = Color(0xFF000000 or kind.tones.deep.toLong())
    val light = Color(0xFF000000 or kind.tones.light.toLong())
    val shape = Theme.posterShape
    Box(
        Modifier.fillMaxWidth().aspectRatio(2f / 3f).sinks(press).semantics(mergeDescendants = true) { contentDescription = kind.name }
            .holdMenu(press, items = { emptyList() }) { way.open(kind.goes, from) }.growsPage(from).clip(shape).border(0.5.dp, Color.White.copy(alpha = 0.16f), shape)
            .background(Brush.verticalGradient(listOf(lerp(deep, light, 0.45f), deep, lerp(deep, Color.Black, 0.7f)))),
    ) {
        if (file != null) Art(file, 190.dp, Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.55f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.34f))))
        Fit(kind.name, Type.callout.semibold, Modifier.align(Alignment.BottomStart).padding(horizontal = 8.dp, vertical = 10.dp), Color.White, if (' ' in kind.name) 2 else 1, 0.6f)
    }
}
