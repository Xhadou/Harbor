package app.harbor.core.picker

import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecProfileLevel
import android.media.MediaCodecList
import android.os.Build
import app.harbor.core.streams.Codec
import app.harbor.core.streams.HDRFormat
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.Resolution
import app.harbor.core.streams.Rx
import kotlin.math.max
import kotlin.math.min

/** One way this device has of decoding a picture: up to so many bits, and up to this size. */
data class VideoDecoder(val codec: Codec, val bitDepth: Int, val width: Int, val height: Int)

/** Whether a source can be shown on this device, and what it lacks where it can't. */
enum class Playable {
    yes, noDecoder, tooDeep, tooLarge;

    val plays: Boolean get() = this == yes
}

/**
 * What this phone's decoders manage. It marks sources and never moves them; what starts by itself takes the
 * first that plays. A source that does not say what it is made of counts as playable, and so does every one
 * where the phone named no decoder.
 */
class PlayableHere(private val decoders: List<VideoDecoder>) {
    fun check(stream: ParsedStream): Playable {
        if (decoders.isEmpty() || stream.stream.opensPage) return Playable.yes
        val words = with(stream.stream) { listOfNotNull(name, title, description, hintedFilename) }.joinToString("\n")
        val codec = codec(stream, words) ?: return Playable.yes
        val able = decoders.filter { it.codec == codec }.ifEmpty { return Playable.noDecoder }
        val depth = depth(stream, codec, words)
        val deep = able.filter { it.bitDepth >= depth }.ifEmpty { return Playable.tooDeep }
        val (width, height) = size(stream.resolution)
        return if (deep.any { max(it.width, it.height) >= width && min(it.width, it.height) >= height }) Playable.yes else Playable.tooLarge
    }

    /** The parser, like the Mac's, never answers AV1 or VP9: there every codec plays and it only ranks by them. */
    private fun codec(s: ParsedStream, words: String): Codec? = when {
        s.codec != Codec.other -> s.codec
        av1.test(words) -> Codec.av1
        vp9.test(words) -> Codec.vp9
        else -> null
    }

    private fun depth(s: ParsedStream, codec: Codec, words: String): Int {
        // "24bit" is a sound. A "12bit" of Dolby Vision counts a layer that ordinary decoders pass over.
        val dolbyVision = s.hdrFormat == HDRFormat.dv || s.hdrFormat == HDRFormat.dvHDR10
        val said = s.audio.bitDepth
        if (said == 10 || said == 12) return if (dolbyVision) 10 else said
        if (hi10.test(words)) return 10
        // HDR is ten bits in every codec made for it. On H.264 the word is a mistake or a picture made brighter.
        return if (s.hdrFormat != null && codec != Codec.avc && codec != Codec.mpeg2) 10 else 8
    }

    /** "SD" is also what the parser says when it read no resolution. */
    private fun size(r: Resolution): Pair<Int, Int> = when (r) {
        Resolution.k4 -> 3840 to 2160
        Resolution.p1080 -> 1920 to 1080
        Resolution.p720 -> 1280 to 720
        Resolution.p480, Resolution.sd -> 0 to 0
    }

    companion object {
        private val hi10 = Rx("""\bhi10p?\b""", "i")
        private val av1 = Rx("""\bav0?1\b""", "i")
        private val vp9 = Rx("""\bvp9\b""", "i")

        private val types = mapOf(
            "video/avc" to Codec.avc, "video/hevc" to Codec.hevc, "video/av01" to Codec.av1, "video/x-vnd.on2.vp9" to Codec.vp9, "video/mpeg2" to Codec.mpeg2,
        )
        private val tenBits = mapOf(
            Codec.avc to setOf(CodecProfileLevel.AVCProfileHigh10, CodecProfileLevel.AVCProfileHigh422, CodecProfileLevel.AVCProfileHigh444),
            Codec.hevc to setOf(CodecProfileLevel.HEVCProfileMain10, CodecProfileLevel.HEVCProfileMain10HDR10, CodecProfileLevel.HEVCProfileMain10HDR10Plus),
            Codec.av1 to setOf(CodecProfileLevel.AV1ProfileMain10, CodecProfileLevel.AV1ProfileMain10HDR10, CodecProfileLevel.AV1ProfileMain10HDR10Plus),
            Codec.vp9 to setOf(
                CodecProfileLevel.VP9Profile2, CodecProfileLevel.VP9Profile3, CodecProfileLevel.VP9Profile2HDR, CodecProfileLevel.VP9Profile3HDR,
                CodecProfileLevel.VP9Profile2HDR10Plus, CodecProfileLevel.VP9Profile3HDR10Plus,
            ),
        )

        /** Software keeps up with 1080p on a phone, and not with four times as much. */
        private const val softwareMost = 2048

        /** Asks the phone. It takes a moment the first time: not on the main thread. */
        fun fromDevice(): PlayableHere = PlayableHere(
            try {
                MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { !it.isEncoder }.flatMap(::decoders)
            } catch (_: RuntimeException) {
                emptyList()
            },
        )

        private fun decoders(info: MediaCodecInfo): List<VideoDecoder> = info.supportedTypes.mapNotNull { type ->
            val codec = types[type.lowercase()] ?: return@mapNotNull null
            // A decoder that describes itself wrongly is left out, and the others stay.
            val can = try { info.getCapabilitiesForType(type) } catch (_: IllegalArgumentException) { return@mapNotNull null }
            val video = can.videoCapabilities ?: return@mapNotNull null
            val most = if (isSoftware(info)) softwareMost else Int.MAX_VALUE
            val deep = can.profileLevels.orEmpty().any { it.profile in tenBits[codec].orEmpty() }
            VideoDecoder(codec, if (deep) 10 else 8, min(video.supportedWidths.upper, most), min(video.supportedHeights.upper, most))
        }

        private fun isSoftware(info: MediaCodecInfo): Boolean =
            if (Build.VERSION.SDK_INT >= 29) info.isSoftwareOnly else info.name.lowercase().let { it.startsWith("omx.google.") || it.startsWith("c2.android.") }
    }
}
