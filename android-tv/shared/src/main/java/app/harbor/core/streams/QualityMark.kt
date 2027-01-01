package app.harbor.core.streams

import app.harbor.core.picker.SourceTable
import app.harbor.core.picker.opensPage

/** What a film's picture and sound are, and what it was made from, each as one mark (QualityMarks.swift). */
sealed interface QualityMark {
    enum class From { Disc, Web, Broadcast, Camera }
    enum class Light(val text: String) { DolbyVision("Dolby Vision"), Hdr10Plus("HDR10+"), Hdr10("HDR10"), Hdr("HDR"), Hlg("HLG") }
    enum class Heard(val text: String) {
        Atmos("Dolby Atmos"), TrueHd("Dolby TrueHD"), DigitalPlus("Dolby Digital+"), Digital("Dolby Digital"), DtsHdMa("DTS-HD Master Audio"), Dts("DTS"),
    }

    val label: String

    /** "4K", "1080p". */
    data class Picture(override val label: String) : QualityMark
    data class Release(val from: From, override val label: String) : QualityMark
    data class Range(val light: Light) : QualityMark { override val label get() = light.text }
    data object Imax : QualityMark { override val label get() = "IMAX" }
    data class Sound(val heard: Heard) : QualityMark { override val label get() = heard.text }
    /** "5.1", "7.1". */
    data class Channels(override val label: String) : QualityMark

    companion object {
        /** The three that matter while it plays: how sharp, how bright, and the sound. */
        fun brief(all: List<QualityMark>): List<QualityMark> = all.filter { it is Picture || it is Range || it is Sound }

        /** What a source says of itself. */
        fun of(p: ParsedStream): List<QualityMark> {
            if (p.stream.opensPage) return emptyList()
            // The parser answers "SD" where it read nothing at all.
            val picture = SourceTable.resolution(p)?.let { Picture(it.text) }
            return listOfNotNull(picture, release(p), light(p.hdrFormat)?.let(::Range), edition(p), heard(p)?.let(::Sound), channels(p.audio.channels))
        }

        /**
         * What really plays, as the player has it, with what only the source can say: what it was made from, and what lies
         * inside a sound that is otherwise like any other of its kind.
         */
        fun playing(width: Int, height: Int, light: Light?, heard: Heard?, channels: Int, source: ParsedStream?): List<QualityMark> {
            val range = if (light == null || light == Light.DolbyVision) light else light(source?.hdrFormat) ?: light
            val said = source?.let(::heard)
            val sound = when (heard) {
                Heard.DigitalPlus, Heard.TrueHd -> if (said == Heard.Atmos) said else heard
                Heard.Dts -> if (said == Heard.DtsHdMa) said else heard
                else -> heard
            }
            return listOfNotNull(resolution(width, height)?.let(::Picture), source?.let(::release), range?.let(::Range), source?.let(::edition), sound?.let(::Sound), channels(channels))
        }

        // The nearest size: a 1080p film without its black bars can be 1916 by 796.
        private fun resolution(width: Int, height: Int): String? = when {
            width <= 0 && height <= 0 -> null
            height >= 1944 || width >= 3456 -> "4K"
            height >= 1296 || width >= 2304 -> "1440p"
            height >= 972 || width >= 1728 -> "1080p"
            height >= 648 || width >= 1152 -> "720p"
            height >= 432 || width >= 768 -> "480p"
            else -> "SD"
        }

        private fun release(p: ParsedStream): QualityMark? = if (p.remux) Release(From.Disc, "Remux") else when (p.source) {
            Source.remux -> Release(From.Disc, "Remux")
            Source.bluRay -> Release(From.Disc, "Blu-ray")
            Source.bdRip, Source.dvdRip -> Release(From.Disc, p.source.text)
            Source.webDL, Source.webRip, Source.hdRip -> Release(From.Web, p.source.text)
            Source.hdtv -> Release(From.Broadcast, p.source.text)
            Source.cam, Source.ts, Source.hdts, Source.tc, Source.scr -> Release(From.Camera, p.source.text)
            Source.other -> null
        }

        private fun light(f: HDRFormat?): Light? = when (f) {
            HDRFormat.dv, HDRFormat.dvHDR10 -> Light.DolbyVision
            HDRFormat.hdr10Plus -> Light.Hdr10Plus
            HDRFormat.hdr10 -> Light.Hdr10
            HDRFormat.hlg -> Light.Hlg
            null -> null
        }

        private fun edition(p: ParsedStream): QualityMark? = Imax.takeIf { p.edition?.uppercase()?.contains("IMAX") == true }

        private fun heard(p: ParsedStream): Heard? = if (SourceTable.hasAtmos(p)) Heard.Atmos else when (p.audio.codec) {
            AudioCodec.trueHD -> Heard.TrueHd
            AudioCodec.ddPlus -> Heard.DigitalPlus
            AudioCodec.ac3 -> Heard.Digital
            AudioCodec.dtsHDMA -> Heard.DtsHdMa
            AudioCodec.dts -> Heard.Dts
            else -> null
        }

        /** Only of a sound that comes from around the room. */
        private fun channels(n: Int): QualityMark? = if (n > 5) Channels(TrackLabels.channelLabel(null, n.toDouble())) else null
    }
}
