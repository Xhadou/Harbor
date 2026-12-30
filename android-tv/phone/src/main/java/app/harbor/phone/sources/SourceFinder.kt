package app.harbor.phone.sources

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.core.picker.PickTrouble
import app.harbor.core.picker.StreamChoices
import app.harbor.core.picker.TableSource
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ScoredStream
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.look.Says
import app.harbor.tv.Meta
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** A search for a video's sources and what is shown of it meanwhile (PickerPage on the Mac). */
class SourceFinder(val request: SourcesRequest, private val center: SourceCenter) {
    enum class Stage {
        /** Something is to start by itself. */
        Looking,
        List,
        /** Nobody to ask for a source. */
        Nobody,
    }

    val desk = SourceDesk(center)
    val state = PickerState(center)
    var meta by mutableStateOf<Meta?>(null)
        private set
    var stage by mutableStateOf(if (request.auto == null) Stage.List else Stage.Looking)
        private set
    var rows by mutableStateOf(emptyList<TableSource>())
        private set
    var best by mutableStateOf<String?>(null)
        private set
    /** Everybody has answered, and what they said is in the rows: only then can there be none. */
    var over by mutableStateOf(false)
        private set
    val none: Boolean get() = over && rows.isEmpty()
    /** Why the source pressed last can't be opened, as a code of `PickTrouble`. */
    var trouble by mutableStateOf<String?>(null)
        private set
    /** The same in words, of one that was to be saved. */
    var refused by mutableStateOf<String?>(null)
        private set
    /** Turned to search once more, with every addon asked anew. */
    var turn by mutableStateOf(0)

    val filled: SourcesRequest get() = request.filled(meta)

    /** Runs until every addon has answered. `plays`: what starts by itself, where something is to. */
    suspend fun search(plays: (ScoredStream, List<ScoredStream>) -> Unit = { _, _ -> }): Unit = coroutineScope {
        val again = turn > 0
        val auto = if (again) null else request.auto
        over = false
        if (again) stage = Stage.List
        desk.onGaveUp = { change(asked = true); stage = Stage.List }
        val details = launch { center.meta(request.title)?.let { meta = it } }
        desk.run(request, partial = auto == null, again = again, auto = auto)
        // The player takes the episodes from there; a title nobody describes isn't waited for long.
        withTimeoutOrNull(4_000) { details.join() }
        details.cancel()
        if (auto != null && !desk.gaveUp) center.starting(desk.order)?.let { (pick, others) -> plays(pick, others); return@coroutineScope }
        // It was to start and nothing could: the list then, whole.
        if (!desk.done) desk.run(request, partial = true)
        if (!again && !request.download) prepare()
        state.read(desk, filled)
        change(asked = false)
        over = true
        val saved = center.host.downloads?.saved(request.title.id, request.videoId) != null
        stage = ends(desk.found.raw, saved, center.findsNothing, center.mayAddAddons)
    }

    /** Links to the first of what the services hold, where the profile wants Play to be quick. */
    private fun prepare() {
        val desk = center.host.debrids.desk
        if (!center.flag("instantPlaybackPreparation") || desk.isEmpty) return
        val at = center.asked(filled)
        val hint = if (request.title.isFilm) null else EpisodeHint(at.season, at.episode)
        val list = this.desk.found.playable.map { it.parsed }
        center.scope.launch { desk.prepare(list, hint) }
    }

    /** The viewer picks after all: what there is by now, while the rest still comes. */
    fun leaveToViewer() = desk.leaveToViewer()

    /** `asked`: by the viewer, so rows that were held give way. */
    fun change(asked: Boolean) {
        state.refresh(desk, filled, asked)
        // While somebody is among them the first one stays the first.
        val top = (if (state.holding && !asked) state.rows.firstOrNull { it.id == best }?.source else null) ?: match
        val now = SourceOrder.bestFirst(state.rows, top, state.sort)
        rows = now.rows
        best = now.best
    }

    /** What was found has changed: read off the main thread, then shown. */
    suspend fun take() { state.read(desk, filled); change(asked = false) }

    /** The best match is one this phone can show, where there is one. */
    private val match: ScoredStream? get() {
        val first = desk.found.primary ?: return null
        val here = center.here ?: return first
        return if (here.check(first.parsed).plays) first else desk.found.all.firstOrNull { here.check(it.parsed).plays } ?: first
    }

    fun loosen(to: StreamChoices.Safety) { center.scope.launch { desk.loosen(to); state.read(desk, filled); change(asked = true) } }

    fun clearFilters() {
        state.addon = null
        state.filters = emptyMap()
        change(asked = true)
    }

    /** Whether it may be opened; what is wrong with it stands over the list otherwise. */
    fun allows(s: TableSource): Boolean {
        val code = PickTrouble.code(s.source.stream, services = !center.host.debrids.desk.isEmpty, peers = false)
        trouble = code
        refused = null
        return code == null
    }

    /** Whether it is being saved; the list says why where it isn't. */
    fun saves(s: ScoredStream): Boolean {
        val downloads = center.host.downloads ?: return false
        val r = filled
        val why = downloads.save(r.title, r.episode, r.videoId, s.parsed)
        refused = why
        if (why == null) Says.say(tr("Added to downloads"), "arrow.down")
        return why == null
    }

    companion object {
        /** Where a search that started nothing ends. */
        fun ends(raw: Int, saved: Boolean, findsNothing: Boolean, mayAdd: Boolean): Stage = if (raw == 0 && !saved && findsNothing && mayAdd) Stage.Nobody else Stage.List
    }
}
