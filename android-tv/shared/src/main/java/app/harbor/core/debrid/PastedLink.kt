package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.EpisodeHint
import app.harbor.core.streams.Hay
import app.harbor.core.streams.PTT
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.security.MessageDigest
import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/** A link pasted into the search box, which is played rather than searched for (torrent/magnet.ts). */
sealed interface PastedLink {
    /** Null when it says it is a magnet link and holds no torrent. */
    data class Magnet(val link: MagnetLink?) : PastedLink

    /** The address of a video file. */
    data class Video(val address: String) : PastedLink {
        /** It may hold a sign-in. */
        override fun toString() = "Video(…)"
    }

    /** What it goes by where nobody knows its title: nothing of the link, whose address may hold a sign-in. */
    val ownId: String
        get() {
            val it = when (this) { is Video -> address; is Magnet -> link?.infoHash.orEmpty() }
            return MARK + MessageDigest.getInstance("SHA-256").digest(it.encodeToByteArray()).take(16).joinToString("") { b -> "%02x".format(java.util.Locale.ROOT, b) }
        }

    companion object {
        private const val MARK = "pasted:"
        private val kinds = setOf("mp4", "m4v", "mkv", "webm", "mov", "avi", "ts", "m3u8", "mpd", "flv", "wmv", "mpg", "mpeg", "m2ts")
        private val web = Regex("^https?://[^/?#\\s]", RegexOption.IGNORE_CASE)

        fun of(text: String): PastedLink? {
            val v = text.trim()
            return when {
                v.startsWith("magnet:", ignoreCase = true) || MagnetLink.hash(v) != null -> Magnet(MagnetLink.of(v))
                isVideo(v) -> Video(v)
                else -> null
            }
        }

        private fun isVideo(v: String): Boolean {
            if (!web.containsMatchIn(v)) return false
            val path = v.substringBefore('#').substringBefore('?')
            return '/' in path.substringAfter("//") && path.substringAfterLast('.', "").lowercase() in kinds
        }

        fun isOwnId(id: String) = id.startsWith(MARK)

        /** The file's own name in a video's address; null where it has none. */
        fun fileName(address: String): String? =
            address.trim().substringBefore('#').substringBefore('?').split('/').filter { it.isNotEmpty() }.drop(2).lastOrNull()?.let { percentDecoded(it) ?: it }?.takeIf { it.isNotBlank() }
    }
}

/** What a magnet link says: the torrent, its name and where to ask for it. */
data class MagnetLink(val infoHash: String, val name: String? = null, val trackers: List<String> = emptyList()) {
    /** The release's name read as a person would say it: "Dune · 2021 · 1080p" (cleanReleaseName). */
    data class Reading(val title: String, val year: Int? = null, val season: Int? = null, val episode: Int? = null, val resolution: String? = null)

    val reading: Reading?
        get() = name?.let { PTT.parse(Hay(it)) }?.let { Reading(it.title.trim(), it.year, it.season, it.episode, it.resolution) }?.takeIf { it.title.isNotEmpty() }

    /** A private tracker's address holds its user's key. */
    override fun toString() = "MagnetLink($infoHash)"

    /** The name with its dots and brackets gone, where nothing could be read of it. */
    val plainName: String?
        get() {
            val n = name?.replace(ending, "")?.replace(brackets, " ")?.replace(dots, " ")?.replace(spaces, " ")?.trim()
            if (n.isNullOrEmpty()) return null
            return if (n.codePointCount(0, n.length) > 70) n.substring(0, n.offsetByCodePoints(0, 67)).trim() + "…" else n
        }

    /** The torrent as a source, `file` being the one of its videos to play. */
    fun stream(file: TorrentSource.File? = null) = AddonStream(
        addonId = "", addonName = "", title = name, infoHash = infoHash, fileIdx = file?.index?.toDouble(), sources = trackers.map { "tracker:$it" },
        behaviorHints = (file?.path?.split('/')?.lastOrNull { it.isNotEmpty() } ?: name)?.let { AddonStream.BehaviorHints(filename = it) },
    )

    companion object {
        private val ending = Regex("\\.[a-z0-9]{2,4}$", RegexOption.IGNORE_CASE)
        private val brackets = Regex("\\[[^\\]]*\\]")
        private val dots = Regex("[._]+")
        private val spaces = Regex("\\s+")
        private val digits = Regex("[0-9a-fA-F]{40}")
        private val letters = Regex("[a-zA-Z2-7]{32}")

        /** A magnet link, or a torrent's bare hash in either spelling. */
        fun of(text: String): MagnetLink? {
            val v = text.trim()
            hash(v)?.let { return MagnetLink(it) }
            if (!v.startsWith("magnet:", ignoreCase = true)) return null
            var hash: String? = null
            var name: String? = null
            val trackers = mutableListOf<String>()
            for (field in v.substringBefore('#').substringAfter('?', "").split('&')) {
                val raw = field.substringAfter('=', "").replace('+', ' ')
                val value = percentDecoded(raw) ?: raw
                when (field.substringBefore('=')) {
                    "xt" -> if (hash == null) {
                        val at = value.indexOf("urn:btih:", ignoreCase = true)
                        if (at >= 0) hash = hash(value.substring(at + 9).takeWhile { it in '0'..'9' || it in 'a'..'z' || it in 'A'..'Z' })
                    }
                    "dn" -> if (name == null) name = value.takeIf { it.isNotBlank() }
                    "tr" -> if (value.isNotEmpty()) trackers += value
                }
            }
            return hash?.let { MagnetLink(it, name, trackers) }
        }

        /** The forty hex digits, from them or from the thirty-two letters some write instead. */
        internal fun hash(s: String): String? {
            if (digits.matches(s)) return s.lowercase()
            if (!letters.matches(s)) return null
            var held = 0
            var bits = 0
            return buildString {
                for (c in s.uppercase()) {
                    held = held shl 5 or (if (c >= 'A') c - 'A' else c - '2' + 26)
                    bits += 5
                    while (bits >= 4) {
                        bits -= 4
                        append("0123456789abcdef"[held shr bits and 15])
                        held = held and ((1 shl bits) - 1)
                    }
                }
            }
        }

        /** Which episode a file is by its name alone; "S01E02.mkv" names no title. */
        fun episode(ofFile: String): EpisodeHint =
            PTT.parse(Hay(ofFile.split('/').lastOrNull { it.isNotEmpty() } ?: ofFile)).let { EpisodeHint(it.season, it.episode) }
    }
}

/** The title a pasted torrent belongs to. */
data class MagnetMatch<T>(val meta: T, val season: Int?, val episode: Int?)

/** Cinemeta's search, and the two fields of a title it is judged by. */
class MagnetSearch<T>(
    val films: suspend (String) -> List<T>,
    val shows: suspend (String) -> List<T>,
    val name: (T) -> String,
    val releaseInfo: (T) -> String?,
) {
    /**
     * By the name the release has, among Cinemeta's films and shows (resolveMagnetMeta). A season alone
     * already says it is a show: a pack of a whole season names no episode.
     */
    suspend fun title(of: MagnetLink): MagnetMatch<T>? = coroutineScope {
        val r = of.reading?.takeIf { it.title.length >= 2 } ?: return@coroutineScope null
        suspend fun found(search: suspend (String) -> List<T>) = try { search(r.title) } catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() }
        val films = async { found(films) }
        val shows = async { found(shows) }
        val (first, second) = if (r.season != null) shows.await() to films.await() else films.await() to shows.await()
        (magnetBest(first, r.title, r.year) ?: magnetBest(second, r.title, r.year))?.let { MagnetMatch(it, r.season, r.episode) }
    }

    /** pickBestMeta: the same name, else one that begins or holds the other; the year tells namesakes apart. */
    internal fun magnetBest(list: List<T>, title: String, year: Int?): T? {
        val want = plainLetters(title)
        if (want.isEmpty()) return null
        var best: Pair<T, Int>? = null
        for (m in list) {
            val its = plainLetters(name(m))
            if (its.isEmpty()) continue
            var score = when {
                its == want -> 100
                its.startsWith(want) || want.startsWith(its) -> 60
                want in its || its in want -> 30
                else -> continue
            }
            val from = releaseInfo(m)?.take(4)?.toIntOrNull()
            if (year != null && from != null) score += if (from == year) 20 else if (abs(from - year) <= 1) 8 else 0
            if (score > (best?.second ?: -1)) best = m to score
        }
        return best?.first
    }
}

private val others = Regex("[^a-z0-9]+")

/** Latin letters and digits alone, a space between words. */
internal fun plainLetters(s: String): String = s.lowercase().replace(others, " ").trim()

/** Null where it isn't percent-encoded text: a `%` of its own, or no UTF-8. */
private fun percentDecoded(s: String): String? {
    val bytes = s.encodeToByteArray()
    val out = ByteBuffer.allocate(bytes.size)
    var i = 0
    while (i < bytes.size) {
        if (bytes[i] != '%'.code.toByte()) { out.put(bytes[i++]); continue }
        if (i + 2 >= bytes.size) return null
        val high = Character.digit(bytes[i + 1].toInt(), 16)
        val low = Character.digit(bytes[i + 2].toInt(), 16)
        if (high < 0 || low < 0) return null
        out.put((high * 16 + low).toByte())
        i += 3
    }
    out.flip()
    return try { Charsets.UTF_8.newDecoder().decode(out).toString() } catch (_: CharacterCodingException) { null }
}
