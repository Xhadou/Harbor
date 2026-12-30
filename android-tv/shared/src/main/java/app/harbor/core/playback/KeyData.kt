package app.harbor.core.playback

import java.io.ByteArrayOutputStream

/** What a decoder is told before the first picture, and a key picture's data the way Android's decoders take it. */
class KeyData private constructor(
    /** The film's own setup, in front of every picture: a decoder that was emptied has forgotten it. */
    val setup: ByteArray,
    /** How many bytes tell a unit's length; 0 where the data goes as it is. */
    private val length: Int,
    /** More than eight bits a colour; null where only the pictures tell. */
    val deep: Boolean?,
) {
    /** One picture with all it takes. */
    fun ready(data: ByteArray): ByteArray {
        if (length == 0) return setup + data
        val out = ByteArrayOutputStream(setup.size + data.size + 64)
        out.write(setup)
        var at = 0
        while (at + length < data.size) {
            val n = FilmIndex.number(data, at, at + length)
            at += length
            if (n <= 0 || n > data.size - at) throw FilmIndex.Failure.Damaged()
            out.write(START); out.write(data, at, n.toInt())
            at += n.toInt()
        }
        return out.toByteArray()
    }

    companion object {
        private val START = byteArrayOf(0, 0, 0, 1)

        fun of(index: FilmIndex): KeyData = try { of(index.codec, index.setup) } catch (_: RuntimeException) { throw FilmIndex.Failure.Damaged() }

        private fun of(codec: FilmIndex.Codec, b: ByteArray): KeyData {
            fun u(at: Int) = b[at].toInt() and 0xFF
            val sets = ByteArrayOutputStream()
            var found = 0
            var at = 0
            fun take(count: Int, wanted: Boolean) = repeat(count) {
                val n = u(at) shl 8 or u(at + 1)
                if (n == 0 || at + 2 + n > b.size) throw IndexOutOfBoundsException()
                if (wanted) { sets.write(START); sets.write(b, at + 2, n); found++ }
                at += 2 + n
            }
            return when (codec) {
                FilmIndex.Codec.H264 -> {
                    at = 6
                    take(u(5) and 31, true)
                    at++
                    take(u(at - 1), true)
                    require(found >= 2)
                    // High 10 and those above it.
                    KeyData(sets.toByteArray(), (u(4) and 3) + 1, u(1) in setOf(110, 122, 244))
                }
                FilmIndex.Codec.HEVC -> {
                    at = 23
                    repeat(u(22)) {
                        val kind = u(at) and 63
                        val count = u(at + 1) shl 8 or u(at + 2)
                        at += 3
                        // Its three kinds of set; notes of the encoder are none.
                        take(count, kind in 32..34)
                    }
                    require(found >= 3)
                    KeyData(sets.toByteArray(), (u(21) and 3) + 1, u(17) and 7 > 0)
                }
                FilmIndex.Codec.AV1 -> KeyData(b.copyOfRange(4, b.size), 0, u(2) and 0x40 != 0)
                FilmIndex.Codec.VP9 -> KeyData(ByteArray(0), 0, null)
            }
        }

        /** Whether a VP9 picture has more than eight bits: its profile stands in its first byte. */
        fun deepVP9(data: ByteArray): Boolean = data.isNotEmpty() && data[0].toInt() and 0x10 != 0
    }
}
