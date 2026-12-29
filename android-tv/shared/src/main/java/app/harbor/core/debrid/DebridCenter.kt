package app.harbor.core.debrid

import app.harbor.core.base.tr
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ParsedStream
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update

/**
 * The debrid services of the profile that is on, and what the lists of sources ask of them.
 * Called from the main thread, like everything that holds state for the pages.
 */
class DebridCenter(
    /** Lasts as long as the app, on the main thread and supervised: what a service is told goes on when its page is closed. */
    private val app: CoroutineScope,
    /** The profile that is on, by its sync id. */
    private val active: () -> String?,
    /** The key the active profile uses, by the setting it is in (`DebridSlug.keyField`): its own or the primary profile's. */
    private val keyInUse: suspend (field: String) -> String?,
    private val torrents: () -> TorrentRules = { TorrentRules() },
    private val deskFor: (Map<DebridSlug, String>) -> DebridDesk,
) {
    constructor(app: CoroutineScope, active: () -> String?, keyInUse: suspend (field: String) -> String?, http: DebridHttp) :
        this(app, active, keyInUse, deskFor = { DebridDesk(it, http) })

    /** By the keys as they stood when something last asked; `current()` looks again. */
    var desk = DebridDesk()
        private set
    private var keys: Map<DebridSlug, String> = emptyMap()

    /** The services that couldn't be asked what they hold, the last time a list was made. */
    val troubles: StateFlow<List<DebridDesk.Trouble>> get() = troublesNow
    private val troublesNow = MutableStateFlow<List<DebridDesk.Trouble>>(emptyList())

    /** Torrents a service was told to fetch, and the one it is being told of. */
    val queued: StateFlow<Set<String>> get() = queuedNow
    private val queuedNow = MutableStateFlow<Set<String>>(emptySet())
    val sending: StateFlow<String?> get() = sendingNow
    private val sendingNow = MutableStateFlow<String?>(null)

    /** The services' own failures in a row: two, and it is said that they are down. */
    var failures = 0

    suspend fun current(): DebridDesk {
        val profile = active() ?: return DebridDesk()
        val now = DebridSlug.entries.mapNotNull { slug -> keyInUse(slug.keyField)?.let { slug to it } }.toMap()
        if (now == keys || active() != profile) return desk
        keys = now
        desk = deskFor(now)
        troublesNow.value = emptyList()
        queuedNow.value = emptySet()
        failures = 0
        return desk
    }

    /** Which services couldn't say what they hold, unless the keys changed since they were asked. */
    fun note(found: List<DebridDesk.Trouble>, of: DebridDesk) { if (of === desk) troublesNow.value = found }

    // Told to fetch

    fun canQueue(s: ParsedStream): Boolean = desk.fetcher != null && s.infoHash != null && s.url.isNullOrEmpty() && !SourceRoute.isHeld(s, desk.slugs)

    fun isQueued(s: ParsedStream): Boolean = s.infoHash?.lowercase() in queued.value

    /** What to say of it, and whether the service refused. */
    data class Queued(val words: String, val refused: Boolean)

    /** Null where there was nothing to ask, or something is being asked already. */
    suspend fun queue(s: ParsedStream): Queued? = app.async {
        val desk = current()
        val service = desk.fetcher
        val hash = s.infoHash?.lowercase()
        if (service == null || hash == null || hash in queued.value || !sendingNow.compareAndSet(null, hash)) return@async null
        try {
            service.queue(hash)
            // The keys may have changed meanwhile: the others' services weren't told.
            if (desk === this@DebridCenter.desk) queuedNow.update { it + hash }
            Queued(tr("Queued on {provider}", "provider" to service.name), refused = false)
        } catch (f: DebridFailure) {
            Queued(tr(DebridWords.key(f.code)), refused = true)
        } finally {
            sendingNow.value = null
        }
    }.await()

    // A link

    /**
     * To play a torrent. `again`: the link given before didn't play. Without a service there is none:
     * a phone has no torrents from other viewers.
     */
    suspend fun open(s: ParsedStream, episode: EpisodeHint?, again: Boolean = false): DebridDesk.Linked {
        val desk = current()
        if (desk.isEmpty) throw NoService()
        if (again) desk.forget(s, episode)
        return desk.link(s, episode).also { failures = 0 }
    }

    /** For a download; null where it would come from peers. */
    suspend fun downloadLink(s: ParsedStream, held: Boolean, episode: EpisodeHint?): DebridLink? {
        val desk = current()
        if (SourceRoute.ofDownload(s, held, desk.slugs, torrents()) !is SourceRoute.Services) return null
        return desk.link(s, episode).link
    }

    /** The profile has no debrid service. */
    class NoService : Exception("no debrid service") {
        val words: String get() = tr("Add a debrid provider in Settings first.")
    }
}

/**
 * No service gave a link. Their own trouble may pass in a moment, so the same is asked again a few
 * times; twice in a row over, and they are said to be down (use-pick-handler.ts). One for each film played.
 */
class ServiceTrouble(private val center: DebridCenter) {
    sealed interface Step {
        /** Harbor chose the source, so it chooses another. */
        data object TryAnother : Step
        data class AskAgain(val afterMs: Long) : Step
        data class Say(val words: String, val down: Boolean) : Step
    }

    private var refusals = 0

    /** A film plays: what was refused before counts no more. */
    fun plays() { refusals = 0 }

    /** `auto`: the source wasn't picked by hand. */
    fun refused(r: DebridDesk.Refused, auto: Boolean): Step {
        if (auto) return Step.TryAnother
        if (r.isOutage && refusals < 4) {
            refusals += 1
            return Step.AskAgain(1500L * refusals)
        }
        refusals = 0
        center.failures = if (r.isOutage) center.failures + 1 else 0
        return Step.Say(tr(DebridWords.key(r.code)), down = center.failures >= 2)
    }
}
