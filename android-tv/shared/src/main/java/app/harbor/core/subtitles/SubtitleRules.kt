package app.harbor.core.subtitles

import app.harbor.core.base.trKey
import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import app.harbor.core.streams.StreamClock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale
import kotlin.math.abs

/** Where the choice of subtitles is kept, by key. */
interface SubtitleStore {
    fun string(key: String): String?
    fun set(value: String, key: String)
}

/**
 * Which subtitle the viewer chose for a film or an episode (subtitles/subtitle-memory.ts), in the released app's own
 * shape: what it wrote beside is left alone.
 */
class SubtitleMemory(private val store: SubtitleStore) {
    private val all: Map<String, kotlinx.serialization.json.JsonElement>
        get() = store.string(KEY)?.let { runCatching { Json.parseToJsonElement(it) as? JsonObject }.getOrNull() }.orEmpty()

    fun get(media: String): JsonObject? = all[media] as? JsonObject

    fun set(media: String, choice: Map<String, kotlinx.serialization.json.JsonElement>, now: Long = System.currentTimeMillis()) {
        val o = LinkedHashMap(all)
        o[media] = JsonObject(choice.filterValues { it !is JsonNull } + ("updatedAt" to JsonPrimitive(now)))
        if (o.size > LIMIT) {
            o.entries.map { it.key to (((it.value as? JsonObject)?.get("updatedAt") as? JsonPrimitive)?.content?.toDoubleOrNull() ?: 0.0) }
                .sortedByDescending { it.second }.drop(LIMIT).forEach { o.remove(it.first) }
        }
        store.set(JsonObject(o).toString(), KEY)
    }

    fun forget(media: String) {
        val o = LinkedHashMap(all)
        if (o.remove(media) == null) return
        store.set(JsonObject(o).toString(), KEY)
    }

    companion object {
        const val KEY = "harbor.subtitle.memory.v1"
        const val LIMIT = 500
        private val spaces = Regex("\\s+")
        private val web = Regex("^(https?|blob|data):", RegexOption.IGNORE_CASE)

        fun media(id: String, season: Int?, episode: Int?): String = "$id|${season ?: ""}|${episode ?: ""}"

        private fun part(s: String?): String = JS.lowercased(JS.trim(s ?: "")).split(spaces).filter { it.isNotEmpty() }.joinToString(" ").take(180)

        /** Names the release without its link, which can hold a sign-in. The same torrent through another service is the same release. */
        fun stream(infoHash: String?, file: Int?, addon: String? = null, group: String? = null, title: String? = null, source: String? = null, resolution: String? = null, size: Long? = null): String? {
            val hash = part(infoHash)
            if (hash.isNotEmpty()) return "torrent:$hash:${file ?: ""}"
            val parts = listOf(addon, group, title, source, resolution).map(::part) + (size?.takeIf { it > 0 }?.toString() ?: "")
            return if (parts.any { it.isNotEmpty() }) "release:" + parts.joinToString("|") else null
        }

        private fun text(o: JsonObject, k: String) = (o[k] as? JsonPrimitive)?.takeIf { it.isString }?.content

        /** Whether it was chosen for this release: a file fits one, "off" and the film's own tracks all. */
        fun applies(choice: JsonObject, stream: String?): Boolean =
            text(choice, "source").isNullOrEmpty() || stream == null || text(choice, "streamKey") == stream

        /** The viewer's own file it names, if it is one. */
        fun file(choice: JsonObject): String? {
            if ((choice["imported"] as? JsonPrimitive)?.content != "true") return null
            return text(choice, "source")?.takeIf { it.isNotEmpty() && !web.containsMatchIn(it) }
        }

        /** The one found online that it names, to be fetched from where it was. */
        fun online(choice: JsonObject): OnlineSubtitle? {
            val url = text(choice, "source")?.takeIf { it.startsWith("http") } ?: return null
            return OnlineSubtitle("kept", url, text(choice, "lang") ?: "", OnlineSubtitle.Source.addon, title = text(choice, "title"))
        }
    }
}

/** Holding a few found subtitles against the film's sound before one of them shows (candidate-preflight.ts). */
object SubtitlePreflight {
    /** How many are fetched. */
    const val MOST = 3

    data class Quality(val ncc: Double, val coverage: Double, val z: Double) {
        internal val isValid get() = ncc.isFinite() && coverage.isFinite() && z.isFinite() && abs(ncc) <= 1 && coverage in 0.0..1.0
    }

    /** As it lies, and moved to where it would lie best. */
    data class Measure(val asIs: Quality, val best: Quality? = null, val offset: Double? = null, val ratio: Double? = null)

    enum class Timing {
        aligned, shifted, drifting, unknown,
        /** Made for another cut, or its times are broken: never picked by itself. */
        otherCut, invalid;

        val mayShow: Boolean get() = this != otherCut && this != invalid
    }

    /** Whether its lines can be right at all; null where there are too few to say. */
    private fun isSane(cues: List<SubCue>, duration: Double): Boolean? {
        if (cues.size < 4) return null
        var before = -1.0
        for (c in cues) {
            if (!(c.start.isFinite() && c.end.isFinite() && c.start >= 0 && c.end > c.start && c.start >= before && (duration <= 0 || c.end <= duration * 1.25 + 300))) return false
            before = c.start
        }
        return true
    }

    fun timing(m: Measure?, cues: List<SubCue>, duration: Double): Timing {
        val sane = isSane(cues, duration) ?: return Timing.unknown
        if (!sane) return Timing.invalid
        if (m == null || !m.asIs.isValid) return Timing.unknown
        if (m.asIs.ncc >= 0.75 && m.asIs.coverage >= 0.65 && m.asIs.z >= 4) return Timing.aligned
        val b = m.best
        val o = m.offset
        val r = m.ratio
        if (b != null && b.isValid && o != null && r != null && o.isFinite() && r.isFinite() &&
            b.ncc >= 0.55 && b.coverage >= 0.55 && b.z >= 4 && b.ncc >= m.asIs.ncc + 0.08 && abs(o) <= 60 && abs(r - 1) <= 0.08
        ) {
            if (abs(r - 1) > 0.0015) return Timing.drifting
            if (abs(o) >= 0.25) return Timing.shifted
        }
        return Timing.otherCut
    }

    /** The one to show: the first that fits the sound, else the first that may show at all. In the order they were ranked. */
    fun pick(timings: List<Timing>): Int? =
        timings.indexOf(Timing.aligned).takeIf { it >= 0 } ?: timings.indexOfFirst { it.mayShow }.takeIf { it >= 0 }
}

/** The frame rate a subtitle was written for, where it isn't the film's (player/subtitle-fps.ts). */
object SubtitleRate {
    val presets = listOf(
        "23.976" to 24_000.0 / 1_001, "24" to 24.0, "25" to 25.0, "29.97" to 30_000.0 / 1_001, "30" to 30.0, "50" to 50.0, "59.94" to 60_000.0 / 1_001, "60" to 60.0,
    )

    fun parse(s: String): Double? = s.trim().replace(",", ".").toDoubleOrNull()?.takeIf { it.isFinite() && it in 1.0..240.0 }
    fun same(a: Double, b: Double): Boolean = abs(a - b) < 0.001
    fun preset(v: Double): String? = presets.firstOrNull { same(it.second, v) }?.first

    /** "23.976", "25", "24.5". */
    fun text(v: Double?, digits: Int = 6): String {
        if (v == null || !v.isFinite() || v <= 0) return "-"
        preset(v)?.let { return it }
        val s = String.format(Locale.ROOT, "%.${digits}f", v)
        return if ('.' in s) s.trimEnd('0').trimEnd('.') else s
    }

    /** A subtitle made of pictures has times of its own, which are left as they are. */
    fun isPictures(codec: String?): Boolean {
        val c = (codec ?: "").uppercase()
        return listOf("PGS", "HDMV", "DVD_SUB", "DVD SUBTITLE", "DVB", "VOBSUB", "XSUB").any { it in c }
    }

    /** Why it can't be changed now, in the released app's words; null when it can. */
    fun refusal(hasTrack: Boolean, pictures: Boolean, second: Boolean, synced: Boolean, film: Double?): String? = when {
        !hasTrack -> trKey("Select a subtitle track first.")
        pictures -> trKey("Subtitle FPS conversion is only available for text-based subtitles.")
        second -> trKey("Subtitle FPS is unavailable while a secondary subtitle is active.")
        synced -> trKey("Turn off Auto Sync before changing subtitle FPS.")
        film == null -> trKey("Video FPS is unavailable.")
        else -> null
    }
}

/** "Dark S02E03 (2017)" as somebody types it to find a title's subtitles (subtitles/title-search.ts). */
data class TitleQuery(val title: String, val year: String?, val season: Int?, val episode: Int?) {
    val canSearch: Boolean get() = title.length >= 2

    class Facts(val id: String, val name: String, val isMovie: Boolean, val year: String?)

    /** Those that fit what was typed first; `playing` is the title on screen, which wins among equals. */
    fun <T> ranked(all: List<T>, playing: String?, facts: (T) -> Facts): List<T> {
        val want = title.lowercase()
        fun score(t: T): Int {
            val f = facts(t)
            val name = f.name.lowercase()
            var n = if (f.id == playing) 90 else 0
            n += if (name == want) 100 else if (name.startsWith(want)) 50 else if (want in name) 20 else 0
            if (season != null) { if (!f.isMovie) n += 40 } else if (f.isMovie) n += 10
            if (year != null && f.year == year) n += 60
            return n
        }
        return all.map { it to score(it) }.sortedByDescending { it.second }.map { it.first }
    }

    companion object {
        private val forms = listOf(Rx("""\bS(\d{1,2})\s*[.\s-]?\s*E(\d{1,3})\b""", "i"), Rx("""\b(\d{1,2})x(\d{1,3})\b""", "i"))
        private val aYear = Rx("""\(?\b(19\d{2}|20\d{2})\b\)?""")
        private val brackets = Regex("[()\\[\\]{}]")
        private val spaces = Regex("\\s+")

        private fun tidy(s: String): String = s.replace(brackets, " ").replace(spaces, " ").trim()

        fun of(typed: String): TitleQuery {
            var s = " $typed "
            var season: Int? = null
            var episode: Int? = null
            var year: String? = null
            for (form in forms) {
                val m = form.firstMatch(s) ?: continue
                season = m[1]!!.toInt()
                episode = m[2]!!.toInt()
                s = s.substring(0, m.start) + " " + s.substring(m.end)
                break
            }
            // A title that is nothing but a year ("1917") keeps it.
            aYear.firstMatch(s)?.let { m ->
                val rest = s.substring(0, m.start) + " " + s.substring(m.end)
                if (tidy(rest).isNotEmpty()) {
                    year = m[1]
                    s = rest
                }
            }
            return TitleQuery(tidy(s), year, season, episode)
        }
    }
}
