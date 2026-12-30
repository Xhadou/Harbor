package app.harbor.core.downloads

import app.harbor.core.base.tr
import app.harbor.core.usage.Meter
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Semaphore
import java.util.concurrent.ConcurrentHashMap

/** What a fetch says as it goes. */
sealed interface FetchStep {
    /** `resumed`: what was there already. `tag`: what the server names this very file by, if it does. */
    data class Started(val resumed: Long, val total: Long?, val tag: String? = null) : FetchStep
    data class Received(val got: Long, val total: Long?) : FetchStep
    data class Finished(val got: Long) : FetchStep
    /** Stopped by `pause` or `cancel`; what is there of it. */
    data class Cancelled(val got: Long) : FetchStep
}

/** One file to bring. `before`: what the earlier try came from; `use`: what of, for the book of what was used. `auto`: as the download's. The address can hold a key: never printed. */
class FetchRequest(val id: String, val url: String, val destination: String, val headers: Map<String, String> = emptyMap(), val before: Brought? = null, val use: Meter.Use? = null, val auto: Boolean = false) {
    override fun toString() = "FetchRequest($id)"
}

data class FileInfo(val exists: Boolean, val isFile: Boolean, val canonicalPath: String)

/**
 * Brings a file from its address to its place. A flow ends after `Finished` or `Cancelled`; a failure is thrown from
 * it as `FetchTrouble` or `AddressGone`.
 */
interface FetchesFiles {
    /** From an address, and from where an earlier try stopped if something of it is there. */
    fun start(request: FetchRequest): Flow<FetchStep>
    /**
     * One that goes on without being given its address again; null: it needs one. `wanted` is asked last thing: it may
     * have been stopped while it was looked for.
     */
    suspend fun resume(id: String, file: String, wanted: () -> Boolean): Flow<FetchStep>?
    /** What is there of it stays. */
    fun pause(id: String)
    /** As `pause`, for one that isn't to go on by itself; what is there stays for another try. */
    fun cancel(id: String)
    suspend fun info(file: String): FileInfo
    suspend fun delete(file: String)
    /** Those whose server took the question and has said nothing for `SILENCE_SECONDS`. */
    val silent: StateFlow<Set<String>> get() = nobody

    companion object {
        const val SILENCE_SECONDS = 60
        /** Asked of one server at a time. */
        const val PER_HOST = 3
        /** Some servers answer nobody else; the Mac's engine says the same. */
        const val BROWSER = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
        private val nobody = MutableStateFlow(emptySet<String>())
    }
}

/** Three at a time for each server; the others wait for their turn. */
class HostTurns(private val perHost: Int = FetchesFiles.PER_HOST) {
    private val hosts = ConcurrentHashMap<String, Semaphore>()

    suspend fun <T> turn(address: String, work: suspend () -> T): T {
        val host = address.substringAfter("://").takeWhile { it != '/' && it != '?' && it != '#' }.substringAfterLast('@').lowercase()
        val s = hosts.getOrPut(host) { Semaphore(perHost) }
        s.acquire()
        return try {
            work()
        } finally {
            s.release()
        }
    }
}

/** The address no longer leads to the file. */
class AddressGone(val status: Int) : Exception("addressGone $status")

/** Why a file wasn't brought. */
sealed class FetchTrouble(name: String) : Exception(name) {
    /** It comes in pieces (HLS, DASH): there is no file to save. */
    class Pieces : FetchTrouble("pieces")
    /** A page or a note in the film's place. */
    class NoFilm : FetchTrouble("noFilm")
    /** It ends early time after time, and can't go on from there. */
    class BreaksOff : FetchTrouble("breaksOff")
    class Refused(val status: Int) : FetchTrouble("refused")
    class NoRoom : FetchTrouble("noRoom")
    class Network : FetchTrouble("network")
    class Disk : FetchTrouble("disk")

    val words: String
        get() = when (this) {
            is Pieces -> tr("This source can only be streamed, not downloaded. Pick another one.")
            is NoFilm, is Refused -> tr("Couldn't start this download. Try another source.")
            is BreaksOff -> tr("This source keeps breaking off. Try another source.")
            is NoRoom -> tr("There isn't enough space for this download. Delete something, then try again.")
            is Network -> tr("Download failed. Check your connection and try again.")
            is Disk -> tr("Something went wrong. Try again.")
        }

    companion object {
        /** What a server sent, judged as the Mac's engine does; null: a film. `bytes` is the whole file's length, `head` its first ones. */
        fun of(status: Int?, kind: String?, bytes: Long, head: ByteArray): Exception? {
            if (status != null && status !in 200..299) return if (status in listOf(401, 403, 404, 410)) AddressGone(status) else Refused(status)
            val k = kind?.lowercase() ?: ""
            if ("mpegurl" in k || "dash+xml" in k || String(head, Charsets.ISO_8859_1).startsWith("#EXTM3U")) return Pieces()
            if (k.startsWith("text/") || listOf("html", "json", "xml").any { it in k } || bytes < 65_536) return NoFilm()
            return null
        }
    }
}

/**
 * How often one that broke off is tried again before it is given up: four times without getting any further, and no more
 * than three times from nothing where the server knows no other way. Keep `breaks` and `starts` with the file.
 */
data class FetchTries(val breaks: Int = 0, val starts: Int = 0, val furthest: Long = 0) {
    /** More came than ever before: the count begins again. */
    fun got(bytes: Long): FetchTries = if (bytes > furthest) copy(breaks = 0, furthest = bytes) else this

    sealed interface Next {
        data class Again(val tries: FetchTries, val afterSeconds: Long) : Next
        /** Throw this; null: the network's own trouble. */
        data class GiveUp(val why: FetchTrouble) : Next
    }

    /** After the network let go. `heard`: the server had sent something. `keptPart`: what is there can be gone on from. */
    fun broke(heard: Boolean, keptPart: Boolean): Next {
        if (breaks >= MOST_BREAKS) return Next.GiveUp(FetchTrouble.Network())
        val anew = heard && !keptPart
        if (anew && starts >= MOST_STARTS) return Next.GiveUp(FetchTrouble.BreaksOff())
        return Next.Again(copy(breaks = breaks + 1, starts = starts + if (anew) 1 else 0), breaks * 5L + 1)
    }

    companion object {
        const val MOST_BREAKS = 4
        const val MOST_STARTS = 3
    }
}

/** Whether there is room. */
object DownloadRoom {
    /** Left to the phone, which stops working well with less. */
    const val RESERVE = 500_000_000L

    /** `coming`: what the downloads under way still bring. */
    fun holds(bytes: Long, free: Long, coming: Long = 0): Boolean = free - coming - bytes >= RESERVE

    /** What a download that is under way still brings. */
    fun rest(d: DownloadItem): Long {
        if (d.status != DownloadItem.Status.downloading) return 0
        val size = d.total ?: d.source.size?.toLong() ?: return 0
        return maxOf(0, size - d.received)
    }
}

/** What the phone is connected by, as far as the downloads ask. */
object DownloadNet {
    enum class Way { none, mobile, wifi }
    /** Why nothing comes for now. */
    enum class Wait { offline, wifi }

    /** Where it is kept whether films are saved over the mobile network as well: off until somebody says so. */
    const val MOBILE_KEY = "downloadsOnMobileData"
    fun mayUseMobileData(kept: String?): Boolean = kept == "true"

    fun wait(way: Way, mobile: Boolean): Wait? = when (way) {
        Way.none -> Wait.offline
        Way.mobile -> if (mobile) null else Wait.wifi
        Way.wifi -> null
    }
}
