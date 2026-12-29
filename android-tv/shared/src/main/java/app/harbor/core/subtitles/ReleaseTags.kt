package app.harbor.core.subtitles

import app.harbor.core.streams.JS
import app.harbor.core.streams.Rx
import kotlin.math.max
import kotlin.math.min

/**
 * How well a subtitle's release fits the film's (release-match.ts): the same rip keeps the same timing, another cut
 * or source doesn't.
 */
class ReleaseTags private constructor(text: String, season: Int?, episode: Int?) {
    enum class Source { remux, bluray, webdl, webrip, hdtv, dvd, cam }

    val group: String? = group(text)
    val source: Source? = source(text)
    val resolution: String? = resolutionWord.firstMatch(text)?.get(0)?.lowercase() ?: if (ultra.test(text)) "2160p" else null
    val hdr: List<String> = hdrWords.filter { it.second.test(text) }.map { it.first }
    val edition: List<String> = editionWords.filter { it.second.test(text) }.map { it.first }
    var season: Int? = null
        private set
    var episode: Int? = null
        private set
    var episodeEnd: Int? = null
        private set
    val proper: Boolean = properWord.test(text)
    val repack: Boolean = repackWord.test(text)

    init {
        val m = sxe.firstMatch(text) ?: nxn.firstMatch(text)
        val a = m?.get(1)?.toIntOrNull()
        val b = m?.get(2)?.toIntOrNull()
        if (a != null && b != null) {
            this.season = a
            this.episode = b
            episodeEnd = max(b, m[3]?.toIntOrNull() ?: b)
        }
        // What is known of the episode goes before what its release is called (stream-hints.ts).
        this.season = season ?: this.season
        this.episode = episode ?: this.episode
        episodeEnd = episode ?: episodeEnd
    }

    constructor(text: String?) : this(text ?: "", null, null)

    data class Fit(
        var score: Int = 0,
        var confidence: Confidence = Confidence.low,
        var sourceRank: Int = 1,
        /** The subtitle says something about its release. */
        var known: Boolean = false,
    ) {
        enum class Confidence { wrong, low, medium, high }

        /** 0 to 99, in bands that never overlap; null where nothing is known. */
        val percent: Int?
            get() {
                if (!known) return null
                val e = max(0, score).toDouble()
                val v = when (confidence) {
                    Confidence.high -> 75 + min(e, 240.0) / 240 * 24
                    Confidence.medium -> 50 + min(e, 120.0) / 120 * 24
                    Confidence.low -> 20 + min(e, 100.0) / 100 * 29
                    Confidence.wrong -> min(e, 100.0) / 100 * 19
                }
                return JS.round(v).toInt()
            }
    }

    /** How a subtitle named `text` fits a film released as this. */
    fun fit(text: String): Fit {
        val sub = ReleaseTags(text)
        val f = Fit()
        var wrong = false
        var sameEpisode = false
        var sameCut = false
        val s = season
        val e = episode
        val ss = sub.season
        val se = sub.episode
        if (s != null && e != null && ss != null && se != null) {
            f.known = true
            if (s == ss && e >= se && e <= (sub.episodeEnd ?: se)) {
                f.score += 80
                sameEpisode = true
            } else {
                f.score -= 300
                wrong = true
            }
        }
        val sameGroup = group != null && group == sub.group
        if (sameGroup) {
            f.score += 120
            f.known = true
        }
        if (source != null && sub.source != null) {
            f.known = true
            val a = affinity(source, sub.source)
            f.sourceRank = if (a >= 1) 3 else if (a >= 0.75) 2 else 1
            if (a >= 0.75) f.score += JS.round(45 * a).toInt() else {
                f.score -= 30
                wrong = true
            }
        } else if (source != null) {
            f.score += 2
        }
        if (resolution != null && sub.resolution != null) {
            f.known = true
            f.score += if (resolution == sub.resolution) 8 else -4
        }
        if (hdr.any { it in sub.hdr }) f.score += 10
        if (edition.isNotEmpty() && sub.edition.isNotEmpty()) {
            if (edition.none { it in sub.edition }) {
                f.score -= 25
                wrong = true
            } else {
                f.score += 25
                sameCut = true
            }
        } else if (edition.isNotEmpty()) f.score -= 10 else if (sub.edition.isNotEmpty()) f.score -= 15
        f.score += if (proper && sub.proper) 6 else if (proper != sub.proper) -3 else 0
        if (repack && sub.repack) f.score += 4
        f.confidence = when {
            wrong -> Fit.Confidence.wrong
            sameGroup || (f.sourceRank == 3 && (sameEpisode || sameCut)) -> Fit.Confidence.high
            f.sourceRank >= 2 -> Fit.Confidence.medium
            else -> Fit.Confidence.low
        }
        return f
    }

    companion object {
        operator fun invoke(text: String?, season: Int?, episode: Int?): ReleaseTags = ReleaseTags(text ?: "", season, episode)

        // A word's edge as the Mac reads it: a letter of any script continues a word.
        private const val NOT_AFTER = """(?<![\p{L}\p{N}_])"""
        private const val NOT_BEFORE = """(?![\p{L}\p{N}_])"""
        private fun word(body: String, open: Boolean = false) = Rx("$NOT_AFTER(?:$body)" + if (open) "" else NOT_BEFORE, "i")

        private val resolutionWord = word("2160p|1080p|720p|576p|480p")
        private val ultra = word("4k|uhd")
        private val hdrWords = listOf(
            "dv" to word("dv|dovi|dolby[. _-]?vision"), "hdr10plus" to word("""hdr10\+|hdr10plus""", open = true),
            "hdr" to Rx("""${NOT_AFTER}hdr$NOT_BEFORE(?!10\+)""", "i"), "hlg" to word("hlg"), "sdr" to word("sdr"),
        )
        private val editionWords = listOf(
            "extended" to word("extended"), "directors" to word("director'?s?[. _-]?cut|dc"), "uncut" to word("uncut"), "unrated" to word("unrated"),
            "theatrical" to word("theatrical"), "imax" to word("imax"), "criterion" to word("criterion"), "finalcut" to word("final[. _-]?cut"),
        )
        private val properWord = word("proper")
        private val repackWord = word("repack")
        private val sxe = Rx("""(?:^|[^a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,3})(?:(?:[ ._-]*-?[ ._-]*e?)(\d{1,3}))?(?:[^a-z0-9]|$)""", "i")
        private val nxn = Rx("""(?:^|[^a-z0-9])(\d{1,2})x(\d{1,3})(?:[ ._-]*-?[ ._-]*(\d{1,3}))?(?:[^a-z0-9]|$)""", "i")

        private val groups = (
            "EVO RARBG YTS YIFY FGT PSA TBS GALAXYRG GALAXYTV MEGUSTA ION10 EZTV NTB FLUX TEPES KOGI SMURF RZEROX D3G TGX SPARKS AMIABLE " +
                "GECKOS DRONES CMRG PAHE QXR TIGOLE JOY FRAMESTOR HDMANIACS WIKI DON EBP BLURANIUM 3L BMF TRUFFLE SICFOI PMTP KINGS CAKES " +
                "SUCCESSFULCRAB ELITE TOMMY MZABI PLAYWEB XEBEC SEV NOSIVID TVSMASH MINX EDITH TEAMHD"
            ).split(' ').toSet()
        private val notGroups = setOf("MKV", "MP4", "AVI", "SRT", "ASS", "SSA", "VTT", "1080P", "720P", "2160P", "X264", "X265", "H264", "H265", "HEVC", "AAC", "DTS", "DDP5", "WEB")
        private val between = Regex("[^A-Z0-9]+")
        private val tail = Rx("""[-.]([A-Za-z0-9]{3,20})(?:\.[a-z0-9]{2,4})?\s*$""")

        private fun group(s: String): String? {
            JS.uppercased(s).split(between).firstOrNull { it in groups }?.let { return it }
            val last = tail.firstMatch(s)?.get(1)?.uppercase() ?: return null
            return last.takeIf { it !in notGroups }
        }

        private val sources = listOf(
            Source.remux to word("remux"), Source.bluray to word("blu-?ray|bd-?rip|br-?rip|bd(?:25|50)|bdmv"), Source.webrip to word("web-?rip"),
            Source.webdl to word("web-?dl|webdl|web|amzn|dsnp|hmax|atvp|nflx|pcok|itunes"), Source.hdtv to word("hdtv|pdtv|dsr"),
            Source.dvd to word("dvd-?rip|dvd-?r|dvd5|dvd9"), Source.cam to word("hd-?cam|hd-?ts|telesync|telecine|screener|camrip"),
        )

        private fun source(s: String): Source? = sources.firstOrNull { it.second.test(s) }?.first

        private fun affinity(want: Source, got: Source): Double = when {
            want == got -> 1.0
            setOf(want, got) == setOf(Source.remux, Source.bluray) -> 0.85
            setOf(want, got) == setOf(Source.webdl, Source.webrip) -> 0.75
            setOf(want, got) == setOf(Source.remux, Source.webdl) || setOf(want, got) == setOf(Source.bluray, Source.webdl) -> 0.25
            else -> 0.0
        }
    }
}
