package app.harbor.phone.pages.library

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.library.LibraryEntry
import app.harbor.core.library.LibraryKind
import app.harbor.core.library.LibraryView
import app.harbor.phone.base.LibraryTab
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.Field
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.ListHead
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Says
import app.harbor.phone.look.Theme
import app.harbor.phone.look.TitleRow
import app.harbor.phone.look.Type
import app.harbor.phone.look.WaitingPage
import app.harbor.phone.look.medium
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/** What can be done to a line by drawing it aside. */
data class Aside(val words: String, val danger: Boolean = false, val go: () -> Unit)

/** A line drawn aside past a third of the way does what stands behind it. [start]: drawn towards the end. */
@Composable
fun Swipe(start: Aside?, end: Aside?, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val side = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1f else 1f
    var drawn by remember { mutableFloatStateOf(0f) }
    var width by remember { mutableFloatStateOf(1f) }
    val scope = rememberCoroutineScope()
    val first by rememberUpdatedState(start)
    val last by rememberUpdatedState(end)
    val far = with(LocalDensity.current) { 110.dp.toPx() }
    Box(modifier.fillMaxWidth().background(Theme.canvas)) {
        val shown = if (drawn > 0) start else if (drawn < 0) end else null
        if (shown != null) Box(Modifier.matchParentSize().background(if (shown.danger) Theme.danger else Theme.elevated).padding(horizontal = Theme.inset), if (drawn > 0) Alignment.CenterStart else Alignment.CenterEnd) {
            Text(shown.words, Modifier.widthIn(max = 110.dp), if (shown.danger) androidx.compose.ui.graphics.Color.Black else Theme.ink, style = Type.footnote.medium, textAlign = TextAlign.Center)
        }
        Box(
            Modifier.offset { IntOffset((drawn * side).roundToInt(), 0) }.draggable(
                rememberDraggableState { by ->
                    drawn = (drawn + by * side).coerceIn(if (last != null) -far * 1.4f else 0f, if (first != null) far * 1.4f else 0f)
                },
                Orientation.Horizontal, enabled = start != null || end != null,
                onDragStopped = {
                    val act = if (drawn > far) first else if (drawn < -far) last else null
                    scope.launch { Animatable(drawn).animateTo(0f) { drawn = value }; drawn = 0f }
                    act?.go?.invoke()
                },
            ).background(Theme.canvas),
        ) { content() }
    }
}

/** What of it was seen: "Watched", "43m left". */
fun seen(e: LibraryEntry): String? {
    if (e.watched) return tr("Watched")
    val left = e.leftMs
    if (e.progress <= 0 || left == null || left <= 0) return null
    val m = maxOf(1L, left / 60_000)
    return if (m < 60) tr("{m}m left", "m" to m) else tr("{h}h {m}m left", "h" to m / 60, "m" to m % 60)
}

private fun day(ms: Long?): String? = ms?.let {
    DateTimeFormatter.ofPattern("d MMM", Locale.forLanguageTag(Words.current.language)).format(Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()))
}

/**
 * The line under its name, in the history or on the watchlist. There a show stands for all of it, and what was seen is
 * only its last episode.
 */
fun entryLine(e: LibraryEntry, history: Boolean): String {
    val kind = if (e.isMovie) tr("Movie") else tr("TV show")
    val parts = if (history) listOf(e.episode?.let { tr("S{s} E{e}", "s" to it.first, "e" to it.second) } ?: kind, seen(e), day(e.date))
    else listOf(kind, e.year?.toString(), if (e.isMovie || !e.watched) seen(e) else null)
    return parts.filterNotNull().joinToString(" · ")
}

/** The watchlist or the history, line by line: searched, sorted, and each line swiped or held for what can be done with it. */
@Composable
fun EntryList(tab: LibraryTab) {
    LocalApp.current?.mine?.trackers?.list(tab)?.let { return TrackerListPage(it) }
    val history = tab == LibraryTab.History
    val name = if (history) tr("History") else tr("Watchlist")
    val desk = LocalLibraryDesk.current ?: return PageFrame(name) { item { WaitingPage() } }
    val state by desk.model.state.collectAsState()
    val cards = LocalCardDesk.current
    val way = LocalWay.current
    LaunchedEffect(desk.model) { desk.model.load() }
    var text by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf("") }
    val sort = LibraryView.of(desk.settings).sort
    val view = state.view.copy(sort = sort, text = text, hideWatched = !history && state.view.hideWatched)
    val all = if (history) desk.history(state.library) else desk.saved(state.library)
    val groups = view.groups(dated(desk, all, sort))

    fun remove(e: LibraryEntry) = desk.removeHistory(e)
    fun takeOff(e: LibraryEntry) {
        val m = e.title
        desk.model.save(m, false)
        Says.offer(tr("Removed from your watchlist"), "bookmark.slash") { desk.model.save(m, true) }
    }

    PageFrame(name, spacing = 0.dp, again = { desk.model.load().join() }, end = { if (all.isNotEmpty()) BarGroup { EntryChoices(desk, state, history) } }) {
        item("field") { Field(text, { text = it }, if (history) tr("Search history") else tr("Search your library"), Modifier.padding(horizontal = Theme.inset).padding(bottom = 8.dp)) }
        if (state.failed && all.isNotEmpty()) item("kept") { KeptLine { desk.model.load() } }
        if (state.unsaved) item("unsaved") { app.harbor.phone.look.QuietLine("exclamationmark.triangle", tr("Could not save. Try again.")) }
        if (all.isEmpty() && state.loading) items(8, { "waiting$it" }) { LineWaiting() }
        val headed = groups.size > 1 || sort != app.harbor.core.library.LibrarySort.recent || view.byDate
        for (g in groups) {
            if (headed) item("head " + g.id) { ListHead(Words.current.text(g.title)) }
            items(g.items.size, { "${g.id} ${g.items[it].id}" }) { i ->
                val e = g.items[i]
                val t = e.title
                val removable = history && desk.canRemove(e, state.library)
                val saved = !history && state.library.contains(t)
                val seen = cards.isWatched(t)
                Swipe(
                    start = if (t.type == "movie" && !desk.kid) Aside(if (seen) tr("Mark as unwatched") else tr("Mark as watched")) { cards.mark(t, !seen) } else null,
                    end = if (removable) Aside(tr("Remove"), true) { remove(e) } else if (saved) Aside(tr("Remove"), true) { takeOff(e) } else null,
                ) {
                    TitleRow(t, if (history) "history" else "watchlist", line = entryLine(e, history), progress = if (e.watched) null else e.progress.toFloat()) {
                        if (removable) listOf(MenuItem.Deed(tr("Remove from history"), "clock.badge.xmark", danger = true) { remove(e) }) else emptyList()
                    }
                }
            }
        }
        if (groups.isEmpty()) item("empty") {
            if (all.isEmpty()) {
                when {
                    state.loading -> {}
                    state.failed -> Failed(Failure.Unreachable) { desk.model.load() }
                    history -> Nothing("clock", tr("Nothing watched yet"), text = tr("Press play on something. It'll show up here once you start watching."))
                    else -> Nothing("bookmark", tr("Your library is empty"), text = tr("Titles you save show up here. What you have watched is under History."), action = tr("Search")) { way.turn(PhoneTab.Search) }
                }
            } else if (text.isNotEmpty()) Nothing("magnifyingglass", tr("Nothing found for \"{q}\"", "q" to text))
            else NoMatches { desk.model.show(state.view.copy(kind = LibraryKind.all, hideWatched = false)) }
        }
    }
}
