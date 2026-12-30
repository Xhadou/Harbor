package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.max

/** What is known of a subtitle before it is fetched: which file of a season's archive it means and how its bytes read. */
data class SubtitleHints(
    val format: SubtitleFile.Format? = null,
    val encoding: String? = null,
    val lang: String? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val release: String? = null,
    val file: String? = null,
    val duration: Double? = null,
)

/** A subtitle ready to show: decoded, checked, out of its archive. */
data class ReadySubtitle(
    val format: SubtitleFile.Format,
    val cues: List<SubCue>,
    val text: String,
    val encoding: String,
    val name: String,
    val fromArchive: Boolean,
)

/** Fetching and reading an online subtitle (subtitles/prepare.ts). A season's archive is many files to read: [work] does that. */
class SubtitleDownload(
    private val http: SubtitleHTTP = OkHttpSubtitleHTTP(),
    private val keys: SubtitleKeys = SubtitleKeys(),
    private val work: CoroutineDispatcher = Dispatchers.Default,
) {
    /** `trusted` is for a subtitle of an add-on on the viewer's own network. Throws `SubtitleProblem`. */
    suspend fun fetch(url: String, hints: SubtitleHints, trusted: Boolean = false): ReadySubtitle {
        if (!(trusted || SubtitleAddress.isSafe(url) || http.isStandIn)) throw SubtitleProblem.Unreachable()
        val answer = http.get(keys.signed(url, mapOf("User-Agent" to "Harbor")), 15.0, NETWORK_LIMIT, trusted)
        if (answer.status == 429) throw SubtitleProblem.Limited()
        if (!answer.ok) throw SubtitleProblem.Unreachable()
        if (answer.header("content-disposition")?.let(translating::test) == true) throw SubtitleProblem.Translating()
        return withContext(work) { read(answer.body, url, hints) }
    }

    /** A file the viewer opens. Throws `SubtitleProblem`. */
    suspend fun own(name: String, bytes: ByteArray): ReadySubtitle = withContext(work) { read(bytes, name, SubtitleHints(file = name)) }

    companion object {
        const val NETWORK_LIMIT = 12 shl 20
        private val translating = Rx("""filename\s*=\s*"?(?:translating|click_to_translate)_""", "i")

        fun read(input: ByteArray, url: String, hints: SubtitleHints, minimum: Int = 2): ReadySubtitle {
            if (input.size > NETWORK_LIMIT) throw SubtitleProblem.TooLarge()
            var data = input
            if (data.size >= 2 && data[0] == 0x1F.toByte() && data[1] == 0x8B.toByte()) {
                data = SubtitleArchive.gunzip(data, SubtitleArchive.FILE_LIMIT) ?: throw SubtitleProblem.BadArchive()
            }
            val zip = SubtitleArchive.isZip(data)
            if (!zip && data.size > SubtitleArchive.FILE_LIMIT) throw SubtitleProblem.TooLarge()
            val files = if (zip) SubtitleArchive.entries(data) else listOf((hints.file ?: url) to data)
            var best: ReadySubtitle? = null
            var most = 0
            var readable = false
            var known = false
            for ((name, bytes) in files) {
                val t = SubtitleText(bytes, hints.encoding, hints.lang)
                if (!t.healthy) continue
                readable = true
                val format = format(name, if (zip) null else hints.format, t.text) ?: continue
                known = true
                val cues = SubtitleFile.cues(t.text, format)
                if (!isValid(cues, hints.duration, minimum)) continue
                val score = score(name, hints)
                if (score <= -10_000) continue
                if (best == null || score > most || (score == most && name < best.name)) {
                    best = ReadySubtitle(format, cues, t.text, t.encoding, name, zip)
                    most = score
                }
            }
            return best ?: throw if (!readable) SubtitleProblem.Unreadable() else if (known) SubtitleProblem.NoLines() else SubtitleProblem.NoSubtitle()
        }

        private val srtHead = Rx("""\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->""")
        private fun format(name: String, hint: SubtitleFile.Format?, text: String): SubtitleFile.Format? {
            if (hint != null && hint != SubtitleFile.Format.sub) return hint
            SubtitleFile.Format.of(SubtitleArchive.ext(name))?.let { if (it != SubtitleFile.Format.sub) return it }
            val head = text.take(2000)
            val low = head.lowercase()
            if (JS.trim(low).startsWith("webvtt")) return SubtitleFile.Format.vtt
            if ("[script info]" in low || "[v4+ styles]" in low) return SubtitleFile.Format.ass
            if ("[v4 styles]" in low) return SubtitleFile.Format.ssa
            return if (srtHead.test(head)) SubtitleFile.Format.srt else null
        }

        fun isValid(cues: List<SubCue>, duration: Double?, minimum: Int): Boolean {
            if (cues.size < minimum || cues.isEmpty()) return false
            if (!cues.all { it.start >= 0 && it.end > it.start && it.end - it.start <= 120 }) return false
            if (duration != null && duration > 0 && cues.last().end > duration * 1.25 + 300) return false
            return cues.last().end - cues.first().start >= 1
        }

        // Which file of an archive.

        private val sxe = Rx("""(?:^|[^a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,3})(?:[^a-z0-9]|$)""", "i")
        private val nxn = Rx("""(?:^|[^0-9])(\d{1,2})x(\d{1,3})(?:[^0-9]|$)""", "i")
        private val words = Regex("[^\\p{L}\\p{N}]+")
        private val dashed = Regex("[^\\p{L}\\p{N}\\-]+")
        private val ending = Rx("""\.[a-z0-9]{2,4}$""", "i")

        private fun tokens(s: String?): Set<String> = ending.replaceFirst(JS.lowercased(s ?: ""), "").split(words).filter { it.length >= 2 }.toSet()

        fun score(name: String, hints: SubtitleHints): Int {
            var score = 0
            if (hints.season != null && hints.episode != null) {
                val g = sxe.firstMatch(name) ?: nxn.firstMatch(name)
                val fs = g?.get(1)?.toIntOrNull()
                val fe = g?.get(2)?.toIntOrNull()
                if (fs != null && fe != null) {
                    if (fs != hints.season || fe != hints.episode) return -10_000
                    score += 300
                }
            }
            val wanted = SubLang.normalize(hints.lang)
            if (wanted.isNotEmpty()) {
                val base = SubLang.base(wanted)
                val full = SubLang.name(wanted).lowercase()
                val says = JS.lowercased(name).split(dashed).any { w ->
                    w.isNotEmpty() && SubLang.normalize(w).let { n -> w == wanted || w == base || w == full || n == wanted || n == base }
                }
                if (says) score += 1000
            }
            val own = tokens(name)
            fun overlap(other: Set<String>) = if (own.isEmpty() || other.isEmpty()) 0.0 else own.intersect(other).size.toDouble() / max(own.size, other.size)
            score += JS.round(overlap(tokens(hints.release)) * 180).toInt() + JS.round(overlap(tokens(hints.file)) * 220).toInt()
            val file = JS.lowercased(ending.replaceFirst(hints.file ?: "", ""))
            val last = name.split('/', '\\').lastOrNull { it.isNotEmpty() } ?: name
            if (file.isNotEmpty() && file == JS.lowercased(ending.replaceFirst(last, ""))) score += 500
            return score
        }
    }
}
