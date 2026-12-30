package app.harbor.phone.pages.settings

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.base.trCount
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadWords
import app.harbor.core.usage.DeleteWatched
import app.harbor.core.usage.StorageRules
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.*
import app.harbor.phone.usage.Sizes
import app.harbor.phone.usage.StorageDesk
import app.harbor.phone.usage.StoragePart
import app.harbor.phone.usage.savedFilms
import kotlinx.coroutines.launch

/** So many titles stand on the page itself, the rest behind "See all". */
internal const val FEW = 6

private val limits = listOf(5, 10, 20, 50, 100, 200)

/** What is kept on this phone, what of it can go, and what goes by itself. */
@Composable
internal fun StoragePage() {
    val context = LocalContext.current
    val way = LocalWay.current
    val nav = LocalSettingsNav.current
    val parts = LocalApp.current ?: return
    val me = parts.app.active?.syncId ?: return
    val desk = parts.storage
    val downloads = remember { PhoneDownloads.get(context) }
    val all by downloads.center.all.collectAsState()
    val items = remember(all, downloads.owner) { downloads.center.items() }
    val saved = remember(items) { savedFilms(items) }
    val size = sizes()
    // Downloads are never ticked by the page itself.
    var ticked by remember { mutableStateOf(setOf(StoragePart.pictures, StoragePart.lists, StoragePart.temporary)) }
    var clearing by remember { mutableStateOf(false) }
    var rule by remember(me) { mutableStateOf(desk.rule(me)) }
    LaunchedEffect(saved.size, all.size) { desk.measure() }
    LaunchedEffect(me) { desk.note() }

    fun amount(p: StoragePart): Long = if (p == StoragePart.downloads) items.sumOf { it.here } else desk.sizes?.of?.get(p) ?: 0
    val others = desk.sizes?.others ?: 0
    // All of it at once, or the ring would shrink to its first part and grow again.
    val known = desk.sizes != null
    fun said(p: StoragePart): String = if (known || p == StoragePart.downloads) size(amount(p)) else ""

    SetPage(tr("Storage")) {
        Ring(
            if (!known) emptyList() else listOf(
                RingPart(RingColours.download, amount(StoragePart.downloads), StoragePart.downloads in ticked),
                RingPart(RingColours.pictures, amount(StoragePart.pictures), StoragePart.pictures in ticked),
                RingPart(RingColours.lists, amount(StoragePart.lists), StoragePart.lists in ticked),
                RingPart(RingColours.temporary, amount(StoragePart.temporary), StoragePart.temporary in ticked),
                RingPart(RingColours.others, others, false), RingPart(RingColours.settings, amount(StoragePart.settings), false),
            ),
            if (known) size(StoragePart.entries.sumOf(::amount) + others) else "", desk.sizes?.let { tr("{size} still free", "size" to size(it.free)) },
        )
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            SetGroup {
                @Composable fun part(p: StoragePart, colour: Color, words: String) {
                    RingLine(colour, words, said(p), p in ticked) { on -> ticked = if (on) ticked + p else ticked - p }
                    SetBetween()
                }
                part(StoragePart.downloads, RingColours.download, tr("Downloads"))
                part(StoragePart.pictures, RingColours.pictures, tr("Pictures"))
                part(StoragePart.lists, RingColours.lists, tr("Lists and pages"))
                part(StoragePart.temporary, RingColours.temporary, tr("Temporary files"))
                if (others > 0) { RingLine(RingColours.others, tr("Other files"), size(others), ticks = true); SetBetween() }
                RingLine(RingColours.settings, tr("Settings are always kept"), said(StoragePart.settings), ticks = true)
            }
            val goes = ticked.sumOf(::amount)
            GlassButton(if (known) tr("Clear {size}", "size" to size(goes)) else tr("Clear"), Modifier.fillMaxWidth().padding(horizontal = 16.dp), danger = true, enabled = known && goes > 0, busy = clearing) {
                val which = ticked
                suspend fun clear() {
                    clearing = true
                    val left = if (StoragePart.downloads in which) desk.delete(items.map { it.id }).message else null
                    val ok = desk.clear(which - StoragePart.downloads)
                    clearing = false
                    ticked = ticked - StoragePart.downloads
                    if (left != null) Says.say(left, "trash") else if (ok) Says.say(tr("Cleared"), "checkmark") else Says.say(tr("Could not clear this cache. Try again."), "exclamationmark.triangle")
                }
                if (StoragePart.downloads in which && items.isNotEmpty()) Says.ask(Question(asked(items, size), "", tr("Delete"), danger = true) { clear() })
                // On its own: leaving the page must not stop it half way.
                else parts.scope.launch { clear() }
            }
            Box(Modifier.padding(horizontal = 16.dp)) { SetFoot(tr("Posters and lists are fetched again as you browse.")) }
        }
        if (saved.isNotEmpty()) {
            val titles = remember(saved) { StorageRules.titles(saved) }
            val watched = saved.filter { it.watchedAt != null }
            SetGroup(tr("Downloads, biggest first")) {
                Titles(titles.take(FEW).map { t -> items.filter { it.id in t.items } }, size)
                if (titles.size > FEW) { SetBetween(); SetLine(tr("See all"), now = "${titles.size}", opens = true) { nav.push(Stop.Own { AllDownloads() }) } }
                if (watched.isNotEmpty()) {
                    SetBetween()
                    SetLine(tr("Delete what I've watched"), now = size(watched.sumOf { it.bytes }), danger = true) {
                        val which = watched.mapTo(HashSet()) { it.id }
                        desk.ask(items.filter { it.id in which }, size)
                    }
                }
            }
        }
        SetGroup(foot = tr("Only downloads this profile saved go by themselves.")) {
            SetPicker(tr("Delete by itself after watching"), listOf(tr("Never") to DeleteWatched.never, tr("At once") to DeleteWatched.now, tr("After a day") to DeleteWatched.day, tr("After a week") to DeleteWatched.week), rule) { to ->
                val now = desk.goesNow(me, to)
                fun turn() { rule = to; desk.rule(me, to) }
                if (now.isEmpty()) turn()
                else Says.ask(Question(tr("Delete by itself after watching"), tr("{size} you have already watched goes now.", "size" to size(now.sumOf { it.bytes })), tr("Delete"), danger = true) {
                    turn(); desk.delete(now.map { it.id }).message?.let { Says.say(it, "trash") }
                })
            }
        }
        SetGroup {
            SetPicker(tr("Limit for all downloads"), listOf(tr("No limit") to null) + limits.map { Sizes.gigabytes(it) to it }, downloads.limitGigabytes) { downloads.limit(it) }
            SetBetween()
            SetSwitch(tr("Use mobile data"), downloads.usesMobileData) { downloads.setMobileData(it) }
            SetBetween()
            SetLine(tr("Downloads"), opens = true) { way.turn(PhoneTab.Library, Page.Downloads) }
        }
    }
}

private fun asked(items: List<DownloadItem>, size: (Long) -> String): String = trCount("Delete {n} downloads, {size}?", items.size, "size" to size(items.sumOf { it.here }))

/** Asks, and deletes them on a yes. */
private fun StorageDesk.ask(items: List<DownloadItem>, size: (Long) -> String) =
    Says.ask(Question(asked(items, size), "", tr("Delete"), danger = true) { delete(items.map { it.id }).message?.let { Says.say(it, "trash") } })

/** The downloads of each title: one alone plays or goes from its menu, several open. */
@Composable
private fun ColumnScope.Titles(all: List<List<DownloadItem>>, size: (Long) -> String) {
    val nav = LocalSettingsNav.current
    all.forEachIndexed { i, films ->
        key(films[0].titleId) {
            if (i > 0) SetBetween()
            val d = films[0]
            val watched = films.count { it.watchedAt != null }
            val under = DownloadWords.joined(listOf(
                if (d.season != null) trCount("{n} episodes", films.size) else null,
                if (watched == films.size) tr("Watched") else if (watched > 0) trCount("{n} watched", watched) else null,
            ))
            if (films.size == 1) OneDownload(d, size, alone = true)
            else ArtLine(d.poster, d.name, under.ifEmpty { null }, size(films.sumOf { it.bytes }), Modifier.press(to = 0.98f) { nav.push(Stop.Own { TitleDownloads(d.titleId, d.name) }) }, opens = true)
        }
    }
}

@Composable
private fun OneDownload(d: DownloadItem, size: (Long) -> String, alone: Boolean) {
    val context = LocalContext.current
    val way = LocalWay.current
    val desk = LocalApp.current?.storage ?: return
    val downloads = remember { PhoneDownloads.get(context) }
    val under = DownloadWords.joined(listOf(if (alone) DownloadWords.episode(d) else d.label?.split(" · ")?.firstOrNull(), if (d.watchedAt != null) tr("Watched") else null))
    MenuButton({
        val can = downloads.center.can(d)
        listOfNotNull(
            MenuItem.Deed(tr("Play"), "play") { way.settings = null; downloads.play?.invoke(d, false) }.takeIf { can.play },
            MenuItem.Deed(tr("Delete"), "trash", danger = true) { desk.ask(listOf(d), size) }.takeIf { can.delete },
        )
    }, null, Modifier.fillMaxWidth()) {
        ArtLine(d.poster, DownloadWords.name(d, alone), under.ifEmpty { null }, size(d.bytes))
    }
}

@Composable
private fun saved(): List<DownloadItem> {
    val context = LocalContext.current
    val downloads = remember { PhoneDownloads.get(context) }
    val all by downloads.center.all.collectAsState()
    return remember(all, downloads.owner) { downloads.center.items().filter { it.status == DownloadItem.Status.done } }
}

@Composable
private fun AllDownloads() {
    val items = saved()
    val size = sizes()
    SetPage(tr("Downloads, biggest first")) {
        SetGroup { Titles(StorageRules.titles(savedFilms(items)).map { t -> items.filter { it.id in t.items } }, size) }
    }
}

/** The episodes of a show, or a film saved more than once. */
@Composable
private fun TitleDownloads(id: String, name: String) {
    val nav = LocalSettingsNav.current
    val here = LocalStop.current
    val desk = LocalApp.current?.storage ?: return
    val items = saved().filter { it.titleId == id }.sortedWith(compareBy({ it.season ?: 0 }, { it.episode ?: 0 }))
    val size = sizes()
    if (items.isEmpty()) LaunchedEffect(Unit) { nav.back(here) }
    SetPage(name) {
        if (items.isEmpty()) return@SetPage
        SetGroup {
            items.forEachIndexed { i, d -> key(d.id) { if (i > 0) SetBetween(); OneDownload(d, size, alone = false) } }
        }
        SetGroup {
            val watched = items.filter { it.watchedAt != null }
            if (watched.isNotEmpty() && watched.size < items.size) {
                SetLine(tr("Delete what I've watched"), now = size(watched.sumOf { it.bytes }), danger = true) { desk.ask(watched, size) }
                SetBetween()
            }
            SetLine(tr("Delete"), now = size(items.sumOf { it.bytes }), danger = true) { desk.ask(items, size) }
        }
    }
}
