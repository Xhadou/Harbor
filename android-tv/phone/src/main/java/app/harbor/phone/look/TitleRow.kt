package app.harbor.phone.look

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalCardDesk
import app.harbor.phone.base.LocalWay
import app.harbor.tv.Meta

/** How wide the pictures of a list's lines are. */
object LineSize { val picture = 60.dp }

/** One line of a list: a standing picture, a name and what is to say of it. With the largest words the picture stands over them. */
@Composable
fun LineLook(name: String, modifier: Modifier = Modifier, line: String = "", trailing: String? = null, under: @Composable ColumnScope.() -> Unit = {}, picture: @Composable () -> Unit) {
    val big = bigText
    val words = @Composable { m: Modifier ->
        Column(m, Arrangement.spacedBy(3.dp)) {
            Text(name, style = Type.body.semibold, maxLines = if (big) 4 else 2, overflow = TextOverflow.Ellipsis)
            if (line.isNotEmpty()) Text(line, color = Theme.inkMuted, style = Type.subheadline, maxLines = if (big) 4 else 2, overflow = TextOverflow.Ellipsis)
            under()
        }
    }
    if (big) Column(modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) { picture(); words(Modifier.fillMaxWidth()); if (trailing != null) Symbol(trailing, size = 18.dp, tint = Theme.inkMuted) }
    else Row(modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { picture(); words(Modifier.weight(1f)); if (trailing != null) Symbol(trailing, size = 18.dp, tint = Theme.inkMuted) }
}

/** A title in a list. Pressed, its page grows out of the poster; held, it has the menu every card has, and [more]. */
@Composable
fun TitleRow(
    title: Meta, row: String, modifier: Modifier = Modifier, line: String = LineWords.of(title), number: Int? = null, trailing: String? = null, progress: Float? = null,
    enabled: Boolean = true, opens: () -> Unit = {}, more: () -> List<MenuItem> = { emptyList() },
) {
    val desk = LocalCardDesk.current
    val way = LocalWay.current
    val from = "$row|${title.id}"
    val press = remember { MutableInteractionSource() }
    LineLook(
        if (number != null) "$number. ${title.name}" else title.name,
        modifier.sinks(press, 0.98f).holdMenu(press, enabled = enabled, items = { titleMenu(title, desk) + more().ifEmpty { null }?.let { listOf(MenuItem.Line) + it }.orEmpty() }) { opens(); way.open(title, from) }
            .padding(horizontal = Theme.inset, vertical = 6.dp),
        line, trailing, under = { if (progress != null && progress > 0 && progress < 1) ProgressPill(progress, 96.dp, Modifier.padding(top = 5.dp)) },
    ) { PosterArt(title, LineSize.picture * 1.5f, Modifier.size(LineSize.picture, LineSize.picture * 1.5f).growsPage(from, 8.dp).clip(RoundedCornerShape(8.dp))) }
}

object LineWords {
    /** "TV show · 2011": what a title is, in a list of all kinds. */
    fun of(t: Meta): String = listOfNotNull(if (t.isMovie) tr("Movie") else tr("TV show"), t.releaseInfo?.let(::years)?.ifEmpty { null }).joinToString(" · ")

    /** "2011-" is a show that goes on; a dash with nothing after it says nothing to anybody. */
    fun years(s: String): String = s.trim('-', '–', ' ').replace('-', '–')
}

/** A line before it is known. */
@Composable
fun LineWaiting(modifier: Modifier = Modifier) = Row(modifier.fillMaxWidth().padding(horizontal = Theme.inset, vertical = 6.dp).waits().clearAndSetSemantics { }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
    Box(Modifier.size(LineSize.picture, LineSize.picture * 1.5f).background(Theme.surface, RoundedCornerShape(8.dp)))
    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) { for (w in listOf(170.dp, 110.dp)) Box(Modifier.size(w, 12.dp).background(Theme.surface, RoundedCornerShape(4.dp))) }
}

/** The name over part of a list, and what is on its other side: under it at the largest text, so no word is broken. */
@Composable
fun ListHead(title: String, modifier: Modifier = Modifier, side: @Composable RowScope.() -> Unit = {}) {
    val quiet = @Composable { CompositionLocalProvider(LocalContentColor provides Theme.inkMuted, LocalTextStyle provides Type.subheadline) { Row(verticalAlignment = Alignment.CenterVertically, content = side) } }
    val room = modifier.fillMaxWidth().padding(start = Theme.inset, end = Theme.inset, top = 14.dp, bottom = 8.dp)
    if (bigText) Column(room, Arrangement.spacedBy(4.dp)) { Text(title, Modifier.semantics { heading() }, style = Type.title3.bold); quiet() }
    else Row(room, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Text(title, Modifier.weight(1f).semantics { heading() }, style = Type.title3.bold); quiet() }
}
