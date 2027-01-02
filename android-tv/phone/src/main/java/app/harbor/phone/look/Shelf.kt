package app.harbor.phone.look

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.snapping.SnapPosition
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import app.harbor.phone.base.DeckSource
import app.harbor.phone.base.LocalOpensDeck
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.CardLift
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.offset
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalCardDesk
import app.harbor.tv.Meta

/** The name over a row; pressed it opens all of it, where there is more. */
@Composable
fun ShelfHead(title: String, modifier: Modifier = Modifier, note: String? = null, more: (() -> Unit)? = null) {
    Column(
        // Pressed as high as a finger needs, without standing further from its row.
        modifier.fillMaxWidth().then(if (more != null) Modifier.taller(11.dp).press(go = more).padding(vertical = 11.dp) else Modifier).padding(horizontal = Theme.inset).semantics(mergeDescendants = true) { heading() },
        Arrangement.spacedBy(2.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f, fill = false), style = Type.title3.bold, maxLines = if (bigText) 4 else 2, overflow = TextOverflow.Ellipsis)
            if (more != null) Symbol("chevron.forward", Modifier.padding(start = 1.dp), 24.dp, Theme.inkSubtle)
        }
        if (note != null) Text(note, color = Theme.inkMuted, style = Type.footnote)
    }
}

/** Reaches `by` further up and down than the room it takes. */
private fun Modifier.taller(by: Dp): Modifier = layout { m, c ->
    val p = m.measure(c)
    val out = by.roundToPx()
    layout(p.width, p.height - 2 * out) { p.place(0, -out) }
}

/** How far rows go on past the words over them, to either side: where those keep to a card's width, rows still go to the screen's edges. */
val LocalRowsReach = compositionLocalOf { 0.dp }

/** Goes that far past the room it is given. */
fun Modifier.reaches(by: Dp): Modifier = if (by == 0.dp) this else layout { m, c ->
    val out = by.roundToPx()
    val p = m.measure(c.offset(horizontal = 2 * out))
    layout(p.width - 2 * out, p.height) { p.place(-out, 0) }
}

/** The list a page is made of. */
val LocalPageList = staticCompositionLocalOf<LazyListState?> { null }

/**
 * Lays a list under the cards of [row] where the title in the middle can be seen: closed, its card then goes back into its
 * picture. [place]: which item of the list holds a title, below 0 where none does. [clear]: what stands over the list's
 * ends hides it.
 */
@Composable
private fun FollowsCards(row: String?, list: LazyListState?, clear: Boolean = false, place: (String) -> Int) {
    if (row == null || list == null) return
    val way = LocalWay.current
    val find by rememberUpdatedState(place)
    LaunchedEffect(way, row, list) {
        var was: String? = null
        snapshotFlow { way.deck?.takeIf { it.row == row }?.shown?.id }.collect { now ->
            // Not as they open: that picture was just pressed, and stays where it is.
            if (was != null && now != null) find(now).takeIf { it >= 0 }?.let { list.shows(it, clear) }
            was = now
        }
    }
}

/** Puts an item that isn't wholly seen in the middle. */
private suspend fun LazyListState.shows(item: Int, clear: Boolean) {
    val room = layoutInfo
    val from = if (clear) 0 else room.viewportStartOffset
    val to = room.viewportEndOffset - if (clear) room.afterContentPadding else 0
    val there = room.visibleItemsInfo.firstOrNull { it.index == item }
    if (there != null && !CardLift.unseen(there.offset, there.size, from, to)) return
    // One that isn't made yet is taken to be as large as its neighbours.
    val size = (there ?: room.visibleItemsInfo.lastOrNull() ?: return).size
    scrollToItem(item, (size - from - to) / 2)
}

/** A row that goes sideways, its cards stopping at the page's edge. [follows]: the cards it deals, where it deals any. */
@Composable
fun <T> Shelf(
    title: String, items: List<T>, key: (T) -> Any, modifier: Modifier = Modifier, note: String? = null, gap: Dp = Theme.gap, state: LazyListState = rememberLazyListState(),
    more: (() -> Unit)? = null, goesOn: (() -> Unit)? = null, headless: Boolean = false, follows: String? = null, card: @Composable (Int, T) -> Unit,
) {
    val each = items.distinctBy(key)
    // Asks for what comes after, as the row's end comes near; also where that card is on screen already.
    val last = if (each.size > 5) each.size - 6 else each.lastIndex
    val soft = softMoves()
    val reach = LocalRowsReach.current
    FollowsCards(follows, state) { id -> each.indexOfFirst { key(it) == id } }
    Column(modifier, Arrangement.spacedBy(12.dp)) {
        if (!headless) ShelfHead(title, note = note, more = more)
        LazyRow(
            Modifier.reaches(reach), state, PaddingValues(horizontal = Theme.inset + reach), horizontalArrangement = Arrangement.spacedBy(gap),
            flingBehavior = rememberSnapFlingBehavior(state, SnapPosition.Start),
        ) {
            softly(soft, across = true) {
                itemsIndexed(each, { _, t -> key(t) }) { i, t ->
                    card(i, t)
                    if (i == last && goesOn != null) LaunchedEffect(items.size) { goesOn() }
                }
            }
        }
    }
}

/** A row of titles as every page has it: posters, or the ten most watched with their numbers. */
@Composable
fun TitleShelf(id: String, title: String, items: List<Meta>, modifier: Modifier = Modifier, note: String? = null, ranked: Boolean = false, more: (() -> Unit)? = null, goesOn: (() -> Unit)? = null, headless: Boolean = false, deck: DeckSource? = null) {
    val desk = LocalCardDesk.current
    val width = CardSize.poster(LocalPageWidth.current)
    val lined = !ranked && desk.tellsWatched && items.any(desk::isWatched)
    CompositionLocalProvider(LocalOpensDeck provides deck) {
        Shelf(title, items, { it.id }, modifier, note, if (ranked) 4.dp else Theme.gap, more = more, goesOn = goesOn, headless = headless, follows = deck?.row) { i, t ->
            if (ranked) RankedCard(t, i + 1, id, width) else PosterCard(t, id, width = width, lined = lined)
        }
    }
}

/**
 * Titles side by side down a page's list, and what comes after them as the end comes near. [across]: from
 * [wallAcross]. [going]: more is on its way. [stuck]: it didn't come, said at the end with the way on. [head]: the title
 * of [deck] that stands large right before them.
 */
fun LazyListScope.titleWall(
    id: String, items: List<Meta>, across: Int, going: Boolean = false, stuck: Boolean = false, notes: Map<String, String> = emptyMap(),
    more: (Meta) -> List<MenuItem> = { emptyList() }, goesOn: (() -> Unit)? = null, deck: DeckSource? = null, head: String? = null,
) {
    val lines = items.distinctBy { it.id }.chunked(across)
    val last = (lines.size - 4).coerceAtLeast(0)
    val waiting = if (going && !stuck) (if (items.isEmpty()) across * 4 else across) else 0
    val keys = lines.map { "$id|${it.first().id}" }
    items(lines.size, keys::get, { "wall" }) { n ->
        val page = LocalPageList.current
        // The page knows where this line stands, and the others are counted from it.
        FollowsCards(deck?.row, page, clear = true) { t ->
            val line = if (t == head) -1 else lines.indexOfFirst { l -> l.any { it.id == t } }.takeIf { it >= 0 } ?: return@FollowsCards -1
            page?.layoutInfo?.visibleItemsInfo?.firstOrNull { it.key == keys[n] }?.let { it.index - n + line } ?: -1
        }
        CompositionLocalProvider(LocalOpensDeck provides deck) {
            WallLine(across, if (n == lines.lastIndex && waiting == 0) Modifier else Modifier.follows(18.dp)) { i -> lines[n].getOrNull(i)?.let { t -> PosterCard(t, id, note = notes[t.id], more = { more(t) }) } }
        }
        if (n == last && goesOn != null) LaunchedEffect(items.size) { goesOn() }
    }
    items(waiting / across, { "$id|waiting$it" }, { "wait" }) {
        WallLine(across, Modifier.follows(18.dp).waits()) { Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f).background(Theme.surface, Theme.posterShape)) }
    }
    if (stuck) item("$id|stuck") { Missing(tr("Couldn't load more."), Modifier.padding(top = 12.dp)) { goesOn?.invoke() } }
}

/** How many of a wall stand beside each other here. */
@Composable
fun wallAcross(): Int = if (bigText) 2 else CardSize.across(LocalPageWidth.current)

@Composable
private fun WallLine(across: Int, modifier: Modifier, cell: @Composable (Int) -> Unit) = Row(modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
    repeat(across) { i -> Box(Modifier.weight(1f)) { cell(i) } }
}
