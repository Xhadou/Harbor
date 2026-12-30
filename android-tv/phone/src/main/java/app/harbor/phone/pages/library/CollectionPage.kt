package app.harbor.phone.pages.library

import app.harbor.phone.look.follows
import app.harbor.phone.look.wideArt
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import app.harbor.core.base.tr
import app.harbor.phone.base.CollectionDraft
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.look.Banner
import app.harbor.phone.look.LineWords
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Says
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.TitleRow
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.backdrop
import app.harbor.phone.look.bold
import app.harbor.phone.look.medium
import app.harbor.phone.pages.BarAct
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.search.open

/** What a page's picture says of itself under it: a few lines, all of them when pressed. */
@Composable
fun Story(words: String, modifier: Modifier = Modifier) {
    var all by remember(words) { mutableStateOf(false) }
    var cut by remember(words) { mutableStateOf(false) }
    Column(modifier.padding(horizontal = Theme.inset)) {
        Text(words, color = Theme.inkMuted, style = Type.subheadline, maxLines = if (all) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis, onTextLayout = { if (!all) cut = it.hasVisualOverflow })
        if (cut) WordButton(if (all) tr("Less") else tr("More"), strong = true) { all = !all }
    }
}

/** A collection of the profile's own: its picture, Play, and its titles in their order. */
@Composable
fun CollectionPage(id: String) {
    val desk = LocalLibraryDesk.current
    val way = LocalWay.current
    val cards = LocalCardDesk.current
    val whole = desk?.let { remember(it, it.collectionsVersion) { it.collections.collection(id) } }
    if (desk == null || whole == null) return PageFrame(tr("Collections")) {
        item("gone") { Nothing("rectangle.stack", tr("This collection is no longer here."), action = tr("Back")) { way.back() } }
    }
    // Like search: what a PIN holds is neither listed nor played here.
    val c = whole.open(desk.held)
    val numbers = whole.items.filter { it.meta != null }.mapIndexed { i, it -> it.id to i + 1 }.toMap()
    val titles = c.items.mapNotNull { it.meta }
    val tall: Dp = min(480.dp, LocalPageWidth.current * 1.05f)
    val edit = { way.editing = CollectionDraft(whole.id) }

    fun takeOut(item: String) {
        val back = CollectionActions.takeOut(desk.collections, item, whole.id) ?: return
        desk.collectionsChanged()
        Says.offer(tr("Removed from \"{name}\"", "name" to whole.name), "minus.circle") { back(); desk.collectionsChanged() }
    }

    PageFrame(c.name, art = true, until = tall - 210.dp, spacing = 18.dp, end = {
        BarGroup {
            BarAct("pencil", tr("Edit")) { edit() }
            MenuButton({ collectionMenu(desk, whole, edit) { way.leave(Page.Collection(id)) } }, tr("More")) { Symbol("ellipsis", Modifier.padding(horizontal = 13.dp, vertical = 12.dp)) }
        }
    }) {
        item("head") {
            Banner(c.bgImage ?: c.coverImage ?: wideArt(titles.firstOrNull()), tall, or = titles.firstOrNull()?.poster) {
                Column(Modifier.align(Alignment.BottomCenter).widthIn(max = 520.dp).fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                    Text(c.name, Modifier.semantics { heading() }, style = Type.largeTitle.bold, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    Text(titleCount(titles.size), color = Theme.ink.copy(alpha = 0.72f), style = Type.subheadline.medium)
                    val next = titles.firstOrNull { !cards.isWatched(it) } ?: titles.firstOrNull()
                    if (next != null) MainButton(tr("Play {name}", "name" to next.name), Modifier.padding(top = 4.dp), symbol = "play.fill") { cards.play(next) }
                }
            }
        }
        c.description?.takeIf { it.isNotBlank() }?.let { words -> item("story") { Story(words) } }
        if (whole.items.isEmpty()) item("empty") { Nothing("plus.rectangle.on.rectangle", tr("This collection is empty."), action = tr("Add titles")) { edit() } }
        else if (c.items.isEmpty()) item("locked") { Nothing("lock", tr("Locked by this profile's PIN")) }
        items(titles.size, { "title ${titles[it].id}" }) { i ->
            val t = titles[i]
            TitleRow(
                t, "collection", Modifier.follows(6.dp), line = listOfNotNull(LineWords.of(t), if (cards.isWatched(t)) tr("Watched") else null).joinToString(" · "),
                number = if (c.numbered) numbers[t.id] else null,
            ) { listOf(MenuItem.Deed(tr("Take out of this collection"), "minus.circle", danger = true) { takeOut(t.id) }) }
        }
    }
}
