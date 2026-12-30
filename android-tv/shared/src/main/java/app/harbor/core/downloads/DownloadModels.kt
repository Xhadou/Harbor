package app.harbor.core.downloads

import app.harbor.core.base.tr
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.JS
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.string
import app.harbor.core.streams.text
import app.harbor.core.streams.bool
import app.harbor.core.usage.Meter
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import java.util.Locale

/** What became of several downloads asked for the same thing (runDownloadBatch in downloads-store.ts). */
data class DownloadBatch(val done: Int = 0, val skipped: Int = 0, val failed: List<Failure> = emptyList()) {
    data class Failure(val name: String, val why: String)

    /** Null where all of it went as asked: the list shows that by itself. */
    val message: String?
        get() {
            if (skipped == 0 && failed.isEmpty()) return null
            val count = tr("{done} completed, {failed} failed, {skipped} changed or unavailable.", "done" to done, "failed" to failed.size, "skipped" to skipped)
            return (listOf(count) + failed.map { "${it.name}: ${it.why}" }).joinToString("\n")
        }
}

/**
 * Where a download comes from, so far as it can be asked for again (downloads-store.ts keeps the link; the torrent's own
 * name is kept too, so one can go on after a restart). The address can hold a key: never printed.
 */
@Serializable
data class DownloadSource(
    val url: String? = null,
    val infoHash: String? = null,
    val fileIdx: Double? = null,
    val fileMustInclude: String? = null,
    val trackers: List<String>? = null,
    val filename: String? = null,
    val size: Double? = null,
    val addon: String = "",
    /** The source wants headers. They stay in memory, so after a restart it has to be asked for again. */
    val needsHeaders: Boolean = false,
    /** One of the profile's debrid services had it when it was picked. */
    val held: Boolean? = null,
) {
    val stream: AddonStream
        get() = AddonStream(
            "", addon, url = url, infoHash = infoHash, fileIdx = fileIdx, fileMustInclude = fileMustInclude, sources = trackers,
            behaviorHints = AddonStream.BehaviorHints(filename = filename, videoSize = size),
        )

    val key: String get() = infoHash?.let { "${it.lowercase()}:${fileIdx?.toInt() ?: ""}" } ?: url ?: ""

    override fun toString() = "DownloadSource($addon, $filename)"

    companion object {
        fun of(s: AddonStream) = DownloadSource(
            url = s.url, infoHash = s.infoHash, fileIdx = s.fileIdx, fileMustInclude = s.fileMustInclude, trackers = s.sources,
            filename = s.behaviorHints?.filename ?: s.behaviorHints?.fileName, size = s.behaviorHints?.videoSize, addon = s.addonName,
            needsHeaders = headers(s).isNotEmpty(),
        )

        /** The headers its addon says the file is to be asked with (StreamSetup.headers). */
        fun headers(s: AddonStream): Map<String, String> {
            val from = (s.behaviorHints?.proxyHeaders?.get("request") as? JsonObject) ?: s.behaviorHints?.headers ?: return emptyMap()
            // What can't stand in a header is left out, as it is for playing (`headersOf`): asking with it would fail.
            return buildMap { for ((k, v) in from) v.text?.let { if (k.isNotBlank() && k.all { c -> c in '!'..'~' } && it.all { c -> c == '\t' || c in ' '..'~' }) put(k, it) } }
        }
    }
}

/**
 * What the part that is there came from: the address, which can hold a key and is never printed, and by what the server
 * tells that file from another. A later try goes on from the part only where it is the same one.
 */
@Serializable
data class Brought(val link: String, val total: Long? = null, val tag: String? = null) {
    override fun toString() = "Brought($total)"
}

/** The release a download is of, for the next episode's. */
@Serializable
data class ReleaseMark(
    val infoHash: String? = null,
    val addonId: String? = null,
    val resolution: String? = null,
    val releaseGroup: String? = null,
    val audioLanguages: List<String>? = null,
    val bingeGroup: String? = null,
) {
    companion object {
        fun of(s: ParsedStream) = ReleaseMark(
            s.stream.infoHash, s.stream.addonId, s.resolution.text, s.releaseGroupNormalized, s.audioLanguages, s.stream.behaviorHints?.bingeGroup,
        )
    }
}

@Serializable
data class DownloadItem(
    val id: String,
    val titleId: String,
    val type: String,
    val name: String,
    val videoId: String,
    val source: DownloadSource,
    val path: String,
    val startedAt: Long,
    val poster: String? = null,
    val background: String? = null,
    val logo: String? = null,
    val releaseInfo: String? = null,
    val genres: List<String> = emptyList(),
    val season: Int? = null,
    val episode: Int? = null,
    val episodeName: String? = null,
    val thumbnail: String? = null,
    /** "1080p WEB-DL", as the list of sources called it. */
    val label: String? = null,
    val status: Status = Status.downloading,
    val received: Long = 0,
    val total: Long? = null,
    val error: String? = null,
    /** When it was stopped by hand. */
    val canceledAt: Long? = null,
    val release: ReleaseMark? = null,
    /** The profile that saved it. */
    val owner: String? = null,
    /** Only while something is still to come. */
    val brought: Brought? = null,
    /** It was begun without being picked: one episode of a season. It holds to the limits; a press on it makes it the person's own. */
    val auto: Boolean = false,
    /** When its owner was first seen to have watched it. */
    val watchedAt: Long? = null,
) {
    @Serializable
    enum class Status { downloading, paused, done, error, canceled, interrupted }

    /** What an unfinished one is kept as. */
    val partPath: String get() = "$path.part"
    val active: Boolean get() = status == Status.downloading || status == Status.paused
    val ratio: Double get() = if (status == Status.done) 1.0 else total?.let { if (it > 0) minOf(1.0, received.toDouble() / it) else 0.0 } ?: 0.0
    val bytes: Long get() = total ?: received
    /** What lies on the phone of it. */
    val here: Long get() = if (status == Status.done) bytes else received
    /** What it takes, or will. */
    val room: Long get() = if (status == Status.downloading) maxOf(received, total ?: source.size?.toLong() ?: 0) else here
    /** What its bytes are counted for. */
    val use: Meter.Use get() = Meter.Use(titleId, name, poster, owner, release?.resolution)

    /** As it stands when Harbor starts: nothing runs any more, and what was paused can go on only where its source can be asked for again. */
    val afterRestart: DownloadItem
        get() = if (status == Status.downloading || (status == Status.paused && source.needsHeaders)) copy(status = Status.interrupted) else this
}

enum class DownloadFilter {
    all, active, saved, issues, canceled;

    /** Cancelled ones are kept for another try, out of the way of the rest. */
    fun matches(d: DownloadItem): Boolean = when (this) {
        canceled -> d.status == DownloadItem.Status.canceled
        all -> d.status != DownloadItem.Status.canceled
        active -> d.active
        saved -> d.status == DownloadItem.Status.done
        issues -> d.status == DownloadItem.Status.error || d.status == DownloadItem.Status.interrupted
    }
}

/** A film, or a show with its episodes. */
data class DownloadGroup(val id: String, val show: Boolean, val items: List<DownloadItem>) {
    companion object {
        /** What runs first, then what failed, then what is there; the newest first within each. */
        fun of(items: List<DownloadItem>): List<DownloadGroup> {
            val groups = LinkedHashMap<String, MutableList<DownloadItem>>()
            for (d in items) groups.getOrPut(if (d.season == null) "f:${d.id}" else "s:${d.titleId}") { mutableListOf() } += d
            fun rank(s: DownloadItem.Status) = when (s) {
                DownloadItem.Status.downloading, DownloadItem.Status.paused -> 0
                DownloadItem.Status.error -> 1
                DownloadItem.Status.done -> 2
                DownloadItem.Status.canceled, DownloadItem.Status.interrupted -> 3
            }
            return groups.values
                .sortedWith(compareBy<List<DownloadItem>> { g -> g.minOf { rank(it.status) } }.thenByDescending { g -> g.maxOf { it.startedAt } })
                .map { g ->
                    val show = g[0].season != null
                    DownloadGroup(if (show) g[0].titleId else g[0].id, show, g.sortedWith(compareBy({ it.season ?: 0 }, { it.episode ?: 0 }, { it.startedAt })))
                }
        }

        /** Every download of a show, those a filter hides too; cancelled ones only among themselves (downloads.tsx, allDownloads). */
        fun whole(title: String, items: List<DownloadItem>, under: DownloadFilter): List<DownloadItem> =
            items.filter { it.titleId == title && it.season != null && (under == DownloadFilter.canceled) == (it.status == DownloadItem.Status.canceled) }
    }
}

/** How much of everything under way is there; null when nothing is (taskbar-progress.ts). `ratio` is null while no size is known. */
data class DownloadProgress(val paused: Boolean, val ratio: Double?) {
    companion object {
        fun of(items: List<DownloadItem>): DownloadProgress? {
            val active = items.filter { it.active }
            if (active.isEmpty()) return null
            val sized = active.filter { (it.total ?: 0) > 0 }
            val total = sized.sumOf { it.total ?: 0 }
            val ratio = if (sized.isEmpty()) null else JS.round(sized.sumOf { it.received }.toDouble() / total * 100) / 100
            return DownloadProgress(active.none { it.status == DownloadItem.Status.downloading }, ratio)
        }
    }
}

/** The name a download is saved under (filename.ts). A name may take 255 bytes of UTF-8 at the most. */
object DownloadName {
    val videos = setOf("mkv", "mp4", "webm", "avi", "mov", "ts", "m4v")
    private const val LONGEST = 255
    /** What is added to a name while its file comes. */
    private const val PART = ".part".length

    private val String.units: Int get() = toByteArray().size

    private fun String.cut(most: Int): String {
        if (units <= most) return this
        var s = this
        while (s.units > most && s.isNotEmpty()) s = s.dropLast(if (s.length > 1 && s.last().isLowSurrogate()) 2 else 1)
        return s.trimEnd(' ', '.')
    }

    fun clean(name: String): String {
        val s = name.filter { it.code >= 0x20 && it !in "<>:\"/\\|?*" }.trimEnd('.', ' ')
        return s.trim().take(180).cut(LONGEST)
    }

    private fun extension(path: String): String = path.substringAfterLast('/').let { if ('.' in it) it.substringAfterLast('.').lowercase() else "" }

    private fun path(address: String?): String? = address?.substringBefore('?')?.substringBefore('#')?.substringAfter("://")?.let { if ('/' in it) it.substringAfter('/') else "" }

    fun ext(source: DownloadSource): String =
        listOfNotNull(path(source.url), source.filename).map(::extension).firstOrNull { it in videos } ?: "mkv"

    /** An address that says by its name that it leads to a list of pieces (HLS, DASH): there is no file to save. */
    fun isInPieces(address: String): Boolean = path(address)?.let(::extension) in listOf("m3u8", "m3u", "mpd")

    fun file(title: String, releaseInfo: String?, season: Int?, episode: Int?, label: String?, ext: String): String {
        val whole = clean(title).ifEmpty { "video" }
        val quality = label?.let { l -> clean(l).split(' ').filter { it.isNotEmpty() }.joinToString(" ").take(40) }?.takeIf { it.isNotEmpty() }?.let { " [$it]" } ?: ""
        val year = releaseInfo?.let(::clean)
        val rest = if (season != null && episode != null) " - S${two(season)}E${two(episode)}$quality.$ext"
        else if (!year.isNullOrEmpty()) " ($year)$quality.$ext"
        else "$quality.$ext"
        return whole.cut(LONGEST - PART - rest.units) + rest
    }

    private fun two(n: Int) = if (n < 10) "0$n" else "$n"

    /** The same name, or it with a number, that nothing has yet. */
    fun free(path: String, taken: (String) -> Boolean): String {
        if (!taken(path)) return path
        val folder = path.substringBeforeLast('/', "")
        val name = path.substringAfterLast('/')
        val ext = if ('.' in name) name.substringAfterLast('.') else ""
        val stem = if (ext.isEmpty()) name else name.substringBeforeLast('.')
        for (i in 2 until 1000) {
            val rest = if (ext.isEmpty()) " ($i)" else " ($i).$ext"
            val next = (if (folder.isEmpty() && !path.startsWith("/")) "" else "$folder/") + stem.cut(LONGEST - PART - rest.units) + rest
            if (!taken(next)) return next
        }
        return path
    }
}

/** Sizes, speeds and times as the Downloads page says them (downloads-format.ts). */
object DownloadText {
    private fun f(pattern: String, v: Double) = String.format(Locale.ROOT, pattern, v)

    fun size(n: Long): String {
        if (n <= 0) return ""
        val v = n.toDouble()
        return if (v >= 1_073_741_824) f("%.2f GB", v / 1_073_741_824) else if (v >= 1_048_576) f("%.0f MB", v / 1_048_576) else f("%.0f KB", v / 1024)
    }

    fun speed(bps: Double): String =
        if (bps <= 0) "" else if (bps >= 1_048_576) f("%.1f MB/s", bps / 1_048_576) else f("%.0f KB/s", bps / 1024)

    fun left(d: DownloadItem, speed: Double): String {
        val total = d.total
        if (speed <= 0 || total == null || total <= d.received) return ""
        val s = (total - d.received) / speed
        return if (s >= 3600) tr("{count}h left", "count" to JS.round(s / 3600).toInt())
        else if (s >= 60) tr("{count}m left", "count" to JS.round(s / 60).toInt())
        else tr("{count}s left", "count" to JS.round(s).toInt())
    }

    /** The time left in full. `up`: a minute begun counts, as in the list; else it is rounded, as over the player's button. */
    fun leftInFull(d: DownloadItem, speed: Double, up: Boolean): String? {
        val total = d.total
        if (speed <= 0 || total == null) return null
        val rest = maxOf(0, total - d.received) / speed
        if (up) {
            val s = maxOf(1, Math.ceil(rest).toInt())
            if (s < 60) return tr("{s}s left", "s" to s)
            val m = Math.ceil(s / 60.0).toInt()
            return if (s < 3600) tr("{m}m left", "m" to m) else hours(m / 60, m % 60)
        }
        if (rest <= 0) return null
        val s = JS.round(rest).toInt()
        if (s < 60) return tr("{s}s left", "s" to s)
        return if (s < 3600) tr("{m}m left", "m" to JS.round(s / 60.0).toInt()) else hours(s / 3600, JS.round((s % 3600) / 60.0).toInt())
    }

    private fun hours(h: Int, m: Int) = if (m > 0) tr("{h}h {m}m left", "h" to h, "m" to m) else tr("{h}h left", "h" to h)

    /** What the player's button says of a download under way (download-button.tsx, formatTooltip). */
    fun tip(d: DownloadItem, speed: Double): String {
        val parts = mutableListOf(if (d.total == null) exact(d.received.toDouble()) else "${JS.round(d.ratio * 100).toInt()}%")
        if (d.status == DownloadItem.Status.paused) parts += tr("Paused") else {
            if (speed > 0) parts += "${exact(speed)}/s"
            leftInFull(d, speed, false)?.let { parts += it }
        }
        return (parts + tr("click to cancel")).joinToString(" · ")
    }

    fun exact(b: Double): String =
        if (b < 1024) "${JS.round(b).toInt()} B" else if (b < 1_048_576) f("%.1f KB", b / 1024)
        else if (b < 1_073_741_824) f("%.1f MB", b / 1_048_576) else f("%.2f GB", b / 1_073_741_824)
}

/** What is said of a download, in one line. */
object DownloadWords {
    fun episode(d: DownloadItem): String? {
        val s = d.season ?: return null
        val e = d.episode ?: return null
        return tr("S{s} E{e}", "s" to s, "e" to e)
    }

    /** `alone`: its show isn't said over it. */
    fun name(d: DownloadItem, alone: Boolean): String {
        val e = episode(d) ?: return d.name
        return if (alone) d.name else joined(listOf(e, d.episodeName))
    }

    /** Written from the right, a size keeps its unit and a time its place only when each part stands for itself. */
    fun joined(parts: List<String?>, mirrored: Boolean = app.harbor.core.base.Words.rightToLeft): String {
        val said = parts.filterNotNull().filter { it.isNotBlank() }
        return if (mirrored && said.isNotEmpty()) "\u200F" + said.joinToString(" · ") { if (fromTheRight(it)) "\u200F$it" else "\u2068$it\u2069" } else said.joinToString(" · ")
    }

    /** Such a part needs no keeping apart, and Android 14 puts a number it begins with at its other end when it is. */
    private fun fromTheRight(part: String): Boolean = part.map(Character::getDirectionality)
        .firstOrNull { it == Character.DIRECTIONALITY_LEFT_TO_RIGHT || it == Character.DIRECTIONALITY_RIGHT_TO_LEFT || it == Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC }
        .let { it != null && it != Character.DIRECTIONALITY_LEFT_TO_RIGHT }

    /** `waits`: nothing comes for now, and why is said over all of them. `silent`: its source doesn't answer. `resume`: the time to resume from, as the app writes one. */
    fun line(d: DownloadItem, speed: Double = 0.0, waits: Boolean = false, silent: Boolean = false, resume: String? = null, size: (Long) -> String = DownloadText::size): String = when (d.status) {
        DownloadItem.Status.done -> joined(listOf(d.label?.split(" · ")?.firstOrNull(), size(d.bytes), resume?.let { tr("Resume from {time}", "time" to it) }))
        DownloadItem.Status.error, DownloadItem.Status.interrupted, DownloadItem.Status.canceled -> d.error ?: FetchTrouble.Network().words
        DownloadItem.Status.paused -> joined(listOf(tr("Paused"), so(d, size)))
        DownloadItem.Status.downloading ->
            if (silent) tr("This source isn't answering. Try another source.")
            else if (d.received == 0L) tr("Queued") else joined(listOf(so(d, size), if (waits) null else DownloadText.left(d, speed)))
    }

    /** "340 MB of 1.2 GB" */
    private fun so(d: DownloadItem, size: (Long) -> String): String? {
        if (d.received <= 0) return null
        val done = size(d.received)
        return d.total?.let { tr("{done} of {total}", "done" to done, "total" to size(it)) } ?: done
    }
}

/** The active downloads folder and what is asked about it (downloadDir, downloadCreateFolders). */
data class DownloadSettings(val folder: String?, val folderPerTitle: Boolean) {
    companion object {
        fun of(settings: JsonObject?) = DownloadSettings(
            settings?.get("downloadDir").string?.trim()?.takeIf { it.isNotEmpty() }, settings?.get("downloadCreateFolders").bool ?: false,
        )
    }
}
