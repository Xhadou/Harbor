package app.harbor.core.streams

import kotlin.math.max

/** A source described from what was parsed out of it, not the text its addon wrote. */
data class SourceFacts(
    /** "4K Remux", "1080p WEB-DL", or "Unknown quality". */
    val quality: String,
    /** HDR, video format, audio, edition, size: each already display text. */
    val facts: List<String>,
)

enum class SourceSort(val text: String) {
    default("default"), sizeDesc("size-desc"), sizeAsc("size-asc"), seedersDesc("seeders-desc")
}

interface SourceSortable {
    val size: Double?
    val seeders: Double?
}

object TrackLabels {
    private val channelsByCount = mapOf(1.0 to "Mono", 2.0 to "Stereo", 3.0 to "2.1", 6.0 to "5.1", 7.0 to "6.1", 8.0 to "7.1")
    private val layoutParens = Rx("""\(.*\)$""")
    private val layoutNumbers = Rx("""^\d\.\d(\.\d)?$""")
    private val unknownCount = Rx("""^unknown(\d+)$""")

    /** "5.1" for what the player reports as "5.1(side)" or as six channels. */
    fun channelLabel(layout: String?, count: Double?): String {
        val base = JS.trim(layoutParens.replaceFirst(JS.lowercased(JS.trim(layout ?: "")), ""))
        if (base == "mono") return "Mono"
        if (base == "stereo") return "Stereo"
        if (layoutNumbers.test(base)) return base
        val channels = count?.takeIf { it > 0 } ?: unknownCount.firstMatch(base)?.get(1)?.toDouble() ?: 0.0
        return if (channels > 0) channelsByCount[channels] ?: "${JS.string(channels)} ch" else base
    }
}

object SourceDescription {
    private fun sourceLabel(s: Source): String = when (s) {
        Source.other -> ""
        Source.bluRay -> "Blu-ray"
        Source.remux -> "Remux"
        else -> s.text
    }

    private fun hdrLabel(h: HDRFormat): String = if (h == HDRFormat.dv || h == HDRFormat.dvHDR10) "Dolby Vision" else h.text

    private fun videoLabel(c: Codec): String? = when (c) {
        Codec.avc -> "H.264"
        Codec.mpeg2 -> "MPEG-2"
        Codec.other -> null
        else -> c.text
    }

    private fun audioLabel(c: AudioCodec): String? = when (c) {
        AudioCodec.atmos -> "Dolby Atmos"
        AudioCodec.trueHD -> "Dolby TrueHD"
        AudioCodec.ddPlus -> "Dolby Digital+"
        AudioCodec.ac3 -> "Dolby Digital"
        AudioCodec.other -> null
        else -> c.text
    }

    fun formatSize(bytes: Double?): String? {
        if (bytes == null || !bytes.isFinite() || bytes <= 0) return null
        val gb = bytes / 1_073_741_824
        return if (gb >= 1) "${JS.toFixed(gb, 1).removeSuffix(".0")} GB" else "${JS.string(max(1.0, JS.round(bytes / 1_048_576)))} MB"
    }

    private fun audioFact(s: ParsedStream): String? {
        val layout = if (s.audio.channels > 2) TrackLabels.channelLabel(null, s.audio.channels.toDouble()) else null
        return listOfNotNull(audioLabel(s.audio.codec), layout).joinToString(" ").takeIf { it.isNotEmpty() }
    }

    fun facts(s: ParsedStream): SourceFacts {
        val statesNothing = s.resolution == Resolution.sd && s.source == Source.other && s.codec == Codec.other && s.hdrFormat == null &&
            s.audio.codec == AudioCodec.other
        val release = if (s.remux) "Remux" else sourceLabel(s.source)
        return SourceFacts(
            quality = if (statesNothing) "Unknown quality" else "${s.resolution.text} $release".trim(),
            facts = listOfNotNull(
                s.hdrFormat?.let(::hdrLabel), videoLabel(s.codec), audioFact(s), s.edition?.let(JS::trim)?.takeIf { it.isNotEmpty() }, formatSize(s.size),
            ),
        )
    }

    /** The facts no [QualityMark] stands for: the codec of the picture, a plain sound, the edition. */
    fun unmarked(s: ParsedStream): List<String> {
        val marks = QualityMark.of(s)
        val edition = s.edition?.let(JS::trim)?.takeUnless { it.isEmpty() || QualityMark.Imax in marks && it.uppercase() == "IMAX" }
        return listOfNotNull(videoLabel(s.codec), if (marks.any { it is QualityMark.Sound }) null else audioLabel(s.audio.codec), edition)
    }

    /** A stable sort; sources without the sorted value always stay at the end. */
    fun <T : SourceSortable> sort(streams: List<T>, order: SourceSort): List<T> {
        val known: (T) -> Double? = when (order) {
            SourceSort.default -> return streams
            SourceSort.sizeDesc, SourceSort.sizeAsc -> { s -> s.size?.takeIf { it > 0 } }
            SourceSort.seedersDesc -> { s -> s.seeders?.takeIf { it >= 0 } }
        }
        val (with, without) = streams.partition { known(it) != null }
        return (if (order == SourceSort.sizeAsc) with.sortedBy(known) else with.sortedByDescending(known)) + without
    }
}
