package app.harbor.phone.pages.discover

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.lazy.items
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
import app.harbor.phone.base.*
import app.harbor.phone.look.*
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.here
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.lists.shown
import app.harbor.tv.Meta

/** A list someone keeps: its first picture behind its name, then every title. */
@Composable
fun CuratedPage(name: String) {
    val desk = LocalBrowseDesk.current
    val lists = remember(desk) { desk.lists }
    var list by remember(name) { mutableStateOf<CuratedList?>(null) }
    var looked by remember(name) { mutableStateOf(false) }
    var titles by remember(name) { mutableStateOf(emptyList<CuratedList.Item>()) }
    var notes by remember(name) { mutableStateOf<Registry?>(null) }
    var sort by remember(name) { mutableStateOf(CuratedList.Sort.Order) }
    LaunchedEffect(lists, name) {
        val from = lists ?: return@LaunchedEffect
        val l = from.lists().firstOrNull { it.id == name }
        list = l
        looked = true
        if (l == null) return@LaunchedEffect
        // The first titles are known at once, so the page doesn't open empty.
        titles = l.head
        if (l.isProse) notes = from.registry()
        titles = from.items(l)
    }
    val l = list
    val across = wallAcross()
    if (l == null) { PageFrame("") { if (looked) item { Nothing("list.star", tr("Nothing here yet.")) } }; return }
    val shown = CuratedList.sorted(titles, sort)
    val order = when (l.ordering) {
        CuratedList.Ordering.Ranked -> tr("Ranked"); CuratedList.Ordering.Spine -> tr("Spine order")
        CuratedList.Ordering.Awarded -> tr("By year"); CuratedList.Ordering.Unordered -> tr("As listed")
    }
    val context = androidx.compose.ui.platform.LocalUriHandler.current
    PageFrame(l.title, art = true, until = 200.dp, end = {
        BarGroup { MenuButton({
            listOf(order to CuratedList.Sort.Order, tr("A-Z") to CuratedList.Sort.Title, tr("Newest") to CuratedList.Sort.Newest, tr("Oldest") to CuratedList.Sort.Oldest)
                .map { (words, s) -> MenuItem.Deed(words, on = sort == s) { sort = s } }
        }, tr("Sort"), Modifier.size(50.dp, 48.dp)) { Symbol("arrow.up.arrow.down", Modifier.align(Alignment.Center)) } }
    }) {
        item("head") {
            val facts = listOfNotNull(l.published?.toString(), tr("{n} titles", "n" to java.text.NumberFormat.getIntegerInstance(java.util.Locale.forLanguageTag(Words.current.language)).format(l.count))).joinToString(" · ")
            PageHead(l.head.firstOrNull()?.let { l.card(it) }, Words.current.text(l.curator), l.title, Words.current.text(l.blurb), facts) {
                l.source?.takeIf { it.url.startsWith("https://") }?.let { s -> GlassButton(s.name, symbol = "arrow.up.forward") { context.openUri(s.url) } }
            }
        }
        if (l.isProse) items(shown, { it.imdb }) { i ->
            val n = notes?.notes?.get(i.imdb)
            val since = notes?.years?.get(i.imdb) ?: i.awardYear
            var open by remember { mutableStateOf(false) }
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(16.dp)) {
                PosterCard(l.card(i), "titles", width = 104.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
                    Text(i.title, style = Type.headline)
                    Text(listOfNotNull(n?.years ?: i.year?.toString(), since?.let { tr("Inducted {year}", "year" to it.toString()) }).joinToString(" · "), color = Theme.inkMuted, style = Type.footnote)
                    (n?.note ?: i.note)?.let {
                        Text(it, Modifier.press(to = 0.99f) { open = !open }.animateContentSize(Motion.open.here()).heightIn(min = 48.dp), Theme.ink.copy(alpha = 0.85f), style = Type.subheadline, maxLines = if (open) Int.MAX_VALUE else 6, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    }
                }
            }
        } else titleWall("titles", shown.map { l.card(it) }, across, notes = titles.mapNotNull { i -> l.badge(i)?.let { i.imdb to it } }.toMap())
    }
}

/** The top of a list's or a prize's page: a picture that melts into it, and what it is. */
@Composable
internal fun PageHead(of: Meta?, kicker: String, title: String, text: String?, facts: String?, extra: (@Composable () -> Unit)? = null) {
    val words = @Composable {
        Column(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(8.dp)) {
            Text(kicker, color = Theme.ink.copy(alpha = 0.72f), style = Type.subheadline.semibold)
            Text(title, style = Type.largeTitle)
            if (text != null) Text(text, color = Theme.ink.copy(alpha = 0.85f), style = Type.subheadline)
            if (facts != null) Text(facts, color = Theme.inkMuted, style = Type.footnote)
            if (extra != null) Box(Modifier.padding(top = 4.dp)) { extra() }
        }
    }
    val art = wideArt(of)
    // Very large words need more room than a picture has.
    if (bigText) Column { Banner(art, 260.dp, or = of?.backdrop.takeIf { art != null }) {}; words() } else Banner(art, 430.dp, or = of?.backdrop.takeIf { art != null }) { words() }
}
