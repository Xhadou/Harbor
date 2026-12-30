package app.harbor.phone.pages.sources

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshState
import androidx.compose.material3.pulltorefresh.pullToRefresh
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.debrid.link
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.picker.TableSource
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Says
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.Working
import app.harbor.phone.look.bigText
import app.harbor.phone.look.here
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.sheetGround
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.look.waits
import app.harbor.phone.sources.LocalSources
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceFinder
import app.harbor.phone.sources.SourceWords
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

/** A video's sources, best match on top. It looks for them itself; `SourcesSheet` has the ones that start something. */
@Composable
fun SourceList(request: SourcesRequest, onPick: (ScoredStream) -> Unit) {
    val center = LocalSources.current ?: return
    val finder = remember(request, center) { SourceFinder(request, center) }
    Searches(finder)
    SourceRows(finder, onPick)
}

internal val groupTint = Color.White.copy(alpha = 0.07f)
/** A row is lifted when held: seen through, its words would stand there twice. */
private val rowGround = groupTint.compositeOver(sheetGround)
private val round = 22.dp

/** A row of a group: the first and the last of them have the group's corners. */
internal fun groupShape(first: Boolean, last: Boolean): RoundedCornerShape {
    val top: Dp = if (first) round else 0.dp
    val foot: Dp = if (last) round else 0.dp
    return RoundedCornerShape(top, top, foot, foot)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SourceRows(finder: SourceFinder, onPick: (ScoredStream) -> Unit) {
    val center = LocalSources.current ?: return
    val context = LocalContext.current
    val desk = finder.desk
    val download = finder.request.download
    val list = rememberLazyListState()
    val far = with(LocalDensity.current) { 34.dp.toPx() }
    // Rows that come while somebody reads further down go under the others, and to their place at the top again.
    val down by remember(list) { derivedStateOf { list.firstVisibleItemIndex > 1 || (list.firstVisibleItemIndex == 1 && list.firstVisibleItemScrollOffset > far) } }
    LaunchedEffect(finder, down) {
        finder.state.holding = down
        if (!down && finder.state.changed) finder.change(asked = false)
    }
    LaunchedEffect(finder, center.failed.keys) { if (finder.rows.isNotEmpty()) finder.change(asked = false) }
    LaunchedEffect(finder, center.findsNothing) { if (finder.stage == SourceFinder.Stage.Nobody && !center.findsNothing) finder.turn += 1 }

    // Why it can't be opened stands over the rows.
    LaunchedEffect(finder.trouble, finder.refused) { if (finder.trouble != null || finder.refused != null) list.animateScrollToItem(0) }

    if (finder.stage == SourceFinder.Stage.Nobody) return AddSource(finder)

    val all by (center.host.downloads?.all ?: remember { MutableStateFlow(emptyList<DownloadItem>()) }).collectAsState()
    val saved = remember(all, finder) { if (download) null else center.host.downloads?.saved(finder.request.title.id, finder.request.videoId) }
    val services = remember(finder.rows) { center.pickDebrids }
    val troubles by center.host.debrids.troubles.collectAsState()

    fun press(s: TableSource) {
        if (s.opensPage) {
            s.source.stream.externalUrl?.let(Uri::parse)?.takeIf { it.scheme?.lowercase() in setOf("http", "https") }?.let { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, it)) } }
            return
        }
        if (!finder.allows(s)) return
        center.failed.remove(s.source.stream)
        onPick(s.source)
    }

    fun menu(s: TableSource): List<MenuItem> = buildList {
        if (!download && !s.opensPage) {
            add(MenuItem.Deed(tr("Play"), "play") { press(s) })
            if (center.canDownload) add(MenuItem.Deed(tr("Download this version"), "arrow.down.to.line") { if (finder.allows(s)) finder.saves(s.source) })
        }
        if (!center.host.kid) addAll(deeds(s.source.parsed, center, context))
    }

    // Pulled down, every addon is asked anew.
    val pull = rememberPullToRefreshState()
    var asks by remember { mutableStateOf(false) }
    LaunchedEffect(asks) { if (asks) { finder.turn += 1; delay(600); asks = false } }

    LazyColumn(Modifier.fillMaxSize().pullToRefresh(asks, pull, enabled = desk.done || asks, threshold = pullRoom) { asks = true }, list) {
        // Always the first, so what comes in over the rows moves them down rather than out of sight.
        item("top") { Pulled(pull) }
        val trouble = finder.trouble
        val refused = finder.refused
        if (trouble != null || refused != null) item("why") { PickNote(trouble, refused) }
        if (troubles.isNotEmpty()) item("service") { ServiceNote(troubles.first()) }
        if (saved != null) item("saved") { SavedRow { center.host.play(saved) } }
        val rows = finder.rows
        if (rows.isNotEmpty()) {
            itemsIndexed(rows, { _, s -> s.id }, { _, _ -> "source" }) { i, s ->
                val moves = if (LocalReduced.current) Modifier else Modifier.animateItem(Motion.quick.here(), Motion.open.spec(), Motion.quick.here())
                SourceRow(
                    SourceWords.of(s, services), if (s.id == finder.state.last) tr("Played last") else if (s.id == finder.best) tr("Best match") else null,
                    failed = center.failed.has(s.source.stream), shows = s.opensPage || s.playable.plays, first = i == 0, last = i == rows.lastIndex,
                    modifier = moves, items = { menu(s) }, go = { press(s) },
                )
            }
            if (!desk.done) item("more") {
                Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                    Working(size = 16.dp)
                    Text(tr("Searching sources…"), color = Theme.inkMuted, style = Type.footnote)
                }
            }
            if (desk.done && desk.failures.isNotEmpty()) item("failures") { FailuresNote(finder) }
        } else if (finder.none) { if (saved == null) item("none") { SourcesNone(finder) } }
        else if (finder.state.all.isEmpty()) item("waiting") { SourcesWaiting() }
        item("foot") { Box(Modifier.height(LocalBarRoom.current)) }
    }
}

private val pullRoom = 64.dp

/** The gap over the rows, which a pull opens. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Pulled(pull: PullToRefreshState) = Box(
    Modifier.fillMaxWidth().clipToBounds().layout { m, c ->
        val p = m.measure(c.copy(minHeight = 0))
        val high = (6.dp + pullRoom * pull.distanceFraction.coerceIn(0f, 1.4f)).roundToPx()
        layout(c.maxWidth, high) { p.place(0, (high - p.height) / 2) }
    },
    Alignment.Center,
) { if (remember { derivedStateOf { pull.distanceFraction > 0f } }.value) Working(size = 24.dp) }

/** What a source's menu has besides playing it. */
private fun deeds(s: ParsedStream, center: SourceCenter, context: Context): List<MenuItem> = buildList {
    val debrids = center.host.debrids
    val service = debrids.desk.fetcher
    if (service != null && debrids.canQueue(s)) {
        val queued = debrids.isQueued(s)
        add(MenuItem.Deed(tr(if (queued) "Queued on {provider}" else "Cache on {provider}", "provider" to service.name), "icloud.and.arrow.down", enabled = !queued && debrids.sending.value == null) {
            center.scope.launch { debrids.queue(s)?.let { Says.say(it.words, if (it.refused) "exclamationmark.circle" else "icloud.and.arrow.down") } }
        })
    }
    s.stream.link?.let { link ->
        add(MenuItem.Deed(tr(if (link.startsWith("magnet:")) "Copy magnet link" else "Copy link"), "link") { copy(link, context) })
    }
}

/** A link can hold a key: the phone shows no picture of it, and tells of the copy itself since Android 13. */
private fun copy(link: String, context: Context) {
    val clip = ClipData.newPlainText("", link)
    clip.description.extras = PersistableBundle().apply { putBoolean(if (Build.VERSION.SDK_INT >= 33) ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE", true) }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    if (Build.VERSION.SDK_INT < 33) Says.say(tr("Copied to clipboard"), "checkmark")
}

@Composable
private fun SavedRow(go: () -> Unit) = Row(
    Modifier.padding(horizontal = Theme.inset).padding(bottom = 20.dp).fillMaxWidth().press(to = 0.98f, go = go).background(groupTint, groupShape(true, true)).heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 10.dp),
    Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
) {
    Symbol("arrow.down.circle.fill", size = 22.dp)
    Text(tr("Saved offline"), style = Type.body.semibold)
}

@Composable
private fun SourceRow(words: SourceWords, note: String?, failed: Boolean, shows: Boolean, first: Boolean, last: Boolean, modifier: Modifier, items: () -> List<MenuItem>, go: () -> Unit) {
    val ink = if (failed) Theme.inkMuted else Theme.ink
    Column(modifier.padding(horizontal = Theme.inset)) {
        val at = Modifier.fillMaxWidth().holdMenu(items = items, go = go).clip(groupShape(first, last)).background(rowGround).heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 11.dp)
        // Side by side, or under each other where the text is large.
        if (bigText) Column(at.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
            Text(words.quality, color = ink, style = Type.headline)
            Facts(words, null, failed, shows)
            if (note != null) Mark(note)
        } else Row(at.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(14.dp), Alignment.Top) {
            Text(words.quality, Modifier.widthIn(min = 58.dp, max = 120.dp).alignByBaseline(), ink, style = Type.headline)
            Facts(words, note, failed, shows, Modifier.weight(1f).alignByBaseline())
        }
        if (!last) Box(Modifier.fillMaxWidth().background(groupTint).padding(start = 16.dp)) { Box(Modifier.fillMaxWidth().height(0.5.dp).background(Color.White.copy(alpha = 0.12f))) }
    }
}

@Composable
private fun Mark(note: String, modifier: Modifier = Modifier) = Text(note, modifier, Theme.inkMuted, style = Type.footnote, maxLines = 1)

/** `note` stands at the end of the first line, so the others have the whole width. */
@Composable
private fun Facts(words: SourceWords, note: String?, failed: Boolean, shows: Boolean, modifier: Modifier = Modifier) = Column(modifier, Arrangement.spacedBy(2.dp)) {
    val picture = words.picture.isNotEmpty()
    if (picture) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(words.picture, Modifier.weight(1f).alignByBaseline(), Theme.ink.copy(alpha = if (failed) 0.6f else 0.9f), style = Type.subheadline)
        if (note != null) Mark(note, Modifier.alignByBaseline())
    }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(words.origin, Modifier.weight(1f).alignByBaseline(), Theme.inkMuted, style = Type.footnote)
        if (note != null && !picture) Mark(note, Modifier.alignByBaseline())
    }
    if (failed) Text(tr("Unavailable, try another."), color = Theme.danger, style = Type.footnote)
    else if (!shows) Text(tr("Can't play on this phone"), color = Theme.inkMuted, style = Type.footnote)
}

/** The rows' own shape while the first answer is on its way. */
@Composable
private fun SourcesWaiting() {
    val says = tr("Searching sources…")
    Column(Modifier.padding(horizontal = Theme.inset).fillMaxWidth().clearAndSetSemantics { contentDescription = says }.waits().background(groupTint, groupShape(true, true)).padding(horizontal = 16.dp)) {
        repeat(4) {
            Row(Modifier.height(64.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Bar(40.dp, 16.dp)
                Column(verticalArrangement = Arrangement.spacedBy(7.dp)) { Bar(150.dp, 12.dp); Bar(100.dp, 10.dp) }
            }
        }
    }
}

@Composable
private fun Bar(width: Dp, height: Dp) = Box(Modifier.size(width, height).background(Color.White.copy(alpha = 0.12f), RoundedCornerShape(4.dp)))
