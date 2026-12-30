package app.harbor.phone.pages.player

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.subtitles.SubLang
import app.harbor.core.subtitles.SubtitleDesk
import app.harbor.core.subtitles.SubtitleFinder
import app.harbor.core.subtitles.SubtitleSearch
import coil.compose.AsyncImage
import java.util.Locale

/** Looking for a subtitle of any show or movie (SubtitleSearchView.swift). */
@Composable
internal fun ColumnScope.SubtitleSearchPane(desk: SubtitleDesk, player: SubtitlePlayer, back: () -> Unit, close: () -> Unit) {
    val finder = desk.finder
    val search = finder.search
    val state by search.state.collectAsState()
    val found by finder.state.collectAsState()
    var unfolded by remember(state.target) { mutableStateOf<Set<String>?>(null) }
    var typing by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    LaunchedEffect(Unit) { search.open() }
    fun enter() { typing = false; focus.clearFocus(); search.enter() }

    PanelHead(tr("Find more subtitles"), back, close)
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        BasicTextField(
            state.query, { typing = true; search.typed(it) },
            Modifier.weight(1f).heightIn(min = 48.dp).clip(Pill).background(Color.White.copy(alpha = 0.12f)).padding(horizontal = 16.dp),
            textStyle = words(15), singleLine = true, cursorBrush = SolidColor(Color.White),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { enter() }),
            decorationBox = { field ->
                Box(Modifier.heightIn(min = 48.dp), Alignment.CenterStart) {
                    if (state.query.isEmpty()) Text(tr("Search any show or movie"), style = words(15), color = Muted, maxLines = 1)
                    field()
                }
            },
        )
        WordsButton(tr("Search")) { if (state.query.trim().length >= 2) enter() }
    }
    if (state.isOther) PanelMore(tr("Back to what's playing")) { typing = false; search.back() }

    if (typing && (state.suggesting || state.suggestions.isNotEmpty())) {
        LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
            if (state.suggestions.isEmpty()) item { PanelWords(tr("Searching titles…"), busy = true) }
            items(state.suggestions, key = { it.id }) { t ->
                Row(
                    Modifier.fillMaxWidth().pressed(to = 0.98f) { typing = false; focus.clearFocus(); search.pick(t) }.heightIn(min = 56.dp).padding(horizontal = 18.dp, vertical = 4.dp),
                    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
                ) {
                    AsyncImage(t.poster, null, Modifier.size(32.dp, 48.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(4.dp)).background(Color.White.copy(alpha = 0.08f)), contentScale = ContentScale.Crop)
                    Column(Modifier.weight(1f)) {
                        Text(t.name, style = words(15, FontWeight.Medium), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(listOfNotNull(if (t.type == "movie") tr("Movie") else tr("Series"), t.releaseInfo).joinToString(" · "), style = words(13), color = Muted, maxLines = 1)
                    }
                }
            }
        }
        return
    }

    val groups = state.groups(finder.langs)
    val open = unfolded ?: setOfNotNull(groups.firstOrNull()?.id)
    val tracks = player.tracks
    LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
        item("filters") {
            Column {
                state.target?.takeIf { it.isShow }?.let { t ->
                    Stepper(tr("Season"), (t.season ?: 1).toString(), { search.step(season = -1) }, { search.step(season = 1) })
                    Stepper(tr("Ep"), (t.episode ?: 1).toString(), { search.step(episode = -1) }, { search.step(episode = 1) })
                }
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp), Arrangement.spacedBy(8.dp)) {
                    Chip(tr("Hide HI/SDH"), state.hidesHI) { search.filter(hidesHI = !state.hidesHI) }
                    Chip(tr("Forced only"), state.forcedOnly) { search.filter(forcedOnly = !state.forcedOnly) }
                    Chip(tr("Sort by source"), state.bySource) { search.filter(bySource = !state.bySource) }
                }
                val all = state.found
                if (!all.isNullOrEmpty()) PanelWords(tr("{shown} of {total}", "shown" to state.shown.size, "total" to all.size))
                Progress(state)
            }
        }
        for (g in groups) {
            val opened = g.id in open
            item("group:" + g.id) {
                Row(
                    Modifier.fillMaxWidth().pressed(to = 0.98f) { unfolded = if (opened) open - g.id else open + g.id }.heightIn(min = 48.dp).padding(horizontal = 18.dp),
                    Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
                ) {
                    Text(if (SubLang.isOffer(g.id)) g.id else spoken(g.id), Modifier.weight(1f), style = words(14, FontWeight.SemiBold))
                    Text(g.items.size.toString(), style = words(13), color = Muted)
                    Icon(if (opened) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, Modifier.size(20.dp), Muted)
                }
            }
            if (opened) items(g.items, key = { g.id + " " + it.subtitle.url }) { r ->
                val s = r.subtitle
                val track = found.files[s.url]?.let { f -> tracks.firstOrNull { it.externalFilename == f } }
                val flags = listOfNotNull(tr("Forced").takeIf { s.forced == true || s.foreignOnly == true }, "HI".takeIf { s.hearingImpaired == true }, "MT".takeIf { s.machineTranslated == true })
                val percent = r.percent?.takeIf { it > 0 }?.let { "$it%" }
                PanelLine(
                    s.releaseName ?: spoken(SubLang.offered(s.lang) ?: s.lang),
                    (listOf(detail(found, r.subtitle.url, track != null, s.from, s.format?.uppercase(), s.downloads)) + flags + listOfNotNull(percent)).joinToString(" · "),
                    on = track?.selected == true, busy = found.fetching == s.url || s.url in found.translating,
                ) { desk.use(s) }
            }
        }
    }
}

@Composable
private fun Progress(state: SubtitleSearch.State) {
    when {
        state.busy && state.found.isNullOrEmpty() -> PanelWords(tr("Searching {count} sources…", "count" to maxOf(1, state.asked)), busy = true)
        state.left > 0 -> PanelWords(tr("Still searching {count} more…", "count" to state.left), busy = true)
        !state.busy && state.found?.isEmpty() == true -> PanelWords(
            if (SubtitleSearch.tooNew(released(state.target))) tr("Too new. Subtitles haven't been published yet.")
            else tr("No subtitles found. Try another title above, or adjust the season and episode."),
        )
        !state.busy && state.found != null && state.shown.isEmpty() -> PanelWords(tr("No tracks match these filters. Try toggling HI/SDH or Forced."))
    }
}

/** The episode's day, where the title came with its episodes; a film's isn't in [app.harbor.tv.Meta]. */
private fun released(t: SubtitleSearch.Target?): String? = t?.title?.videos?.firstOrNull { it.season == t.season && it.episode == t.episode }?.released

private fun detail(state: SubtitleFinder.State, url: String, added: Boolean, from: String, format: String?, downloads: Double?): String {
    if (url in state.translating) return tr("Translating… we'll add it when it's ready")
    state.refused[url]?.let { return if (it == SubtitleFinder.Fetched.Limited) tr("Limit reached") else tr("Couldn't add, try again") }
    val count = downloads?.takeIf { it > 0 }?.let { tr("{count} dl", "count" to compact(it.toLong())) }
    return listOfNotNull(tr("Added").takeIf { added }, from, format, count).joinToString(" · ")
}

private fun compact(n: Long): String = when {
    n >= 1_000_000 -> String.format(Locale.ROOT, "%.1fM", n / 1e6)
    n >= 1_000 -> String.format(Locale.ROOT, "%.1fK", n / 1e3)
    else -> n.toString()
}

@Composable
private fun Chip(title: String, on: Boolean, go: () -> Unit) = Box(Modifier.pressed(go = go).semantics { selected = on }.heightIn(min = 48.dp), Alignment.Center) {
    Text(title, Modifier.clip(Pill).background(if (on) Color.White else Color.White.copy(alpha = 0.12f)).padding(horizontal = 14.dp, vertical = 8.dp), style = words(14, FontWeight.SemiBold), color = if (on) Color.Black else Color.White)
}
