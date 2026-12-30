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

/** A prize: the films that won it, or everyone year by year. */
@Composable
fun AwardPage(award: Award) {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    var films by remember(award) { mutableStateOf<List<Meta>?>(null) }
    var history by remember(award) { mutableStateOf<List<AwardHistory>?>(null) }
    var tab by remember(award) { mutableStateOf(if (award.isAnime) 1 else 0) }
    var whole by remember(award) { mutableStateOf(false) }
    var decade by remember(award) { mutableStateOf<Int?>(null) }
    LaunchedEffect(desk, award) {
        val awards = desk.extras?.history ?: return@LaunchedEffect
        films = awards.summary(award).first
        history = awards.history(award).filter { it.winners.isNotEmpty() }
    }
    val across = wallAcross()
    val few = across * 4
    val decades = history.orEmpty().flatMap { it.winners }.map { it.year / 10 * 10 }.distinct().sortedDescending()
    val title = Words.current.text(award.title)
    PageFrame(title, art = true, until = 200.dp, end = {
        if (tab == 1 && decades.size > 1) MenuButton({
            listOf(MenuItem.Deed(tr("All years"), on = decade == null) { decade = null }) + decades.map { d -> MenuItem.Deed("${d}s", on = decade == d) { decade = d } }
        }, tr("Decade"), Modifier.size(48.dp)) { Symbol("line.3.horizontal.decrease", Modifier.align(Alignment.Center)) }
    }) {
        item("head") {
            PageHead(films?.firstOrNull(), if (award.isAnime) tr("Anime award") else award.shorthand, title, Words.current.text(award.sub), tr("Founded {year}", "year" to award.founded.toString()))
        }
        if (!award.isAnime) item("tabs") { Segments(listOf(tr("Gallery"), tr("Full list")), tab) { tab = it } }
        val none = tr("No winners are catalogued for this award yet.")
        if (tab == 0) {
            val all = films
            if (all != null && all.isEmpty()) item("none") { Nothing("laurel.leading", none) }
            else {
                item("won") { ShelfHead(tr("Winning films & shows"), more = if (whole || all != null && all.size <= few) null else { { whole = true } }) }
                titleWall("films", if (whole) all.orEmpty() else all.orEmpty().take(few), across, going = all == null)
                if (!whole && all != null && all.size > few) item("all") {
                    Box(Modifier.fillMaxWidth(), Alignment.Center) { GlassButton(tr("View all {n} winners", "n" to all.size)) { whole = true } }
                }
            }
        } else {
            val groups = AwardHistory.filtered(history.orEmpty(), decade = decade, text = "")
            if (history == null) item("wait") { Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { Working() } }
            else if (groups.isEmpty()) item("none") { Nothing("laurel.leading", none) }
            groups.forEach { g ->
                item("cat|${g.id}") { ShelfHead(Words.current.text(g.category.name)) }
                items(g.winners, { "${g.id}|${it.id}" }) { w ->
                    val imdb = w.imdb?.takeIf { i -> listOf("tt", "kitsu:", "anilist:").any { i.startsWith(it) } }
                    val series = if (award.isAnime) !g.isFilm else g.isSeries
                    val opens = imdb?.let { Meta(id = it, type = if (series) "series" else "movie", name = w.work, releaseInfo = w.year.toString()) }
                    val others = w.recipients.filter { it != w.work }
                    Row(
                        Modifier.fillMaxWidth().then(if (opens != null) Modifier.press { way.open(opens, null) } else Modifier).heightIn(min = 48.dp).padding(horizontal = Theme.inset),
                        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
                    ) {
                        Text(w.year.toString(), color = Theme.inkSubtle, style = Type.subheadline)
                        Column(Modifier.weight(1f)) {
                            Text(w.work, style = Type.body.medium)
                            if (others.isNotEmpty()) Text(others.joinToString(", "), color = Theme.inkMuted, style = Type.footnote)
                        }
                        if (opens != null) Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle)
                    }
                }
            }
        }
    }
}
