package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import app.harbor.core.streams.RxMatch
import java.util.Locale

/** One line of a subtitle, in seconds. */
data class SubCue(val start: Double, val end: Double, val text: String)

/** Reading and writing subtitle files (subtitles/parser.ts, serialize.ts). */
object SubtitleFile {
    enum class Format { srt, vtt, ass, ssa, sub;
        companion object { fun of(name: String?): Format? = entries.firstOrNull { it.name == name } }
    }

    class Opened(val cues: List<SubCue>, val format: Format?)

    /** What a saved one is called: its release or language, without what a file name can't hold. */
    fun saveName(title: String, ext: String): String {
        val base = title.ifEmpty { "subtitle" }.map { if (it in "\\/:*?\"<>|") '_' else it }.joinToString("").take(80)
        return base + "." + if (ext.isEmpty()) "srt" else ext.lowercase()
    }

    fun cues(raw: String, format: Format? = null): List<SubCue> {
        val text = raw.replace("\r\n", "\n").replace("\r", "\n").removePrefix("\uFEFF")
        val out = when (format ?: detect(text)) {
            Format.vtt -> vtt(text)
            Format.ass, Format.ssa -> ass(text)
            else -> srt(text)
        }
        return stable(out)
    }

    /** Sorted by start; lines that start together keep the file's order. */
    private fun stable(cues: List<SubCue>): List<SubCue> = cues.sortedBy { it.start }

    private val vttHead = Rx("^WEBVTT", "i")
    private val scriptInfo = Rx("""\[Script Info\]""", "i")
    private val styles = Rx("""^\[V4\+? Styles\]""", "im")

    private fun detect(text: String): Format {
        val head = JS.trim(text.take(200))
        if (vttHead.test(head)) return Format.vtt
        return if (scriptInfo.test(head) || styles.test(text)) Format.ass else Format.srt
    }

    private val gaps = Regex("\n{2,}")
    private val number = Rx("""^\d+$""")
    private val srtTimes = Rx("""(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})""")
    private val vttTimes = Rx("""(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})""")

    private fun blocks(text: String): List<List<String>> = text.split(gaps).map { b -> b.split('\n').filter { it.isNotEmpty() } }

    private fun cue(g: RxMatch, lines: List<String>): SubCue? {
        val body = lines.joinToString("\n")
        if (body.isEmpty()) return null
        return SubCue(seconds(g[1], g[2], g[3], g[4]), seconds(g[5], g[6], g[7], g[8]), plain(body))
    }

    private fun srt(text: String): List<SubCue> = blocks(text).mapNotNull { lines ->
        if (lines.size < 2) return@mapNotNull null
        val at = if (number.test(JS.trim(lines[0]))) 1 else 0
        val g = srtTimes.firstMatch(lines[at]) ?: return@mapNotNull null
        cue(g, lines.drop(at + 1))
    }

    private val vttTop = Rx("""^WEBVTT[^\n]*\n+""", "i")
    private fun vtt(text: String): List<SubCue> = blocks(vttTop.replaceFirst(text, "")).mapNotNull { lines ->
        val at = lines.indexOfFirst { "-->" in it }
        if (at < 0) return@mapNotNull null
        val g = vttTimes.firstMatch(lines[at]) ?: return@mapNotNull null
        cue(g, lines.drop(at + 1))
    }

    private val assTime = Rx("""(\d+):(\d{2}):(\d{2})\.(\d{1,3})""")
    private val events = Rx("""\[Events\]""", "i")
    private fun ass(text: String): List<SubCue> {
        val from = events.firstMatch(text) ?: return emptyList()
        val out = mutableListOf<SubCue>()
        var format: List<String>? = null
        fun time(s: String) = assTime.firstMatch(s)?.let { seconds(it[1], it[2], it[3], it[4]) }
        for (line in text.substring(from.start).split('\n')) {
            if (line.startsWith("Format:")) {
                format = line.removePrefix("Format:").split(',').map { JS.lowercased(JS.trim(it)) }
                continue
            }
            val f = format ?: continue
            if (!line.startsWith("Dialogue:")) continue
            val s = f.indexOf("start")
            val e = f.indexOf("end")
            val t = f.indexOf("text")
            if (s < 0 || e < 0 || t < 0) continue
            val raw = line.removePrefix("Dialogue:").split(',')
            if (raw.size < f.size) continue
            val parts = raw.subList(0, f.size - 1).map(JS::trim) + raw.subList(f.size - 1, raw.size).joinToString(",")
            val start = time(parts[s]) ?: continue
            val end = time(parts[e]) ?: continue
            val body = assPlain(parts[t])
            if (body.isNotEmpty()) out += SubCue(start, end, body)
        }
        return out
    }

    private val braces = Rx("""\{[^}]*\}""")
    private val tags = Rx("<[^>]+>")

    private fun assPlain(s: String): String = JS.trim(braces.replaceAll(s, "").replace("\\N", "\n").replace("\\n", " ").replace("\\h", " "))

    private fun plain(s: String): String = braces.replaceAll(tags.replaceAll(s, ""), "")
        .replace("\\N", "\n").replace("&nbsp;", " ").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'")

    private fun seconds(h: String?, m: String?, s: String?, ms: String?): Double {
        fun n(t: String?) = t?.toDoubleOrNull() ?: 0.0
        return n(h) * 3600 + n(m) * 60 + n(s) + n(((ms ?: "") + "000").take(3)) / 1000
    }

    fun srt(cues: List<SubCue>): String =
        stable(cues).mapIndexed { i, c -> "${i + 1}\n${clock(c.start, ',')} --> ${clock(c.end, ',')}\n${c.text}" }.joinToString("\n\n") + "\n"

    fun vtt(cues: List<SubCue>): String =
        "WEBVTT\n\n" + stable(cues).joinToString("\n\n") { "${clock(it.start, '.', true)} --> ${clock(it.end, '.', true)}\n${it.text}" } + "\n"

    private fun clock(sec: Double, dot: Char, short: Boolean = false): String {
        val ms = JS.round(sec * 1000).toLong()
        val h = ms / 3_600_000
        val rest = String.format(Locale.ROOT, "%02d:%02d%c%03d", ms % 3_600_000 / 60_000, ms % 60_000 / 1000, dot, ms % 1000)
        return if (short && h == 0L) rest else String.format(Locale.ROOT, "%02d:", h) + rest
    }

    private val ending = Rx("""\.(srt|vtt|ass|ssa)(?:$|[?#\s])""")

    /** The lines of a subtitle the player has open. Its format is null where writing it again would lose something or it isn't known. */
    fun opened(data: ByteArray, name: String, codec: String?, lang: String?): Opened {
        val ext = ending.firstMatch(name.lowercase())?.get(1)
        val c = codec?.lowercase() ?: ""
        val format = Format.of(ext) ?: when {
            "ass" in c -> Format.ass
            "ssa" in c -> Format.ssa
            "vtt" in c -> Format.vtt
            "subrip" in c || "srt" in c -> Format.srt
            else -> null
        }
        return Opened(cues(SubtitleText(data, lang = lang).text, format), format)
    }

    fun written(cues: List<SubCue>, format: Format): String = if (format == Format.vtt) vtt(cues) else srt(cues)
}
