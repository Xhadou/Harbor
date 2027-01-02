package app.harbor.phone.pages.library

import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.library.LibraryEntry
import app.harbor.core.library.LibraryKind
import app.harbor.core.library.LibraryLine
import app.harbor.core.library.LibrarySort
import app.harbor.core.library.LibraryState
import app.harbor.core.library.LibraryView
import app.harbor.phone.base.LibraryTab
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.Reach
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.QuietLine
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WaitingPage
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.press
import app.harbor.phone.look.titleWall
import app.harbor.phone.look.wallAcross
import app.harbor.phone.pages.LocalMe
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.look.semibold
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import app.harbor.phone.look.Art
import app.harbor.phone.look.cssColor
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.sinks
import app.harbor.tv.Meta
import java.text.NumberFormat
import java.util.Locale
import kotlinx.serialization.json.JsonPrimitive

val LibraryEntry.title: Meta
    get() = Meta(id = item._id, type = item.type, name = item.name, poster = item.poster)

/** What the profile has: the places in it with how much is there, and what it saved last. */
@Composable
fun LibraryPage() {
    val desk = LocalLibraryDesk.current ?: return PageFrame(tr("Library")) { item { WaitingPage() } }
    val state by desk.model.state.collectAsState()
    val way = LocalWay.current
    LaunchedEffect(desk.model) { desk.model.load() }
    val news by desk.reminders.state.collectAsState()
    val saved = desk.saved(state.library)
    val view = state.view.copy(sort = LibraryView.of(desk.settings).sort, byDate = false, text = "")
    val dated = dated(desk, saved, view.sort)
    val shown = view.groups(dated).flatMap { it.items }.map { it.title }
    // The card is of the whole list, whatever the wall below is narrowed to.
    val posters = view.everything.groups(dated).flatMap { it.items }.take(3).map { it.title }
    val collections = remember(desk, desk.collectionsVersion) { desk.collections.all.size }
    val lines = LibraryLine.lines(desk.places, saved.size, desk.downloads, collections, desk.history(state.library).size, news.unseen.size, desk.letterboxd)
    val across = wallAcross()

    fun go(part: LibraryLine.Part) = way.open(
        when (part) {
            LibraryLine.Part.watchlist -> Page.Entries(LibraryTab.Saved)
            LibraryLine.Part.history -> Page.Entries(LibraryTab.History)
            LibraryLine.Part.downloads -> Page.Downloads
            LibraryLine.Part.collections -> Page.Collections
            LibraryLine.Part.calendar -> Page.Calendar
            LibraryLine.Part.letterboxd -> Page.Entries(LibraryTab.Letterboxd)
        },
    )
    val me = LocalMe.current
    val tiles = lines.filter { it.part != LibraryLine.Part.watchlist }

    PageFrame(tr("Library"), spacing = 0.dp, glow = me?.let { cssColor(it.profile.color) }, again = { desk.model.load().join() }) {
        // The watchlist as one large card, the other places as tiles two by two; an odd one out takes the width.
        item("doors") {
            Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
                lines.firstOrNull { it.part == LibraryLine.Part.watchlist }?.let { w -> WatchlistCard(w.count ?: 0, posters) { go(w.part) } }
                tiles.chunked(if (bigText) 1 else 2).forEach { row ->
                    Row(Modifier.height(IntrinsicSize.Max), Arrangement.spacedBy(Theme.gap)) {
                        row.forEach { l -> LibraryTile(l, Modifier.weight(1f).fillMaxHeight()) { go(l.part) } }
                    }
                }
            }
        }
        if (state.failed && saved.isNotEmpty()) item("kept") { KeptLine { desk.model.load() } }
        item("gap") { Box(Modifier.height(26.dp)) }
        if (saved.isEmpty()) {
            when {
                state.loading -> titleWall("recent", emptyList(), across, going = true)
                state.failed -> item("failed") { Failed(Failure.Unreachable) { desk.model.load() } }
                else -> item("empty") {
                    Nothing("bookmark", tr("Your library is empty"), text = tr("Titles you save show up here. What you have watched is under History."), action = tr("Search")) { way.turn(PhoneTab.Search) }
                }
            }
        } else {
            item("sorted") {
                Row(Modifier.fillMaxWidth().padding(start = Theme.inset, end = Theme.inset - 10.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(sorted(view.sort), Modifier.weight(1f), style = Type.title3.bold)
                    EntryChoices(desk, state, history = false, dates = false)
                }
            }
            if (shown.isEmpty()) item("none") { NoMatches { desk.model.show(state.view.copy(kind = LibraryKind.all, hideWatched = false)) } }
            else titleWall("recent", shown, across)
        }
    }
}

/** Years are only asked for when they sort. */
@Composable
fun dated(desk: LibraryDesk, entries: List<LibraryEntry>, sort: LibrarySort): List<LibraryEntry> {
    if (sort != LibrarySort.year) return entries
    val dated by produceState(entries, desk, entries) { value = desk.withYears(entries) }
    return dated
}

fun symbol(p: LibraryLine.Part): String = when (p) {
    LibraryLine.Part.watchlist -> "bookmark"
    LibraryLine.Part.downloads -> "arrow.down.circle"
    LibraryLine.Part.collections -> "rectangle.stack"
    LibraryLine.Part.history -> "clock"
    LibraryLine.Part.calendar -> "calendar"
    LibraryLine.Part.letterboxd -> "film"
}

private fun counted(n: Int) = NumberFormat.getIntegerInstance(Locale.forLanguageTag(Words.current.language)).format(n)

/** The watchlist with three of its posters fanned. */
@Composable
private fun WatchlistCard(count: Int, posters: List<Meta>, go: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    val words = tr("Watchlist")
    Row(
        Modifier.fillMaxWidth().sinks(press).semantics(mergeDescendants = true) { contentDescription = "$words, ${counted(count)}" }.holdMenu(press, items = { emptyList() }, go = go)
            .clip(RoundedCornerShape(20.dp)).background(Theme.surface).heightIn(min = 132.dp).padding(18.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).clearAndSetSemantics { }, Arrangement.spacedBy(4.dp)) {
            Text(words, style = Type.title2.bold)
            Text(tr("{n} titles", "n" to count), color = Theme.inkMuted, style = Type.subheadline)
        }
        if (!bigText && posters.isNotEmpty()) Box(Modifier.size(130.dp, 104.dp).clearAndSetSemantics { }, Alignment.Center) {
            posters.withIndex().reversed().forEach { (n, t) ->
                Art(t.poster, 60.dp, Modifier.graphicsLayer { translationX = (n - 1) * 30.dp.toPx(); translationY = (if (n == 1) -3 else 3).dp.toPx(); rotationZ = (n - 1) * 9f; shadowElevation = 5.dp.toPx(); shape = RoundedCornerShape(8.dp); clip = true }.size(60.dp, 90.dp).background(Theme.elevated))
            }
        }
    }
}

/** A place with its count, large. */
@Composable
private fun LibraryTile(line: LibraryLine, modifier: Modifier, go: () -> Unit) {
    val press = remember { MutableInteractionSource() }
    val note = when (line.part) {
        LibraryLine.Part.downloads -> tr("on this phone")
        LibraryLine.Part.collections -> tr("yours")
        LibraryLine.Part.history -> tr("watched")
        LibraryLine.Part.calendar -> if (line.count == null) null else tr("new episodes")
        LibraryLine.Part.letterboxd -> tr("Watchlist")
        LibraryLine.Part.watchlist -> null
    }
    val title = line.title
    val number = line.count?.let(::counted)
    Column(
        modifier.sinks(press).semantics(mergeDescendants = true) { contentDescription = listOfNotNull(title, number).joinToString(", ") }.holdMenu(press, items = { emptyList() }, go = go)
            .clip(Theme.cardShape).background(Theme.surface).padding(14.dp),
        Arrangement.spacedBy(2.dp),
    ) {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            // The calendar has a number only when there is news, and Letterboxd isn't asked before it is opened.
            Text(number ?: "0", Modifier.clearAndSetSemantics { }, if (number == null) Color.Transparent else Theme.ink, Type.largeTitle)
            Symbol(symbol(line.part), size = 20.dp, tint = Theme.inkMuted)
        }
        Text(title, Modifier.clearAndSetSemantics { }, style = Type.subheadline.semibold)
        Text(note ?: " ", Modifier.clearAndSetSemantics { }, Theme.inkMuted, Type.caption)
    }
}

/** It couldn't be read just now, and what is there was kept from the last time. */
@Composable
fun KeptLine(retry: () -> Unit) = Row(Modifier.fillMaxWidth().padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
    QuietLine(
        if (Reach.on) "wifi.exclamationmark" else "wifi.slash",
        if (Reach.on) tr("This is what was here last time.") else tr("You're offline. This is what was here last time."), Modifier.weight(1f),
    )
    if (Reach.on) WordButton(tr("Try again"), Modifier.padding(end = Theme.inset), strong = true, go = retry)
}

@Composable
fun NoMatches(clear: () -> Unit) = Nothing("line.3.horizontal.decrease", tr("No matches for these filters."), action = tr("Show everything"), go = clear)

/** How a list of the library's is sorted, and what is left out of it. [dates]: it can stand in groups by date. */
@Composable
fun EntryChoices(desk: LibraryDesk, state: LibraryState, history: Boolean, dates: Boolean = true) {
    val view = state.view
    val sort = LibraryView.of(desk.settings).sort
    val on = view.isNarrowed
    MenuButton({
        buildList {
            add(MenuItem.Words(tr("Sort")))
            for (s in LibrarySort.entries) add(MenuItem.Deed(sortWord(s), on = s == sort) { desk.change("librarySort", JsonPrimitive(s.name)); desk.model.show(view.copy(sort = s)) })
            add(MenuItem.Line)
            add(MenuItem.Words(tr("Type")))
            for ((k, words) in listOf(LibraryKind.all to tr("All"), LibraryKind.movie to tr("Movies"), LibraryKind.series to tr("Shows"))) {
                add(MenuItem.Deed(words, on = view.kind == k) { desk.model.show(view.copy(kind = k)) })
            }
            if (!history || dates) add(MenuItem.Line)
            if (!history) add(MenuItem.Deed(tr("Hide watched"), on = view.hideWatched) { desk.model.show(view.copy(hideWatched = !view.hideWatched)) })
            if (dates) add(MenuItem.Deed(tr("Group by date"), on = view.byDate, enabled = sort == LibrarySort.recent) { desk.model.show(view.copy(byDate = !view.byDate)) })
        }
    }, tr("Filter"), Modifier.heightIn(min = 48.dp).width(48.dp)) {
        Box(Modifier.size(36.dp).background(if (on) Color.White else Color.Transparent, CircleShape), Alignment.Center) {
            Symbol("line.3.horizontal.decrease", size = 23.dp, tint = if (on) Color.Black else Theme.ink)
        }
    }
}

fun sorted(s: LibrarySort): String = when (s) { LibrarySort.recent -> tr("Recently added"); LibrarySort.title -> tr("A to Z"); LibrarySort.year -> tr("By year") }
fun sortWord(s: LibrarySort): String = when (s) { LibrarySort.recent -> tr("Recent"); LibrarySort.title -> tr("A to Z"); LibrarySort.year -> tr("By year") }
