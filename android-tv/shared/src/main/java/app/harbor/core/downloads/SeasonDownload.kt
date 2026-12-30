package app.harbor.core.downloads

import app.harbor.core.base.tr
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import java.io.File

/** What saving a season asks of the app. */
interface SeasonHost {
    /** The profile that is on. */
    val who: String?
    /** Every source of the season's first episode. */
    suspend fun sources(): List<ScoredStream>
    /** A debrid service is connected. */
    suspend fun hasServices(): Boolean
    /** The name of the episode's file in the pack, as the service gives it; throws where it gives none. */
    suspend fun fileName(pack: ParsedStream, episode: EpisodeHint): String?
    /** The episode's own best source, or null. */
    suspend fun bestSource(episode: Video): ScoredStream?
}

/** A season saved from one torrent that holds it, or an episode at a time where there is none (season-download.ts, play-picker.tsx). */
class SeasonDownload(
    private val host: SeasonHost,
    private val center: DownloadCenter,
    private val title: Meta,
    private val season: List<Video>,
    private val scope: CoroutineScope,
) {
    data class State(
        val packs: List<ScoredStream>? = null,
        /** There were sources, but of single episodes only. */
        val others: Boolean = false,
        val loading: Boolean = false,
        /** The pack being taken apart, and those that were. */
        val working: ParsedStream? = null,
        val taken: Set<ParsedStream> = emptySet(),
        val note: String? = null,
        val each: Boolean = false,
    )

    private val state = MutableStateFlow(State())
    val shown: StateFlow<State> = state.asStateFlow()
    private var work: Job? = null

    private val number: Int? get() = season.firstOrNull()?.season

    suspend fun load() {
        if (state.value.loading) return
        state.update { it.copy(loading = true) }
        try {
            val all = host.sources()
            state.update { it.copy(packs = all.filter { s -> SeasonPack.isPack(s.parsed, number) }, others = all.isNotEmpty()) }
        } finally {
            state.update { it.copy(loading = false) }
        }
    }

    fun stop() {
        work?.cancel()
        state.update { it.copy(working = null, each = false, note = null) }
    }

    /** The addons and services asked are those of the profile that is on: with another one the rest is left. */
    private fun isStill(who: String?): Boolean {
        if (host.who != who) stop()
        return host.who == who
    }

    private fun left(): List<Video> = SeasonPack.pending(season, title.id, center.items()) { File(it.path).exists() }

    fun take(pack: ParsedStream) {
        val now = state.value
        if (now.working != null || now.each || pack in now.taken) return
        val episodes = left()
        if (episodes.isEmpty()) return state.update { it.copy(note = tr("These episodes are already downloading.")) }
        state.update { it.copy(working = pack, note = null) }
        val who = host.who
        work = scope.launch {
            val r = fetch(pack, episodes, who)
            if (!isStill(who)) return@launch
            val note = if (r.queued == 0) tr("No downloadable episode files were found in this season package. Pick another package.")
            else if (r.failed > 0) tr("Queued {queued} of {total} episodes. Harbor could not match every episode in this package.", "queued" to r.queued, "total" to r.total)
            else tr("Queued {queued} of {total} episodes.", "queued" to r.queued, "total" to r.total)
            state.update { it.copy(working = null, taken = if (r.queued > 0) it.taken + pack else it.taken, note = note) }
        }
    }

    private suspend fun inPairs(episodes: List<Video>, one: suspend (Video) -> Unit) = coroutineScope {
        val two = Semaphore(2)
        for (v in episodes) launch { two.withPermit { one(v) } }
    }

    private suspend fun fetch(s: ParsedStream, episodes: List<Video>, who: String?): SeasonResult {
        var queued = 0
        if (host.hasServices() && isStill(who)) {
            val pack = SeasonPack.source(s)
            inPairs(episodes) { v ->
                if (!isStill(who)) return@inPairs
                val name = try {
                    host.fileName(pack, EpisodeHint(v.season, v.episode))
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    return@inPairs
                }
                if (isStill(who) && SeasonPack.matches(name, v) && center.add(title, v, v.id, pack, auto = true) != null) queued++
            }
        }
        return SeasonResult(episodes.size, queued, episodes.size - queued)
    }

    /** No pack: each episode's own best source. */
    fun takeEach() {
        if (state.value.working != null || state.value.each) return
        val episodes = left()
        if (episodes.isEmpty()) return state.update { it.copy(note = tr("These episodes are already downloading.")) }
        state.update { it.copy(each = true, note = tr("Checking {total} episodes for sources.", "total" to episodes.size)) }
        val who = host.who
        work = scope.launch {
            var done = 0
            var queued = 0
            inPairs(episodes) { v ->
                if (!isStill(who)) return@inPairs
                val s = host.bestSource(v)
                if (s != null && isStill(who) && center.add(title, v, v.id, s.parsed, BestDownload.label(s.parsed), auto = true) != null) queued++
                done++
                if (isStill(who)) state.update { it.copy(note = tr("Checked {done} of {total} episodes.", "done" to done, "total" to episodes.size)) }
            }
            if (!isStill(who)) return@launch
            val note = if (queued == 0) tr("No source was found for any of these episodes. Try refreshing or another addon.")
            else tr("Queued {queued} of {total} episodes.", "queued" to queued, "total" to episodes.size)
            state.update { it.copy(each = false, note = note) }
        }
    }
}

/** What a press on a download button does, wherever it stands (DownloadPress.swift). */
object DownloadPress {
    /** Pick: the sources, to save from. ShowSaved: the Downloads page. */
    enum class Press { Cancel, Retry, ShowSaved, Pick }

    fun press(item: DownloadItem?, canRetry: Boolean): Press = when (item?.status) {
        DownloadItem.Status.downloading, DownloadItem.Status.paused -> Press.Cancel
        DownloadItem.Status.error, DownloadItem.Status.interrupted -> if (canRetry) Press.Retry else Press.Pick
        DownloadItem.Status.done -> Press.ShowSaved
        else -> Press.Pick
    }
}
