package app.harbor.phone.pages.library

import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.tracking.Letterboxd
import app.harbor.core.tracking.PublicMetaLists
import app.harbor.core.tracking.SimklLists
import app.harbor.core.tracking.TrackedTitle
import app.harbor.core.tracking.TrackerLists
import app.harbor.phone.base.LibraryTab
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.look.Failed
import app.harbor.phone.look.Failure
import app.harbor.phone.look.LineWaiting
import app.harbor.phone.look.LineWords
import app.harbor.phone.look.ListHead
import app.harbor.phone.look.Missing
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.TitleRow
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.title.quietly
import app.harbor.tv.Addon
import app.harbor.tv.Meta
import app.harbor.tv.Tracker
import kotlinx.coroutines.launch

class TrackerRow(val meta: Meta, val trailing: String? = null)

class TrackerSection(val name: String, val rows: List<TrackerRow>)

private fun row(x: TrackedTitle) = TrackerRow(x.meta, if (x.progress > 0) "${x.progress} / ${x.total ?: "?"}" else null)

private fun section(name: String, of: List<TrackedTitle>) = TrackerSection(name, of.map(::row))

/** One tracker's lists for My Library. What was last read stays shown while it is read again or can't be. */
@Stable
class TrackerListModel(
    val tab: LibraryTab,
    private val profile: String,
    private val lists: TrackerLists,
    private val publicMeta: PublicMetaLists?,
    /** The Stremboxd addon in use; null where there is none. */
    private val letterboxd: () -> Addon?,
) {
    var sections by mutableStateOf<List<TrackerSection>?>(null)
        private set
    var failed by mutableStateOf(false)
        private set

    val name: String
        get() = when (tab) {
            LibraryTab.Trakt -> "Trakt"
            LibraryTab.AniList -> "AniList"
            LibraryTab.Mal -> "MyAnimeList"
            LibraryTab.Simkl -> "Simkl"
            LibraryTab.PublicMeta -> "PublicMetaDB"
            LibraryTab.Letterboxd -> "Letterboxd"
            LibraryTab.Saved -> tr("Watchlist")
            LibraryTab.History -> tr("History")
        }

    val connected: Boolean
        get() = when (tab) {
            LibraryTab.Trakt -> lists.connected(Tracker.Trakt)
            LibraryTab.AniList -> lists.connected(Tracker.AniList)
            LibraryTab.Mal -> lists.connected(Tracker.Mal)
            LibraryTab.Simkl -> lists.connected(Tracker.Simkl)
            LibraryTab.PublicMeta -> publicMeta != null
            LibraryTab.Letterboxd -> letterboxd() != null
            LibraryTab.Saved, LibraryTab.History -> false
        }

    /** What stands where there is nothing to list. */
    val empty: String
        get() = when {
            tab != LibraryTab.Letterboxd -> tr("Nothing here yet.")
            letterboxd()?.let(Letterboxd::watchlist) == null -> tr("Your stremboxd.com address has no watchlist.")
            else -> tr("Your Letterboxd watchlist is empty.")
        }

    /** The films on the address's watchlist; none where it has no such list. */
    private suspend fun watchlist(): List<TrackerRow> {
        val a = letterboxd() ?: return emptyList()
        return Letterboxd.films(a).map { TrackerRow(Meta(id = it._id, type = it.type, name = it.name, poster = it.poster)) }
    }

    suspend fun load() {
        if (!connected) {
            sections = null
            return
        }
        if (tab == LibraryTab.Simkl && sections == null) lists.simklKept()?.let { sections = simkl(it) }
        val got = quietly { read() }
        failed = got == null
        if (got != null) sections = got.filter { it.rows.isNotEmpty() }
    }

    private fun simkl(all: SimklLists) =
        listOf(section(tr("Movies"), all.movies), section(tr("Shows"), all.shows), section(tr("Anime"), all.anime)).filter { it.rows.isNotEmpty() }

    private suspend fun read(): List<TrackerSection> = when (tab) {
        LibraryTab.Trakt -> lists.trakt().let { listOf(section(tr("Watchlist"), it.watchlist), section(tr("History"), it.history)) }
        LibraryTab.Simkl -> simkl(lists.simkl())
        LibraryTab.Mal, LibraryTab.AniList -> lists.anime(if (tab == LibraryTab.Mal) Tracker.Mal else Tracker.AniList)
            .map { section(it.status?.let { status -> tr(status.label) } ?: it.name, it.items) }
        LibraryTab.PublicMeta -> publicMeta!!.let { p -> p.lists(profile, anew = true).map { l -> TrackerSection(l.name, p.items(profile, l.id).map { TrackerRow(it.meta) }) } }
        LibraryTab.Letterboxd -> listOf(TrackerSection(tr("Watchlist"), watchlist()))
        LibraryTab.Saved, LibraryTab.History -> emptyList()
    }
}

@Composable
fun TrackerListPage(model: TrackerListModel) {
    val way = LocalWay.current
    LaunchedEffect(model) { model.load() }
    val sections = model.sections
    PageFrame(model.name, spacing = 0.dp, again = { model.load() }) {
        when {
            !model.connected -> item(key = "none") {
                Nothing("person.badge.key", tr("Not connected"), action = tr("Connect {service}", "service" to model.name)) { way.settings = SettingsOpening("trackers") }
            }
            sections == null && model.failed -> item(key = "failed") { Retry(model) }
            sections == null -> items(6, key = { "wait-$it" }) { LineWaiting() }
            else -> {
                if (model.failed) item(key = "old") { Again(model) }
                if (sections.isEmpty()) item(key = "empty") { Nothing("bookmark", model.empty) }
                sections.forEachIndexed { n, section ->
                    item(key = "head-$n") { ListHead(section.name) }
                    itemsIndexed(section.rows, key = { i, r -> "$n-$i-${r.meta.id}" }) { _, r ->
                        TitleRow(r.meta, "tracker-${model.tab}-$n", line = LineWords.of(r.meta), trailing = r.trailing)
                    }
                }
            }
        }
    }
}

@Composable
private fun Retry(model: TrackerListModel) {
    val scope = rememberCoroutineScope()
    Failed(Failure.Unreachable) { scope.launch { model.load() } }
}

@Composable
private fun Again(model: TrackerListModel) {
    val scope = rememberCoroutineScope()
    Missing(tr("Couldn't load this page")) { scope.launch { model.load() } }
}
