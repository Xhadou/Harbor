package app.harbor.phone.sources

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.debrid.DebridDesk
import app.harbor.core.debrid.DebridLibrary
import app.harbor.core.debrid.SourceServices
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.picker.AddonAnswer
import app.harbor.core.picker.AutoChoice
import app.harbor.core.picker.AutoSettle
import app.harbor.core.picker.FoundSources
import app.harbor.core.picker.PlayedSource
import app.harbor.core.picker.RankedSources
import app.harbor.core.picker.SourceShelf
import app.harbor.core.picker.StreamChoices
import app.harbor.core.picker.opensPage
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ScoredStream
import app.harbor.phone.base.AutoPick
import app.harbor.phone.base.SourcesRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** One search for a video's sources: the addons as they answer, what the profile's services add, and the list they make. */
class SourceDesk(private val center: SourceCenter) {
    var found by mutableStateOf(FoundSources())
        private set
    var failures by mutableStateOf(emptyList<AddonAnswer>())
        private set
    private var askedIds by mutableStateOf(emptyList<String>())
    val asked: Int get() = askedIds.size
    /** Those that haven't said anything yet. */
    var pending by mutableStateOf(emptyList<String>())
        private set
    /** The addon the source of last time comes from, while nothing starts because of it. */
    var awaited by mutableStateOf<String?>(null)
        private set
    /** What may start by itself, best first, once it is time to. */
    var order: List<ScoredStream> = emptyList()
        private set
    /** `order` is in place of the source of last time, whose addon hasn't answered. */
    var standsIn = false
        private set
    /** It took too long to start anything by itself: the list is the viewer's, and goes on growing. */
    var gaveUp by mutableStateOf(false)
        private set
    var done by mutableStateOf(false)
        private set
    /** Set by "Search wider" and "Show everything anyway"; the settings' own otherwise. */
    var safety by mutableStateOf<StreamChoices.Safety?>(null)
        private set

    /** Told when it gives up, and with every list that is drawn. */
    var onGaveUp: () -> Unit = {}
    var onFound: (FoundSources) -> Unit = {}

    private var streams = sortedMapOf<Int, List<AddonStream>>()
    private var services = SourceServices()
    private var request: SourcesRequest? = null
    private var usesMode = true
    private var brief: SourceBrief? = null
    /** What the services hold in their own lists, once they said so. */
    private var held: DebridDesk.Libraries? = null
    private var look: (() -> Unit)? = null
    /** Answers came that the list doesn't show yet. */
    private var owes = false

    /** Nothing starts by itself any more: the list as it is by now, and what still comes. */
    fun leaveToViewer() {
        if (gaveUp) return
        giveUp()
        look?.invoke()
    }

    private fun giveUp() { gaveUp = true; awaited = null; onGaveUp() }

    /**
     * Runs until every addon has answered. `partial`: whether the list is drawn on the way there. `balanced`:
     * whatever the profile's safety filter is. `again`: every addon is asked anew. `auto`: something is to start by
     * itself, so it ends as soon as the best can (`order`).
     */
    suspend fun run(request: SourcesRequest, partial: Boolean, balanced: Boolean = false, again: Boolean = false, auto: AutoPick? = null): Unit = coroutineScope {
        this@SourceDesk.request = request
        streams = sortedMapOf(); failures = emptyList(); order = emptyList(); owes = false; askedIds = emptyList(); pending = emptyList(); awaited = null; held = null; standsIn = false
        done = false; gaveUp = false
        // Whoever saves a file picks it by eye, or wants a whole season's: nothing is held back.
        val saving = request.download || request.season.isNotEmpty()
        if (balanced) safety = StreamChoices.Safety.balanced else if (saving) safety = StreamChoices.Safety.off
        usesMode = !balanced && !saving
        val began = now()
        val prepared = async { center.brief(request) }
        center.host.addonsKnown()
        val debrids = center.host.debrids
        val desk = debrids.current()
        val brief = prepared.await()
        this@SourceDesk.brief = brief
        services = SourceServices(desk.slugs)

        val choices = StreamChoices.of(center.host.settings)
        val all = center.host.addons
        val video = "${request.title.id}|${request.videoId}"
        val terms = SourceShelf.Terms(brief.question, all, desk.slugs, choices)
        val asked = center.asked(brief)
        val own = asked.facts?.embedded.orEmpty()
        if (again) center.shelf.drop(video) else if (own.isEmpty()) center.shelf.get(video, terms)?.let { kept ->
            streams = kept.streams.toSortedMap(); services = kept.services; failures = kept.failures; askedIds = kept.asked
            return@coroutineScope finish(auto)
        }

        val libraries = async { desk.libraries().also { held = it } }
        if (own.isEmpty()) {
            val search = center.client.answers(all, brief.question, choices, center.ahead)
            askedIds = search.asked
            pending = search.asked
            if (listen(search.answers, desk, began, partial, auto)) { libraries.cancel(); return@coroutineScope }
            // The last answers don't wait for what the services hold.
            if (owes && !libraries.isCompleted) rank()
        } else streams[0] = own
        val sources = everything
        var shown: Job? = null
        val mine = async(Dispatchers.Default) {
            val held = libraries.await()
            val query = DebridLibrary.Query.asked(asked.type, asked.id, asked.name, asked.year, asked.season, asked.episode)
            val library = desk.slugs.flatMap { DebridLibrary.streams(held.entries[it].orEmpty(), query) }
            Triple(held, library, desk.holdings(library + sources, held))
        }
        if (auto != null && !gaveUp && desk.slugs.isNotEmpty()) {
            // Asked for the list meanwhile, the viewer gets what there is.
            look = { shown = launch { rank() } }
            val (choice, list) = candidates(ranked(), auto)
            val rest = AutoSettle().restForServices(choice, list)
            if (rest != null && center.starting(list) != null && withTimeoutOrNull((rest * 1000).toLong()) { mine.await() } == null && !gaveUp) {
                order = list
                look = null
                mine.cancel(); libraries.cancel()
                return@coroutineScope
            }
        }
        val (held, library, holdings) = mine.await()
        look = null
        shown?.join()
        services = services.copy(library = library, holdings = holdings)
        debrids.note(held.troubles, desk)
        if (own.isEmpty()) center.shelf.put(SourceShelf.Kept(streams.toMap(), services, failures, askedIds), video, terms)
        finish(auto)
    }

    private suspend fun finish(auto: AutoPick?) {
        rank()
        awaited = null
        if (auto != null && !gaveUp) order = candidates(found, auto).second
        done = true
    }

    private suspend fun candidates(found: FoundSources, auto: AutoPick): Pair<AutoChoice, List<ScoredStream>> {
        val r = request
        val b = brief
        if (r == null || b == null) return AutoChoice() to emptyList()
        // What the phone can show is asked of Android the first time, which takes a moment.
        withContext(Dispatchers.Default) { center.here }
        val choice = center.choice(r, auto, center.asked(b).facts, b.names)
        return choice to withContext(Dispatchers.Default) { choice.candidates(found.playable, raw = found.unfiltered.filter { !it.stream.opensPage }) }
    }

    /** The answers as they come. True: the best of them may start already, and is first in `order`. */
    private suspend fun listen(answers: Flow<AddonAnswer>, desk: DebridDesk, began: Double, partial: Boolean, wish: AutoPick?): Boolean = coroutineScope {
        // An answer, or null to look at what there is once more.
        val events = Channel<AddonAnswer?>(Channel.UNLIMITED)
        launch { answers.collect { events.send(it) }; events.close() }
        var auto = wish
        var drawn = now() - 1
        var late: Job? = null
        val answered = mutableListOf<String>()
        var first: Double? = null
        var looked = 0
        var wake: Job? = null
        var patience = began
        var awaitedId: String? = null
        // The services still say what they hold, which takes long.
        var checking: Job? = null
        fun look(seconds: Double) {
            wake?.cancel()
            wake = launch { delay((seconds * 1000).toLong()); events.trySend(null) }
        }
        if (auto != null) launch { while (true) { delay((AutoSettle.most * 1000).toLong()); events.trySend(null) } }
        look = { events.trySend(null) }
        try {
            // Whether one of them is waited for is known before any has answered.
            if (auto?.last == true || auto?.season == true) events.trySend(null)

            for (answer in events) {
                if (answer != null) {
                    answered += answer.id
                    pending = pending - answer.id
                    if (awaitedId?.let { PlayedSource.identity(it) == PlayedSource.identity(answer.id) } == true) awaited = null
                    if (answer.failure == null) streams[answer.place] = answer.streams else failures = failures + answer
                    if (answer.streams.isEmpty() && !(gaveUp && auto != null)) { if (auto == null || first == null) continue } else if (first == null) first = now()
                }
                if (gaveUp && auto != null) {
                    auto = null
                    rank(); drawn = now()
                    continue
                }
                val pick = auto
                if (pick != null) {
                    // The last answer: everything is weighed together then.
                    if (answered.size >= askedIds.size) continue
                    val since = first?.let { now() - it }
                    if (since != null && services.slugs.isNotEmpty()) {
                        val torrents = everything.count { TorrentSource.of(it) != null }
                        if (since < AutoSettle.least) look(AutoSettle.least - since) else if (torrents != looked && checking == null) {
                            looked = torrents
                            val asks = async { desk.holdings(everything, held ?: DebridDesk.Libraries()) }
                            val said = withTimeoutOrNull(2_000) { asks.await() }
                            // A service that takes long says it later, and holds nothing up.
                            if (said != null) services = services.copy(holdings = said) else checking = launch {
                                services = services.copy(holdings = asks.await())
                                checking = null
                                events.trySend(null)
                            }
                        }
                    }
                    val now = ranked()
                    val (choice, list) = candidates(now, pick)
                    // The viewer asked for the list meanwhile, which the next look brings.
                    if (gaveUp) continue
                    val settle = AutoSettle()
                    val at = AutoSettle.Now(now() - began, first?.let { now() - it }, askedIds, answered.toList(), resumes = pick.last)
                    val verdict = settle.ready(at, choice, list)
                    if (verdict.go && center.starting(list) != null) {
                        order = list
                        standsIn = settle.lacksLast(at, choice, list)
                        return@coroutineScope true
                    }
                    val waits = settle.awaitsLast(at, choice, list)
                    if (waits) patience = now()
                    awaitedId = if (waits) choice.last?.addonId else null
                    awaited = awaitedId?.let { center.addon(it)?.name }
                    val next = verdict.again
                    if (now() - patience >= AutoSettle.most) {
                        auto = null
                        take(now)
                        giveUp()
                    } else if (next != null) look(next)
                } else if (partial || gaveUp) {
                    late?.cancel()
                    owes = true
                    if (now() - drawn > 0.25) { rank(); drawn = now() } else late = launch { delay(250); rank() }
                }
            }
            false
        } finally {
            look = null
            coroutineContext.cancelChildren()
        }
    }

    /** Checked less strictly, or not at all, from what was found already. */
    suspend fun loosen(to: StreamChoices.Safety) { safety = to; rank() }

    private val everything: List<AddonStream> get() = streams.values.flatten()

    private suspend fun rank() = take(ranked())
    private fun take(next: FoundSources) { owes = false; found = next; onFound(next) }

    private suspend fun ranked(): FoundSources {
        val r = request ?: return found
        val mine = StreamChoices.of(center.host.settings)
        val choices = safety?.let { mine.copy(safety = it) } ?: mine
        val all = everything
        val asked = brief?.let(center::asked) ?: center.asked(r)
        val services = services
        val mode = if (usesMode) center.word("streamMode") else null
        return withContext(Dispatchers.Default) { RankedSources.found(all, asked, choices, services = services, mode = mode) }
    }

    private companion object { fun now(): Double = System.nanoTime() / 1e9 }
}
