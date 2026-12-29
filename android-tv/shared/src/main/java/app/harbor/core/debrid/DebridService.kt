package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import java.time.DateTimeException
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeFormatterBuilder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay

// The paid services that fetch a torrent themselves and hand out an ordinary link to it
// (lib/debrid/types.ts). One key each, sealed in the profile's vault.

/**
 * Why a service did not do what it was asked. The codes are the released app's; `DebridWords` has
 * the sentence for each. A code can also be the service's own words, so what is logged is the
 * message, which holds only codes known here.
 */
class DebridFailure(val code: String, val status: Int = 0) : Exception(DebridWords.forLog(code)) {
    override fun equals(other: Any?) = other is DebridFailure && other.code == code && other.status == status
    override fun hashCode() = code.hashCode() * 31 + status
}

data class DebridAccount(
    val slug: DebridSlug,
    val username: String?,
    val email: String?,
    val premium: Boolean,
    /** Seconds since 1970. */
    val premiumUntil: Long?,
) {
    override fun toString() = "DebridAccount($slug, premium=$premium)"
}

data class DebridLink(val url: String, val filename: String? = null, val filesize: Double? = null) {
    /** Whoever has the address has the film: it stays out of logs. */
    override fun toString() = "DebridLink(…)"
}

/** One finished torrent in the viewer's account. */
data class DebridEntry(
    val slug: DebridSlug,
    val id: String,
    /** Lowercase; empty where the service doesn't say it. */
    val hash: String,
    val name: String,
    val size: Double? = null,
    val files: List<File>? = null,
) {
    data class File(val id: String, val name: String, val size: Double = 0.0) {
        /** AllDebrid's id of a file is its link. */
        override fun toString() = "File($name)"
    }
}

interface DebridService {
    val slug: DebridSlug
    val name: String get() = slug.serviceName
    suspend fun account(): DebridAccount

    /** The lowercase hashes of `hashes` it holds already. One that can't be asked says none. */
    suspend fun cached(hashes: List<String>): Set<String>

    /** A link to the wanted file; the torrent is added to the account for that where it isn't there. */
    suspend fun link(hash: String, fileIdx: Int?, episode: EpisodeHint?): DebridLink
    suspend fun library(): List<DebridEntry>

    /** It can be told to fetch a torrent it doesn't hold. */
    val queues: Boolean get() = false
    suspend fun queue(hash: String) { throw DebridFailure("debrid-queue-unsupported") }
}

/** Swift's `name`, which every Kotlin enum already has for "rd". */
val DebridSlug.serviceName: String
    get() = when (this) {
        DebridSlug.rd -> "Real-Debrid"
        DebridSlug.tb -> "TorBox"
        DebridSlug.ad -> "AllDebrid"
        DebridSlug.pm -> "Premiumize"
        DebridSlug.dl -> "Debrid-Link"
    }

/** The setting its key is in. */
val DebridSlug.keyField: String
    get() = when (this) {
        DebridSlug.rd -> "rdKey"
        DebridSlug.tb -> "tbKey"
        DebridSlug.ad -> "adKey"
        DebridSlug.pm -> "pmKey"
        DebridSlug.dl -> "dlKey"
    }

fun DebridSlug.service(key: String, http: DebridHttp, pick: PickFile, pause: DebridPause = DebridPause.real): DebridService = when (this) {
    DebridSlug.rd -> RealDebrid(key, http, pick, pause)
    DebridSlug.tb -> TorBox(key, http, pick, pause)
    DebridSlug.ad -> AllDebrid(key, http, pick, pause)
    DebridSlug.pm -> Premiumize(key, http, pick)
    DebridSlug.dl -> DebridLinkService(key, http, pick, pause)
}

/** How a client waits between two looks at a torrent; tests don't. */
fun interface DebridPause {
    suspend fun wait(ms: Long)

    companion object {
        val real = DebridPause { delay(it) }
    }
}

/** A library as it was last read, for five minutes, by service and key. */
internal class DebridLibraryCache(private val now: () -> Long = System::currentTimeMillis) {
    private class Kept(val key: String, val at: Long, val data: List<DebridEntry>)
    private val kept = mutableListOf<Kept>()

    @Synchronized fun get(slug: DebridSlug, key: String): List<DebridEntry>? {
        kept.removeAll { now() - it.at >= 300_000 }
        return kept.firstOrNull { it.key == slug.name + key }?.data
    }

    @Synchronized fun set(slug: DebridSlug, key: String, data: List<DebridEntry>) {
        forget(slug, key)
        kept += Kept(slug.name + key, now(), data)
        if (kept.size > 12) kept.removeAt(0)
    }

    @Synchronized fun forget(slug: DebridSlug, key: String) { kept.removeAll { it.key == slug.name + key } }

    companion object {
        val shared = DebridLibraryCache()
    }
}

/** What the five clients share: reading the answer, choosing the file. */
object DebridCall {
    /** What goes on after the one who asked is gone. */
    internal val afterwards = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    internal fun magnet(hash: String) = if (hash.startsWith("magnet:")) hash else "magnet:?xt=urn:btih:$hash"

    /** What a status means that all of them use the same way. */
    internal fun common(status: Int): DebridFailure? = when (status) {
        402 -> DebridFailure("not-premium", 402)
        429 -> DebridFailure("rate-limited", 429)
        503, 504 -> DebridFailure("upstream-unavailable", status)
        else -> null
    }

    private val unpaid = Regex("subscription|premium", RegexOption.IGNORE_CASE)
    internal fun saysUnpaid(s: String?) = s != null && unpaid.containsMatchIn(s)

    private val address = Regex("(?:https?://|magnet:)\\S+", RegexOption.IGNORE_CASE)

    /** The service's own word for a failure, which is shown: without the key or a link, should it repeat them. No real key is shorter than this. */
    internal fun said(word: String?, key: String): String? = word?.let { if (key.length < 8) it else it.replace(key, "…") }?.replace(address, "…")

    private val films = listOf(".mkv", ".mp4", ".avi", ".m4v", ".webm", ".ts", ".mov", ".wmv")

    /** What counts as a video in `PickFile`. */
    fun isFilm(name: String): Boolean = name.lowercase().let { n -> films.any(n::endsWith) }

    /** The place in `files` of the one to play. */
    internal fun <T> pickAt(by: PickFile, files: List<T>, fileIdx: Int?, episode: EpisodeHint?, name: (T) -> String, size: (T) -> Double): Int =
        when (val picked = by.pick(files.map { DebridFile(name(it), size(it)) }, fileIdx, episode)) {
            is PickedFile.At -> picked.index
            is PickedFile.None -> throw DebridFailure(picked.code)
        }

    internal fun <T> pick(by: PickFile, files: List<T>, fileIdx: Int?, episode: EpisodeHint?, name: (T) -> String, size: (T) -> Double): T =
        files[pickAt(by, files, fileIdx, episode, name, size)]

    /** Every batch asked at once; one that fails says nothing. */
    internal suspend fun inBatches(hashes: List<String>, of: Int, ask: suspend (List<String>) -> Set<String>): Set<String> = coroutineScope {
        hashes.map { it.lowercase() }.chunked(of).map { batch ->
            async { try { ask(batch) } catch (_: DebridFailure) { emptySet() } }
        }.awaitAll().flatten().toSet()
    }

    private val iso: DateTimeFormatter = DateTimeFormatterBuilder().append(DateTimeFormatter.ISO_LOCAL_DATE_TIME).appendPattern("[XXX][XX][X]").toFormatter(java.util.Locale.ROOT)
    internal fun seconds(date: String?): Long? = try {
        date?.let { OffsetDateTime.parse(it, iso).toEpochSecond() }
    } catch (_: DateTimeException) {
        null
    }
}
