package app.harbor.core.downloads

import app.harbor.core.base.tr
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.SourceDescription
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID

/** What the downloads leave to the app they run in. */
interface DownloadHost {
    /** The profile that is on, by its sync id. Null for a child or nobody: nothing is saved for one, nor shown to one. */
    val owner: String?
    val place: DownloadPlace
    val fetcher: FetchesFiles
    val way: StateFlow<DownloadNet.Way>
    /** What the phone would make free for something the person asked for. */
    fun free(): Long

    /**
     * Where the file is for now, and what to ask it with. A torrent is the profile's debrid service's link (there is no
     * torrent engine). `headers` are what its addon said, while they are still in memory.
     */
    suspend fun address(item: DownloadItem, headers: Map<String, String>): Pair<String, Map<String, String>> =
        (item.source.url ?: throw DownloadCenter.Trouble.NoSource()) to headers

    /** A link that ran out is forgotten, so the service is asked for a new one. */
    suspend fun forgetLink(item: DownloadItem) {}

    /** The title's sources asked afresh with its owner's addons and services. */
    suspend fun sources(item: DownloadItem): List<AddonStream>

    /** Whether one that began by itself fits under the viewer's limit for all downloads. `used`: what the others take. */
    fun fits(item: DownloadItem, used: Long): Boolean = true

    /** The file the player has open, if it is one of this phone's. */
    val playing: String? get() = null

    /** What else went wrong, in words. What the system says of itself can hold an address. */
    fun words(error: Throwable): String = when (error) {
        is FetchTrouble -> error.words
        is AddressGone -> FetchTrouble.NoFilm().words
        is DownloadCenter.Trouble -> error.words
        is java.net.SocketException, is java.net.UnknownHostException, is java.net.SocketTimeoutException, is javax.net.ssl.SSLException -> FetchTrouble.Network().words
        else -> FetchTrouble.Disk().words
    }

    /** For the notification. */
    fun show(progress: DownloadProgress?) {}
}

/**
 * Every download of this device, running and finished (downloads-store.ts). All of it is called from one thread, the
 * `scope`'s. The sources' headers stay in memory.
 */
class DownloadCenter(
    private val host: DownloadHost,
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
) {
    sealed class Trouble(name: String) : Exception(name) {
        class Missing : Trouble("missing")
        class Shared : Trouble("shared")
        class Folder : Trouble("folder")
        class NoSource : Trouble("noSource")
        class Settled : Trouble("settled")

        val words: String
            get() = when (this) {
                is Missing -> tr("The downloaded file is missing or no longer exists.")
                is Shared -> tr("This file is shared with another download or is in use by the player.")
                is Folder -> tr("The download path is not a regular file; folders cannot be deleted here.")
                is NoSource -> tr("Choose a download source again; this item's source cannot be recovered.")
                is Settled -> tr("The download finished or failed before this action completed.")
            }
    }

    data class Can(
        val play: Boolean = false, val pause: Boolean = false, val resume: Boolean = false, val cancel: Boolean = false,
        val retry: Boolean = false, val delete: Boolean = false,
    )

    /** Its link ran out or was never kept, and only the profile's addons and services can give another: it waits for the app to be opened. */
    class NeedsApp : Exception("needsApp")

    enum class Act { pause, resume, cancel, retry, delete }

    private val list = MutableStateFlow(emptyList<DownloadItem>())
    /** Everybody's, newest first. A page shows `items()`. */
    val all: StateFlow<List<DownloadItem>> = list.asStateFlow()
    private val rates = MutableStateFlow(emptyMap<String, Double>())
    /** Bytes a second, by download. */
    val speeds: StateFlow<Map<String, Double>> = rates.asStateFlow()
    private val going = MutableStateFlow(emptySet<String>())
    /** Being deleted: its buttons rest. */
    val removing: StateFlow<Set<String>> = going.asStateFlow()

    private val left = MutableStateFlow(emptySet<String>())
    /** Under way, but nothing comes until the app is opened (`NeedsApp`). */
    val waiting: StateFlow<Set<String>> = left.asStateFlow()

    private val roomless = MutableStateFlow(emptySet<String>())
    /** Under way, but they began by themselves and the viewer's limit for downloads is reached. */
    val held: StateFlow<Set<String>> = roomless.asStateFlow()

    private val running = HashMap<String, Job>()
    private val headers = HashMap<String, Map<String, String>>()
    private var keeping: Job? = null
    /** The list couldn't be read yet: nothing is written over it. */
    var shut = false
        private set
    /** The app is quitting, or nobody is signed in: nothing may begin. */
    var resting = false

    init {
        readAgain()
    }

    /** The list, once the phone lets it be read. */
    fun readAgain() {
        val late = try {
            host.place.kept(list.value).also { shut = false }
        } catch (_: DownloadPlace.Shut) {
            shut = true
            return
        }
        list.value = (list.value + late.filter { get(it.id) == null }).sortedByDescending { it.startedAt }
        keep()
    }

    /** Those the profile that is on may see. */
    fun items(): List<DownloadItem> {
        val who = host.owner ?: return emptyList()
        return list.value.filter { it.owner == who }
    }

    /** What the profile's downloads take up here. */
    val bytes: Long get() = items().sumOf { it.bytes }

    operator fun get(id: String): DownloadItem? = list.value.firstOrNull { it.id == id }

    /** What stands for this video: one under way before one that is there, before one that failed. */
    fun item(title: String, video: String): DownloadItem? {
        val of = items().filter { it.titleId == title && it.videoId == video && it.status != DownloadItem.Status.canceled }
        return of.firstOrNull { it.active } ?: of.firstOrNull { it.status == DownloadItem.Status.done } ?: of.firstOrNull()
    }

    /** A finished download of this video whose file is still there. */
    fun saved(title: String, video: String): DownloadItem? =
        items().firstOrNull { it.titleId == title && it.videoId == video && it.status == DownloadItem.Status.done && File(it.path).exists() }

    fun fits(bytes: Long, besides: String? = null): Boolean =
        DownloadRoom.holds(bytes, host.free(), list.value.filter { it.id != besides }.sumOf { DownloadRoom.rest(it) })

    /** Why a source can't be saved, before anything is asked for it. */
    fun refuses(s: ParsedStream): String? {
        val from = DownloadSource.of(s.stream)
        val url = from.url
        if (url != null && DownloadName.isInPieces(url)) return FetchTrouble.Pieces().words
        if (url == null && from.infoHash == null) return FetchTrouble.NoFilm().words
        // A torrent's size can be that of a whole season.
        val size = from.size ?: if (from.infoHash == null) s.size else null
        return if (size != null && !fits(size.toLong())) FetchTrouble.NoRoom().words else null
    }

    /** Saves a source; else why it can't be. One it takes the place of, failed or silent, goes. */
    fun save(title: Meta, video: Video?, videoId: String, source: ParsedStream): String? {
        refuses(source)?.let { return it }
        val stuck = items().filter {
            it.titleId == title.id && it.videoId == videoId && (it.status == DownloadItem.Status.error || it.id in host.fetcher.silent.value)
        }
        val id = add(title, video, videoId, source) ?: return FetchTrouble.NoFilm().words
        for (d in stuck) if (d.id != id) scope.launch { runCatching { delete(d.id) } }
        return null
    }

    // Starting

    fun add(title: Meta, video: Video?, videoId: String, source: ParsedStream, label: String? = null, auto: Boolean = false): String? {
        var from = DownloadSource.of(source.stream)
        if (source.cached.values.any { it } || source.inLibrary.values.any { it }) from = from.copy(held = true)
        val who = host.owner
        if ((from.url == null && from.infoHash == null) || who == null) return null
        items().firstOrNull { it.active && it.videoId == videoId && it.source.key == from.key }?.let { return it.id }
        val said = label ?: SourceDescription.facts(source).quality
        val movie = title.type == "movie"
        val parts = videoId.split(':')
        val season = video?.season ?: if (movie || parts.size < 3) null else parts[parts.size - 2].toIntOrNull()
        val episode = video?.episode ?: if (movie || parts.size < 3) null else parts.last().toIntOrNull()
        val name = DownloadName.file(title.name, title.releaseInfo, season, episode, said, DownloadName.ext(from))
        val file = DownloadName.free(File(host.place.folder, name).path) { f ->
            // The part of one that isn't known any more is another download's, not the beginning of this one.
            list.value.any { it.path == f } || File(f).exists() || File("$f.part").exists()
        }
        val d = DownloadItem(
            id = UUID.randomUUID().toString(), titleId = title.id, type = title.type, name = title.name, videoId = videoId, source = from, path = file,
            startedAt = now(), poster = title.poster, background = title.background, logo = title.logo, releaseInfo = title.releaseInfo, genres = title.genres,
            season = season, episode = episode, episodeName = video?.label, thumbnail = video?.thumbnail, label = said,
            release = ReleaseMark.of(source), owner = who, auto = auto,
        )
        if (from.needsHeaders) headers[d.id] = DownloadSource.headers(source.stream)
        list.update { listOf(d) + it }
        keep()
        begin(d.id)
        return d.id
    }

    fun isRunning(id: String): Boolean = id in running

    private fun wanted(id: String): Boolean = !resting && get(id)?.status == DownloadItem.Status.downloading

    /** What was asked for still stands: nobody stopped it meanwhile, and nobody else is in. */
    private fun goes(id: String): Boolean {
        val d = get(id) ?: return false
        return wanted(id) && d.owner != null && d.owner == host.owner
    }

    fun begin(id: String) {
        if (id in running || resting) return
        left.update { it - id }
        change(id) { it.copy(status = DownloadItem.Status.downloading, error = null) }
        val job = scope.launch(start = CoroutineStart.LAZY) {
            try {
                run(id)
            } finally {
                running.remove(id)
                roomless.update { it - id }
                rates.update { it - id }
            }
        }
        running[id] = job
        job.start()
    }

    /** Asked with its owner's addons and services, so only while that profile is on, and once there is a connection. */
    private suspend fun mayAsk(d: DownloadItem): Boolean {
        while (host.way.value == DownloadNet.Way.none) {
            if (!wanted(d.id)) return false
            delay(300)
        }
        if (host.owner == null || d.owner != host.owner) return false
        val url = d.source.url
        if (url != null && DownloadName.isInPieces(url)) throw FetchTrouble.Pieces()
        val size = d.source.size
        if (size != null && !fits(size.toLong(), besides = d.id)) throw FetchTrouble.NoRoom()
        return awaitsRoom(d.id)
    }

    private suspend fun run(id: String) {
        val d = get(id) ?: return
        try {
            try {
                File(d.path).parentFile?.mkdirs()
                val on = host.fetcher.resume(id, d.path) { wanted(id) }
                if (on != null) return follow(id, on)
                if (!goes(id) || !mayAsk(d) || !goes(id)) return
                // Its headers were in memory only.
                if (d.source.needsHeaders && id !in headers) throw AddressGone(0)
                fetch(id, d)
            } catch (gone: AddressGone) {
                // It was given for a while only.
                if (!goes(id) || !mayAsk(d) || !goes(id)) return
                val found = renewed(d)
                if (!goes(id)) return
                val (source, asked) = found ?: throw gone
                change(id) { it.copy(source = source) }
                if (asked == null) headers.remove(id) else headers[id] = asked
                fetch(id, get(id) ?: return)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: NeedsApp) {
            left.update { it + id }
        } catch (e: Exception) {
            failed(id, e)
        }
    }

    /** Links are given for a while. A service is asked for a new one by the torrent, an addon for its whole list, and what is the same file in it is taken. */
    private suspend fun renewed(d: DownloadItem): Pair<DownloadSource, Map<String, String>?>? {
        if (d.source.infoHash != null) {
            host.forgetLink(d)
            return d.source to headers[d.id]
        }
        val same = same(d.source, host.sources(d)) ?: return null
        return DownloadSource.of(same) to DownloadSource.headers(same).ifEmpty { null }
    }

    private suspend fun fetch(id: String, d: DownloadItem) {
        val from = try {
            host.address(d, headers[id].orEmpty())
        } catch (e: Exception) {
            // Whoever came in meanwhile has other services: what those say is no word on this one.
            if (e is CancellationException || goes(id)) throw e
            return
        }
        if (!goes(id)) return
        follow(id, host.fetcher.start(FetchRequest(id, from.first, d.path, from.second, d.brought, d.use, d.auto)), from.first)
        // It was longer than had been said.
        if (id in roomless.value && goes(id) && awaitsRoom(id)) fetch(id, get(id) ?: return)
    }

    private fun hasRoom(id: String): Boolean {
        val d = get(id) ?: return true
        return !d.auto || host.fits(d, list.value.filter { it.id != id && it.id !in roomless.value }.sumOf { it.room })
    }

    /** False where it isn't wanted any more. */
    private suspend fun awaitsRoom(id: String): Boolean {
        while (!hasRoom(id)) {
            roomless.update { it + id }
            delay(1_000)
            if (!goes(id)) return false
        }
        roomless.update { it - id }
        return true
    }

    private suspend fun follow(id: String, steps: Flow<FetchStep>, link: String? = null) {
        var markBytes = get(id)?.received ?: 0
        var markAt = now()
        var shown = 0L
        steps.collect { step ->
            when (step) {
                is FetchStep.Started -> {
                    markBytes = step.resumed
                    markAt = now()
                    // Written down before the first byte is: a part is never taken for another file's.
                    change(id) { it.copy(received = step.resumed, total = step.total ?: it.total, brought = link?.let { l -> Brought(l, step.total, step.tag) } ?: it.brought) }
                    if (!hasRoom(id)) { roomless.update { it + id }; host.fetcher.pause(id) }
                }
                is FetchStep.Received -> {
                    val at = now()
                    if (at - shown < 250) return@collect
                    shown = at
                    if (at - markAt >= 750) {
                        rates.update { it + (id to (step.got - markBytes) * 1000.0 / (at - markAt)) }
                        markBytes = step.got
                        markAt = at
                    }
                    change(id, soon = true) { it.copy(received = step.got, total = step.total ?: it.total) }
                }
                is FetchStep.Finished -> {
                    change(id) { it.copy(status = DownloadItem.Status.done, received = step.got, total = step.got, error = null, brought = null) }
                    headers.remove(id)
                }
                // One that nobody here stopped goes on by itself, at the next chance.
                is FetchStep.Cancelled -> change(id) { it.copy(received = step.got) }
            }
        }
    }

    private fun failed(id: String, error: Throwable) {
        if (get(id)?.status != DownloadItem.Status.downloading) return
        change(id) { it.copy(status = DownloadItem.Status.error, error = host.words(error)) }
    }

    // What can be asked of one

    fun can(d: DownloadItem): Can {
        if (d.id in going.value) return Can()
        val s = d.status
        val again = d.source.url != null || d.source.infoHash != null
        return Can(
            play = s == DownloadItem.Status.done, pause = s == DownloadItem.Status.downloading, resume = s == DownloadItem.Status.paused, cancel = d.active,
            retry = again && s in listOf(DownloadItem.Status.error, DownloadItem.Status.interrupted, DownloadItem.Status.canceled), delete = true,
        )
    }

    fun pause(id: String) {
        val d = get(id) ?: return
        if (!can(d).pause) return
        change(id) { it.copy(status = DownloadItem.Status.paused) }
        if (id in running) host.fetcher.pause(id)
    }

    fun resume(id: String) {
        goOn(id) { it.resume }
    }

    fun retry(id: String) {
        goOn(id) { it.retry }
    }

    /** Watched, or not any more, by the profile whose it is. */
    fun watched(ids: Set<String>, at: Long?) = ids.forEach { id -> change(id) { it.copy(watchedAt = at) } }

    private fun goOn(id: String, allowed: (Can) -> Boolean): Job = scope.launch {
        // The writer before has to have let go of the file.
        running[id]?.join()
        val d = get(id) ?: return@launch
        if (!allowed(can(d))) return@launch
        change(id) { it.copy(auto = false) }
        begin(id)
    }

    fun cancel(id: String) {
        val d = get(id) ?: return
        if (!can(d).cancel) return
        change(id) { it.copy(status = DownloadItem.Status.canceled, canceledAt = now()) }
        if (id in running) host.fetcher.cancel(id)
    }

    /** The file, what is there of it, and its line in the list. Throws `Trouble`. */
    suspend fun delete(id: String) {
        val d = get(id) ?: return
        if (id in going.value) return
        going.update { it + id }
        try {
            if (d.active) {
                change(id) { it.copy(status = DownloadItem.Status.canceled) }
                if (id in running) host.fetcher.cancel(id)
            }
            running[id]?.join()
            val others = list.value.filter { it.id != id }.flatMap { listOf(it.path, it.partPath) }
            for (file in listOf(d.path, d.partPath)) {
                val info = host.fetcher.info(file)
                if (!info.exists) continue
                if (!info.isFile) throw Trouble.Folder()
                if (host.playing == file || file in others) throw Trouble.Shared()
                host.fetcher.delete(file)
            }
            headers.remove(id)
            list.update { l -> l.filter { it.id != id } }
            keep()
        } finally {
            going.update { it - id }
        }
    }

    /** What these profiles saved goes with them. */
    suspend fun forget(owners: Set<String>) {
        for (d in list.value.filter { it.owner in owners }) runCatching { delete(d.id) }
    }

    /** The same for several, one after the other, and what came of it (runDownloadBatch). */
    suspend fun each(ids: List<String>, act: Act): DownloadBatch {
        var done = 0
        var skipped = 0
        val failed = mutableListOf<DownloadBatch.Failure>()
        for (id in ids) {
            val d = get(id)
            if (d == null) {
                skipped++
                continue
            }
            val can = can(d)
            try {
                when {
                    act == Act.pause && can.pause || act == Act.cancel && can.cancel -> {
                        if (act == Act.pause) pause(id) else cancel(id)
                        running[id]?.join()
                        if (get(id)?.status != if (act == Act.pause) DownloadItem.Status.paused else DownloadItem.Status.canceled) throw Trouble.Settled()
                    }
                    act == Act.resume && can.resume -> goOn(id) { it.resume }.join()
                    act == Act.retry && can.retry -> goOn(id) { it.retry }.join()
                    act == Act.delete && can.delete -> delete(id)
                    else -> {
                        skipped++
                        continue
                    }
                }
                done++
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failed += DownloadBatch.Failure(d.name, host.words(e))
            }
        }
        return DownloadBatch(done, skipped, failed)
    }

    /** What the downloads alone know of a title: a show's saved episodes follow one another without a network. */
    fun offlineMeta(d: DownloadItem): Meta {
        val saved = items().filter { it.titleId == d.titleId && it.status == DownloadItem.Status.done && it.season != null }
        return Meta(
            id = d.titleId, type = d.type, name = d.name, poster = d.poster, background = d.background, logo = d.logo, releaseInfo = d.releaseInfo,
            genres = d.genres,
            videos = saved.distinctBy { it.videoId }.map { Video(id = it.videoId, title = it.episodeName, season = it.season ?: 0, episode = it.episode ?: 0, thumbnail = it.thumbnail) },
        )
    }

    // Who is in, and stopping

    /**
     * Said at the start and whenever it changes: goes on with what was under way, rests while nobody is signed in, and
     * drops what belonged to a profile that is gone. `roster` is every profile's sync id. `opened`: the profile's addons
     * and services are at hand, so those that waited for them go on.
     */
    suspend fun follow(signedIn: Boolean, roster: Set<String>, opened: Boolean = true) {
        if (!signedIn) return stopAll()
        if (shut) readAgain()
        resting = false
        if (roster.isNotEmpty()) forget(list.value.mapNotNull { it.owner }.toSet() - roster)
        for (d in list.value) if (d.status == DownloadItem.Status.downloading && !isRunning(d.id) && (opened || d.id !in left.value)) begin(d.id)
    }

    /** Before quitting or another account: what is there of each is kept for the next time. */
    suspend fun stopAll() {
        resting = true
        for (d in list.value) if (d.status == DownloadItem.Status.downloading && d.id in running) host.fetcher.pause(d.id)
        for (job in running.values.toList()) job.join()
        keep()
        host.show(null)
    }

    // Keeping

    private fun change(id: String, soon: Boolean = false, edit: (DownloadItem) -> DownloadItem) {
        val d = get(id) ?: return
        val next = edit(d)
        if (next == d) return
        list.update { l -> l.map { if (it.id == id) next else it } }
        host.show(DownloadProgress.of(list.value))
        if (soon) keepSoon() else keep()
    }

    private fun keepSoon() {
        if (keeping != null) return
        keeping = scope.launch {
            delay(5000)
            keeping = null
            keep()
        }
    }

    private fun keep() {
        keeping?.cancel()
        keeping = null
        if (!shut) host.place.keep(list.value)
    }

    companion object {
        /** The same file of the same addon: by its name, its size, or what its address ends in. */
        fun same(s: DownloadSource, all: List<AddonStream>): AddonStream? {
            val of = all.filter { it.addonName == s.addon && it.url != null }.map { it to DownloadSource.of(it) }
            fun end(a: String?) = a?.substringBefore('?')?.substringBefore('#')?.substringAfter("://")?.substringAfter('/', "")?.trimEnd('/')
                ?.substringAfterLast('/')?.takeIf { it.length > 1 }
            return (
                of.firstOrNull { it.second.filename != null && it.second.filename == s.filename && (it.second.size == null || s.size == null || it.second.size == s.size) }
                    ?: of.firstOrNull { it.second.size != null && it.second.size == s.size }
                    ?: of.firstOrNull { it.second.filename == null && end(it.second.url) != null && end(it.second.url) == end(s.url) }
                )?.first
        }
    }
}
