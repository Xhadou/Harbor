package app.harbor.phone.pages.title

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.titles.CommentText
import app.harbor.core.tracking.CommentThread
import app.harbor.core.tracking.LetterboxdReview
import app.harbor.core.tracking.LetterboxdReviews
import app.harbor.core.titles.TitleComment
import app.harbor.phone.look.Art
import app.harbor.phone.look.Detents
import app.harbor.phone.look.GlassButton
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bold
import app.harbor.phone.look.pill
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold

/** What a title page can open besides Trakt's comments and reviews. */
sealed interface ElsewhereTalk {
    data class Threads(val model: ThreadsModel) : ElsewhereTalk
    data class Letterboxd(val model: LetterboxdTalkModel) : ElsewhereTalk
}

/** [blur] and [blurAniList] are the settings "blurComments" and "anilistBlurComments". */
@Composable
fun ElsewhereTalkSheet(sheet: ElsewhereTalk?, blur: Boolean, blurAniList: Boolean, onClose: () -> Unit) {
    HarborSheet(sheet, onClose, Detents.Half) {
        when (it) {
            is ElsewhereTalk.Threads -> Threads(it.model, blurAniList, onClose)
            is ElsewhereTalk.Letterboxd -> LetterboxdSheet(it.model, blur, onClose)
        }
    }
}

/** What stands where the rows would: the wheel, that there are none, or that they are covered. */
private class Veil(val title: String, val words: String, val lift: () -> Unit)

@Composable
private fun <O> Frame(
    title: String, onClose: () -> Unit, count: Int?, none: String, again: (() -> Unit)?,
    orders: List<Pair<O, String>> = emptyList(), current: O? = null, order: (O) -> Unit = {},
    veil: Veil? = null, rows: LazyListScope.() -> Unit,
) {
    SheetHead(title, onClose) {
        if (orders.size > 1) MenuButton(
            { orders.map { (value, words) -> MenuItem.Deed(words, on = value == current) { order(value) } } },
            orders.firstOrNull { it.first == current }?.second,
            Modifier.size(48.dp),
        ) { Box(Modifier.size(48.dp), Alignment.Center) { Symbol("arrow.up.arrow.down", size = 21.dp) } }
    }
    when {
        count == null -> Box(Modifier.fillMaxWidth().heightIn(min = 240.dp), Alignment.Center) { Working() }
        count == 0 -> Nothing("text.bubble", none, action = again?.let { tr("Try again") }, go = again ?: {})
        veil != null -> Nothing("eye.slash", veil.title, action = veil.words, go = veil.lift)
        else -> LazyColumn(Modifier.fillMaxWidth(), contentPadding = PaddingValues(horizontal = Theme.inset, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(20.dp), content = rows)
    }
}

/** One person's words. Spoilers stay covered until asked for, long ones fold. */
@Composable
private fun Remark(
    name: String, picture: String?, text: CommentText, at: Long = 0, stars: String? = null, title: String = "",
    spoiler: Boolean = false, modifier: Modifier = Modifier, foot: (@Composable () -> Unit)? = null,
) {
    var shown by remember(text) { mutableStateOf(false) }
    var whole by remember(text) { mutableStateOf(false) }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Art(picture, 32.dp, Modifier.size(32.dp).clip(CircleShape), without = name.take(1).uppercase())
            Text(name, Modifier.weight(1f, fill = false), style = Type.subheadline.semibold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (stars != null) Text(stars, color = Theme.inkMuted, style = Type.footnote)
            if (at > 0) Text(ago(at), color = Theme.inkSubtle, style = Type.footnote)
        }
        if (title.isNotEmpty()) Text(title, style = Type.subheadline.bold)
        if ((spoiler || text.hidesSome) && !shown) Row(
            Modifier.press { shown = true }.heightIn(min = 48.dp).background(Theme.elevated, pill).padding(horizontal = 18.dp),
            Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
        ) {
            Symbol("eye", size = 19.dp)
            Text(tr("Spoilers"), style = Type.subheadline.semibold)
        } else Text(
            styled(text), Modifier.press(to = 1f) { whole = !whole }, color = Theme.ink.copy(alpha = 0.86f),
            style = Type.subheadline, maxLines = if (whole) Int.MAX_VALUE else 8, overflow = TextOverflow.Ellipsis,
        )
        foot?.invoke()
    }
}

private fun styled(text: CommentText): AnnotatedString = buildAnnotatedString {
    for (run in text.runs) {
        val style = SpanStyle(
            fontWeight = if (run.bold) FontWeight.Bold else null,
            fontStyle = if (run.italic || run.quoted) FontStyle.Italic else null,
            textDecoration = if (run.struck) TextDecoration.LineThrough else null,
            fontFamily = if (run.code) FontFamily.Monospace else null,
        )
        val link = run.link?.takeIf { it.startsWith("https://") || it.startsWith("http://") }
        if (link != null) withLink(LinkAnnotation.Url(link, TextLinkStyles(style.copy(textDecoration = TextDecoration.Underline)))) { append(run.text) }
        else withStyle(style) { append(run.text) }
    }
}

@Composable
private fun Said(c: TitleComment) = Remark(c.name, c.picture, c.text, c.at, spoiler = c.spoiler) {
    Row(Modifier.semantics(mergeDescendants = true) { contentDescription = "${tr("Likes")} ${c.likes}" }, Arrangement.spacedBy(5.dp), Alignment.CenterVertically) {
        Symbol("heart", size = 16.dp, tint = Theme.inkMuted)
        Text("${c.likes}", color = Theme.inkMuted, style = Type.footnote)
    }
}

@Composable
private fun ColumnScope.Threads(model: ThreadsModel, blur: Boolean, onClose: () -> Unit) {
    LaunchedEffect(model) { model.load() }
    val open = model.open
    val connected = model.connected
    val threads = model.threads
    Frame<Unit>(
        open?.title ?: tr("AniList Comments"), onClose,
        if (connected == false) 0 else threads?.size,
        when {
            connected == false -> tr("Connect your AniList account to see forum threads and comments.")
            model.failed -> tr("Something went wrong. Try again.")
            else -> tr("No threads for this title yet.")
        },
        if (connected == true && model.failed) model::load else null,
        veil = if (blur && !model.revealed) Veil(tr("Comments are hidden"), tr("Reveal comments")) { model.revealed = true } else null,
    ) {
        if (open == null) {
            items(threads.orEmpty(), key = { it.id }) { t -> ThreadRow(t) { model.enter(t) } }
            if (model.more) item(key = "end") {
                LaunchedEffect(threads?.size) { model.next() }
                Box(Modifier.fillMaxWidth(), Alignment.Center) { Working() }
            }
        } else {
            item(key = "back") {
                Row(Modifier.press(go = model::leave).heightIn(min = 48.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                    Symbol("chevron.backward", size = 19.dp)
                    Text(tr("Back to threads"), style = Type.subheadline.semibold)
                }
            }
            open.text?.let { text -> item(key = "text") { Remark(open.name, open.picture, text, open.at) } }
            val comments = model.comments
            if (comments == null) item(key = "wait") { Box(Modifier.fillMaxWidth(), Alignment.Center) { Working() } }
            else if (model.missed) item(key = "missed") { GlassButton(tr("Try again")) { model.enter(open) } }
            else items(comments, key = { it.id }) { Said(it) }
        }
    }
}

@Composable
private fun ThreadRow(t: CommentThread, enter: () -> Unit) {
    Column(Modifier.fillMaxWidth().press(go = enter).heightIn(min = 48.dp), Arrangement.spacedBy(4.dp, Alignment.CenterVertically)) {
        Text(t.title, style = Type.subheadline.semibold)
        Text(if (t.at > 0) "${t.name} · ${ago(t.at)}" else t.name, color = Theme.inkMuted, style = Type.footnote)
    }
}

@Composable
private fun ColumnScope.LetterboxdSheet(model: LetterboxdTalkModel, blur: Boolean, onClose: () -> Unit) {
    val context = LocalContext.current
    LaunchedEffect(model) { model.look() }
    val list = model.reviews?.list
    Frame(
        tr("Letterboxd Reviews"), onClose, list?.size, tr("Letterboxd unavailable right now."), model::read,
        listOf(
            LetterboxdReviews.Sort.popular to tr("Popular"), LetterboxdReviews.Sort.newest to tr("Newest"),
            LetterboxdReviews.Sort.highest to tr("Highest rated"), LetterboxdReviews.Sort.lowest to tr("Lowest rated"),
            LetterboxdReviews.Sort.longest to tr("Longest"),
        ),
        model.sort, model::order,
        if (blur && !model.revealed) Veil(tr("Reviews are hidden"), tr("Reveal reviews")) { model.revealed = true } else null,
    ) {
        items(list.orEmpty(), key = { it.id }) { r: LetterboxdReview ->
            Remark(r.author, r.avatar, CommentText(listOf(CommentText.Run(r.text))), r.date ?: 0, r.stars) {
                Row(Modifier.press { open(context, r.page) }.heightIn(min = 48.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                    Text(tr("Open on Letterboxd"), color = Theme.inkMuted, style = Type.footnote.semibold)
                }
            }
        }
    }
}

internal fun open(context: Context, address: String) {
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(address)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    } catch (e: ActivityNotFoundException) {
        // A phone with no browser has nowhere to show it.
    }
}
