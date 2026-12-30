package app.harbor.phone.pages.sources

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.offset
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.harbor.core.base.tr
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.QualityMark
import app.harbor.core.streams.SourceDescription
import app.harbor.phone.look.QualityMarks
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.medium
import app.harbor.phone.look.semibold
import app.harbor.phone.sources.LocalSources
import app.harbor.phone.sources.SourceStart
import app.harbor.phone.sources.fileLines

/** Green for what plays at once. */
private val atOnce = Color(0xFF5EE0A0)

/**
 * A source as every list of them has it: its marks, how soon it plays with its size and how many share it, whose it is,
 * and the whole name of its file. [note]: "Best match", at the end of the first line. [shows]: this phone can play it.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SourceLines(s: ParsedStream, modifier: Modifier = Modifier, note: String? = null, failed: Boolean = false, shows: Boolean = true) {
    val center = LocalSources.current ?: return
    val debrids = center.host.debrids
    val queued by debrids.queued.collectAsState()
    val start = remember(s, debrids.desk, queued) { SourceStart.of(s, debrids.desk.services.map { it.slug to it.name }, if (debrids.isQueued(s)) debrids.desk.fetcher?.name ?: tr("debrid") else null) }
    val drawn = center.flag("showQualityBadge")
    val marks = remember(s, drawn) { if (drawn) QualityMark.of(s) else emptyList() }
    Column(modifier.alpha(if (failed) 0.7f else 1f), Arrangement.spacedBy(6.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            val at = Modifier.weight(1f)
            if (marks.isNotEmpty()) Row(at) { QualityMarks(marks, with(LocalDensity.current) { 15.sp.toDp() }) }
            else Text(remember(s, drawn) { inWords(s, drawn) }, at, style = Type.subheadline.semibold)
            if (note != null) Text(note, color = Theme.inkMuted, style = Type.footnote, maxLines = 1)
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val font = Type.subheadline.copy(fontFeatureSettings = "tnum")
            val ink = if (start.atOnce) atOnce else Color.White.copy(alpha = 0.75f)
            Row(horizontalArrangement = Arrangement.spacedBy(if (start.atOnce) 1.dp else 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Symbol(start.symbol, Modifier.offset(x = if (start.atOnce) (-3).dp else 0.dp), size = with(LocalDensity.current) { 15.sp.toDp() }, tint = ink)
                Text(start.words, color = ink, style = font.semibold, maxLines = 1)
            }
            SourceDescription.formatSize(s.size)?.let { Text(it, style = font.semibold, maxLines = 1) }
            start.seeders?.let { Text(it, color = Color.White.copy(alpha = 0.8f), style = font.medium, maxLines = 1) }
        }
        val more = remember(s, start) { (listOf(start.held, s.stream.addonName) + SourceDescription.unmarked(s)).filterNot { it.isNullOrEmpty() }.joinToString(" · ") }
        if (more.isNotEmpty()) Text(more, color = Theme.inkMuted, style = Type.footnote)
        remember(s) { s.fileLines }?.let { Text(it, color = Theme.inkMuted.copy(alpha = 0.52f), style = Type.caption, maxLines = 3, overflow = TextOverflow.Ellipsis) }
        if (failed) Text(tr("Unavailable, try another."), color = Theme.danger, style = Type.footnote)
        else if (!shows) Text(tr("Can't play on this phone"), color = Theme.inkMuted, style = Type.footnote)
    }
}

/** What has no mark, or where none are wanted. */
private fun inWords(s: ParsedStream, drawn: Boolean): String {
    val facts = SourceDescription.facts(s)
    val size = SourceDescription.formatSize(s.size)
    return (listOf(tr(facts.quality)) + if (drawn) emptyList() else facts.facts.filter { it != size }).joinToString(" · ")
}
