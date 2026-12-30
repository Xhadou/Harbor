package app.harbor.phone.pages.library

import android.text.format.Formatter
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.LaunchedEffect
import app.harbor.core.base.tr
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadGroup
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadNet
import app.harbor.core.downloads.DownloadRoom
import app.harbor.core.downloads.DownloadWords
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.Art
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.press
import app.harbor.phone.pages.BarGroup
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.player.clockText
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.launch

/** What the profile saved: what is on its way on top, what is here below it, films first and then each show (DownloadsPage.swift). */
@Composable
fun DownloadsPage() {
    val context = LocalContext.current
    val way = LocalWay.current
    val scope = rememberCoroutineScope()
    val downloads = remember { PhoneDownloads.get(context) }
    val center = downloads.center
    val all by center.all.collectAsState()
    val speeds by center.speeds.collectAsState()
    val removing by center.removing.collectAsState()
    val silent by downloads.fetcher.silent.collectAsState()
    val network by downloads.way.collectAsState()
    // Null unless several are being picked.
    var picked by remember { mutableStateOf<Set<String>?>(null) }

    val primary = LocalApp.current?.app?.active?.let { it.isPrimary && !it.kid } == true
    val items = remember(all, downloads.owner) { center.items() }
    val coming = items.filter { it.status != DownloadItem.Status.done && it.status != DownloadItem.Status.canceled }
        .sortedWith(compareBy({ it.startedAt }, { it.season ?: 0 }, { it.episode ?: 0 }))
    val here = DownloadGroup.of(items.filter { it.status == DownloadItem.Status.done })
    val films = here.filter { !it.show }.flatMap { it.items }
    val shows = here.filter { it.show }
    val empty = coming.isEmpty() && here.isEmpty()
    val free = remember(items.count { it.status == DownloadItem.Status.done }, removing) { downloads.free() }
    val waits = DownloadNet.wait(network, downloads.usesMobileData)
    if (empty && picked != null) picked = null

    fun size(n: Long): String = Formatter.formatShortFileSize(context, n)

    fun menu(): List<MenuItem> = buildList {
        if (!empty) add(MenuItem.Deed(tr("Select"), "checkmark.circle") { picked = emptySet() })
        add(MenuItem.Deed(tr("Use mobile data"), "antenna.radiowaves.left.and.right", on = downloads.usesMobileData) { downloads.setMobileData(!downloads.usesMobileData) })
    }

    fun source(d: DownloadItem) {
        val video = d.season?.let { Video(id = d.videoId, title = d.episodeName, season = it, episode = d.episode ?: 0, thumbnail = d.thumbnail) }
        way.sources = SourcesRequest(center.offlineMeta(d), d.videoId, video, download = true)
    }

    fun open(d: DownloadItem) = way.open(Page.Title(Meta(id = d.titleId, type = d.type, name = d.name, poster = d.poster, background = d.background, logo = d.logo, releaseInfo = d.releaseInfo)), null)

    fun delete(ids: List<String>) {
        downloads.scope.launch {
            val done = center.each(ids, DownloadCenter.Act.delete)
            done.failed.firstOrNull()?.let { Says.say(it.why, "trash") }
        }
    }

    @Composable
    fun line(d: DownloadItem) {
        val can = center.can(d)
        val saved = d.status == DownloadItem.Status.done
        val quiet = d.id in silent
        val stuck = quiet || d.status == DownloadItem.Status.error || d.status == DownloadItem.Status.interrupted
        // Looked up again when the player has closed.
        val left = remember(d, way.film == null) { if (saved) downloads.leftAt(d) else 0 }
        val choosing = picked
        fun deeds(): List<MenuItem> = buildList {
            if (choosing != null) return@buildList
            if (can.play) {
                add(MenuItem.Deed(tr("Play"), "play") { downloads.play?.invoke(d, false) })
                add(MenuItem.Deed(tr("Play from beginning"), "arrow.counterclockwise") { downloads.play?.invoke(d, true) })
            }
            if (can.pause) add(MenuItem.Deed(tr("Pause"), "pause") { center.pause(d.id) })
            if (can.resume) add(MenuItem.Deed(tr("Resume"), "arrow.down") { center.resume(d.id) })
            if (stuck && can.retry) add(MenuItem.Deed(tr("Try again"), "arrow.clockwise") { center.retry(d.id) })
            if (stuck) add(MenuItem.Deed(tr("Choose another source"), "list.bullet") { source(d) })
            add(MenuItem.Deed(tr("Details"), "info.circle") { open(d) })
            if (can.delete) add(MenuItem.Deed(tr("Delete"), "trash", danger = true) { delete(listOf(d.id)) })
        }
        Row(
            Modifier.fillMaxWidth().alpha(if (d.id in removing) 0.4f else 1f)
                .holdMenu(label = d.name, items = ::deeds) {
                    if (choosing != null) picked = if (d.id in choosing) choosing - d.id else choosing + d.id
                    else if (saved) downloads.play?.invoke(d, false)
                }
                .padding(horizontal = Theme.inset),
            Arrangement.spacedBy(14.dp), if (stuck) Alignment.Top else Alignment.CenterVertically,
        ) {
            if (choosing != null) Symbol(if (d.id in choosing) "checkmark.circle.fill" else "checkmark.circle", size = 24.dp, tint = if (d.id in choosing) Theme.ink else Theme.inkSubtle)
            Art(d.thumbnail ?: d.background, 104.dp, Modifier.size(104.dp, 58.dp).clip(RoundedCornerShape(10.dp)), or = d.poster)
            Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                Text(DownloadWords.name(d, alone = !saved), style = Type.headline, maxLines = 2, overflow = TextOverflow.Ellipsis)
                val episode = DownloadWords.episode(d)
                if (!saved && episode != null) Text(DownloadWords.joined(listOf(episode, d.episodeName)), color = Theme.inkMuted, style = Type.subheadline, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(DownloadWords.line(d, speeds[d.id] ?: 0.0, waits != null, quiet, resume = left.takeIf { it > 0 }?.let(::clockText), size = ::size), color = if (d.status == DownloadItem.Status.error) Theme.danger else Theme.inkMuted, style = Type.footnote)
                if (stuck && choosing == null) Column {
                    if (can.retry) WordButton(tr("Try again"), strong = true) { center.retry(d.id) }
                    WordButton(tr("Choose another source"), strong = true) { source(d) }
                }
            }
            if (d.active && choosing == null) {
                val paused = d.status == DownloadItem.Status.paused
                val label = if (paused) tr("Resume download") else tr("Pause download")
                Box(Modifier.press(label = label) { if (paused) center.resume(d.id) else center.pause(d.id) }.size(48.dp).semantics { contentDescription = label }, Alignment.Center) {
                    CircularProgressIndicator({ d.ratio.toFloat() }, Modifier.size(30.dp), Theme.ink.copy(alpha = if (paused) 0.5f else 1f), 2.5.dp, Color.White.copy(alpha = 0.18f))
                    Symbol(if (paused) "arrow.down" else "pause.fill", size = 14.dp)
                }
            }
        }
    }

    @Composable
    fun row(d: DownloadItem) = Swiped(picked == null, { delete(listOf(d.id)) }) { line(d) }

    PageFrame(tr("Downloads"), spacing = 14.dp, end = {
        val choosing = picked
        if (choosing != null) WordButton(tr("Done"), strong = true) { picked = null }
        else BarGroup { MenuButton({ menu() }, tr("More"), Modifier.size(50.dp, 48.dp)) { Symbol("ellipsis", Modifier.align(Alignment.Center)) } }
    }) {
        val note = when {
            waits == DownloadNet.Wait.offline -> tr("You're offline. Your downloads still play.")
            waits == DownloadNet.Wait.wifi && coming.isNotEmpty() -> tr("Waiting for Wi-Fi")
            free < DownloadRoom.RESERVE -> tr("This device is almost full. Delete something to make room.")
            else -> null
        }
        if (note != null && !empty) item("note") {
            Column(Modifier.padding(horizontal = Theme.inset)) {
                Text(note, color = Theme.inkMuted, style = Type.subheadline)
                if (waits == DownloadNet.Wait.wifi) WordButton(tr("Use mobile data"), Modifier.offset(x = (-4).dp), strong = true) { downloads.setMobileData(true) }
            }
        }
        picked?.let { choosing ->
            item("picked") {
                val every = (coming + here.flatMap { it.items }).map { it.id }.toSet()
                Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.SpaceBetween) {
                    WordButton(if (choosing.size == every.size) tr("Clear") else tr("Select all")) { picked = if (choosing.size == every.size) emptySet() else every }
                    WordButton(tr("Delete"), danger = true, enabled = choosing.isNotEmpty()) {
                        val words = if (choosing.size == 1) tr("Delete") else tr("Delete {count} downloads", "count" to choosing.size)
                        Says.ask(Question(words, "", words, danger = true) { delete(choosing.toList()); picked = null })
                    }
                }
            }
        }
        if (empty) item("empty") {
            Nothing("arrow.down.circle", tr("No downloads yet"), text = tr("Download a movie or episode and it will appear here with its progress and offline status."), action = tr("nav.discover")) { way.turn(PhoneTab.Discover) }
        }
        if (coming.isNotEmpty()) {
            item("coming") { Head(tr("Downloading")) }
            items(coming, key = { it.id }) { row(it) }
        }
        if (films.isNotEmpty()) {
            item("films") { Head(tr("Movies")) }
            items(films, key = { it.id }) { row(it) }
        }
        for (show in shows) {
            item("show:" + show.id) { Head(show.items[0].name) { open(show.items[0]) } }
            items(show.items, key = { it.id }) { row(it) }
        }
        // What an unreadable list left behind: all that is known of it is its name, so the primary alone sees it.
        val left = if (primary) downloads.place.left(center.all.value) else emptyList()
        if (left.isNotEmpty() && picked == null) {
            item("left") { Head(tr("Other files")) }
            items(left, key = { "left:" + it.name }) { file ->
                fun remove() {
                    scope.launch {
                        for (f in file.files) downloads.fetcher.delete(f.path)
                        downloads.place.forgetAside(center.all.value)
                        picked = emptySet()
                        picked = null
                    }
                }
                Swiped(true, ::remove) { Row(Modifier.fillMaxWidth().padding(horizontal = Theme.inset), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(file.name, style = Type.headline, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(size(file.bytes), color = Theme.inkMuted, style = Type.footnote)
                    }
                    WordButton(tr("Delete"), danger = true) { remove() }
                } }
            }
        }
        if (!empty) item("room") {
            Text(
                tr("{used} used, {free} free", "used" to size(downloads.used), "free" to size(free)),
                Modifier.fillMaxWidth().padding(vertical = 12.dp), Theme.inkMuted, style = Type.footnote, textAlign = TextAlign.Center,
            )
        }
    }
}

/** A swipe to the start deletes; under the row stands what it will do. */
@Composable
private fun Swiped(enabled: Boolean, delete: () -> Unit, content: @Composable () -> Unit) {
    val state = rememberSwipeToDismissBoxState()
    LaunchedEffect(state.currentValue) {
        if (state.currentValue == SwipeToDismissBoxValue.EndToStart) {
            delete()
            state.reset()
        }
    }
    SwipeToDismissBox(
        state,
        backgroundContent = {
            if (state.dismissDirection == SwipeToDismissBoxValue.EndToStart) Box(Modifier.fillMaxSize().background(Theme.danger).padding(horizontal = Theme.inset), Alignment.CenterEnd) {
                Text(tr("Delete"), color = Color.White, style = Type.headline)
            }
        },
        enableDismissFromStartToEnd = false,
        gesturesEnabled = enabled,
    ) { Box(Modifier.fillMaxWidth().background(Color.Black)) { content() } }
}

@Composable
private fun Head(name: String, open: (() -> Unit)? = null) = Row(
    (if (open != null) Modifier.press(go = open) else Modifier).padding(horizontal = Theme.inset).heightIn(min = 44.dp).semantics { heading() },
    Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
) {
    Text(name, style = Type.title3)
    if (open != null) Symbol("chevron.forward", size = 18.dp, tint = Theme.inkMuted)
}
