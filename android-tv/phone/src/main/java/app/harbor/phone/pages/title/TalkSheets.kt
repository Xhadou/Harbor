package app.harbor.phone.pages.title

import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.semibold
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.titles.CommentOrder
import app.harbor.core.titles.CommentText
import app.harbor.core.titles.CommentsModel
import app.harbor.core.titles.EpisodeText
import app.harbor.core.titles.ReviewOrder
import app.harbor.core.titles.ReviewsModel
import app.harbor.core.titles.TitleComment
import app.harbor.phone.look.Detents
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.Working
import java.time.Instant

/** What was marked as a spoiler stays blocked out until it is asked for. */
private fun styled(t: CommentText, hidden: Boolean): AnnotatedString = buildAnnotatedString {
    t.runs.forEach { r ->
        val style = SpanStyle(
            fontWeight = if (r.bold) FontWeight.Bold else null, fontStyle = if (r.italic || r.quoted) FontStyle.Italic else null,
            textDecoration = if (r.struck) TextDecoration.LineThrough else null,
        )
        withStyle(style) { append(if (hidden && r.spoiler) "▇".repeat(r.text.length.coerceAtMost(40)) else r.text) }
    }
}

private fun day(ms: Long): String? = if (ms <= 0) null else EpisodeText.date(Instant.ofEpochMilli(ms).toString())

@Composable
private fun Said(name: String, at: Long, stars: Int?, text: CommentText, spoiler: Boolean, modifier: Modifier = Modifier, under: @Composable () -> Unit = {}) {
    var shown by remember(text) { mutableStateOf(false) }
    Column(modifier.fillMaxWidth().padding(horizontal = Theme.inset, vertical = 10.dp), Arrangement.spacedBy(4.dp)) {
        Text(TitleLine.joined(name, stars?.let { "★ $it/10" }, day(at)), color = Theme.inkMuted, style = Type.footnote.semibold)
        if (spoiler && !shown) WordButton(tr("Spoilers"), strong = true) { shown = true }
        else {
            Text(styled(text, !shown), style = Type.body)
            if (text.hidesSome && !shown) WordButton(tr("Spoilers")) { shown = true }
        }
        under()
    }
}

@Composable
internal fun CommentsSheet(model: CommentsModel?, close: () -> Unit) {
    HarborSheet(model, close, Detents.Large) { m ->
        val s = m.state.collectAsState().value
        LaunchedEffect(m) { if (s.list == null) m.load() }
        SheetHead(tr("Trakt Comments"), close) {
            MenuButton({ CommentOrder.entries.map { o -> MenuItem.Deed(orderName(o), on = o == s.order) { m.order(o) } } }, tr("Sort"), Modifier.size(48.dp)) { Symbol("list.bullet") }
        }
        val desk = LocalTitles.current
        var revealed by remember(m) { mutableStateOf(false) }
        if (desk.flag("blurComments") && !revealed) {
            Nothing("eye.slash", tr("Comments are hidden"), action = tr("Reveal comments")) { revealed = true }
            return@HarborSheet
        }
        val list = s.list
        LazyColumn(Modifier.fillMaxSize()) {
            if (list == null) item("wait") { if (s.failed) Nothing("wifi.exclamationmark", tr("Couldn't load this page"), action = tr("Try again")) { m.load() } else Working(Modifier.padding(40.dp)) }
            else {
                if (list.isEmpty()) item("none") { Nothing("text.bubble", tr("No comments yet")) }
                items(list, { it.id }) { c -> Comment(c, s.replies[c.id]) { m.openReplies(c.id) } }
                if (s.more) item("more") {
                    LaunchedEffect(list.size) { m.next() }
                    if (s.fetching) Working(Modifier.padding(20.dp))
                }
            }
        }
    }
}

@Composable
private fun Comment(c: TitleComment, replies: List<TitleComment>?, open: () -> Unit) {
    Said(c.name, c.at, c.stars, c.text, c.spoiler) {
        if (c.replies > 0 && replies == null) WordButton("↩ ${c.replies}") { open() }
    }
    replies?.forEach { r -> Said(r.name, r.at, r.stars, r.text, r.spoiler, Modifier.padding(start = 24.dp)) }
}

private fun orderName(o: CommentOrder) = when (o) {
    CommentOrder.likes -> tr("Most liked")
    CommentOrder.newest -> tr("Newest")
    CommentOrder.oldest -> tr("Oldest")
}

private fun orderName(o: ReviewOrder) = when (o) {
    ReviewOrder.liked -> tr("Most liked")
    ReviewOrder.recent -> tr("Most recent")
    ReviewOrder.highest -> tr("Highest rated")
    ReviewOrder.lowest -> tr("Lowest rated")
    ReviewOrder.longest -> tr("Longest")
}

/** `shown`: the model, and the episode in words. */
@Composable
internal fun ReviewsSheet(shown: Pair<ReviewsModel, String>?, close: () -> Unit) {
    HarborSheet(shown, close, Detents.Large) { (m, name) ->
        val s = m.state.collectAsState().value
        LaunchedEffect(m) { m.load() }
        SheetHead(name, close) {
            MenuButton({ ReviewOrder.entries.map { o -> MenuItem.Deed(orderName(o), on = o == s.order) { m.load(o) } } }, tr("Sort"), Modifier.size(48.dp)) { Symbol("list.bullet") }
        }
        val desk = LocalTitles.current
        var lifted by remember(m) { mutableStateOf(false) }
        val page = s.page
        if (desk.flag("blurComments") && !lifted) Nothing("eye.slash", tr("Reviews are hidden"), action = tr("Reveal reviews")) { lifted = true }
        else if (page == null) {
            if (s.fetching) Working(Modifier.padding(40.dp)) else Nothing("wifi.exclamationmark", tr("Couldn't load this page"), action = tr("Try again")) { m.load() }
        } else LazyColumn(Modifier.fillMaxSize()) {
            if (page.reviews.isEmpty()) item("none") { Nothing("text.bubble", tr("No reviews for this episode yet.")) }
            items(page.reviews, { it.id }) { r ->
                Said(r.name, r.at, r.stars, r.text, r.spoiler) { Text(if (r.source.name == "imdb") "IMDb" else "Trakt", color = Theme.inkSubtle, style = Type.caption) }
            }
            if (page.more.isNotEmpty()) item("more") {
                LaunchedEffect(page.reviews.size) { m.next() }
                if (s.fetching) Working(Modifier.padding(20.dp))
            }
        }
    }
}
