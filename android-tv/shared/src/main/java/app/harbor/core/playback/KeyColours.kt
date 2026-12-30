package app.harbor.core.playback

import java.nio.ByteBuffer
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/** One plane of a decoded picture. [wide]: two bytes a dot, the ten bits at their upper end. */
class PicturePlane(private val bytes: ByteBuffer, private val row: Int, private val step: Int, private val wide: Boolean) {
    /** The stretch from [x], [y] made [w] by [h], out of up to [taps] by [taps] dots for each; every value on ten bits. */
    fun small(x: Int, y: Int, across: Int, high: Int, w: Int, h: Int, taps: Int): IntArray {
        val out = IntArray(w * h)
        val line = ByteArray((x + across) * step + 1)
        val side = min(taps, max(1, across / w))
        val down = min(taps, max(1, high / h))
        val places = IntArray(w * side) { (x + min(across - 1, ((it + 0.5) * across / (w * side)).toInt())) * step }
        val own = bytes.duplicate()
        for (r in 0 until h) for (d in 0 until down) {
            val from = (y + min(high - 1, ((r * down + d + 0.5) * high / (h * down)).toInt())).toLong() * row
            if (from >= own.limit()) throw IndexOutOfBoundsException()
            own.position(from.toInt())
            own.get(line, 0, min(line.size, own.remaining()))
            var p = 0
            for (c in 0 until w) {
                var sum = 0
                repeat(side) {
                    val at = places[p++]
                    sum += if (wide) ((line[at + 1].toInt() and 0xFF) shl 8 or (line[at].toInt() and 0xFF)) shr 6 else (line[at].toInt() and 0xFF) shl 2
                }
                out[r * w + c] += sum
            }
        }
        val count = side * down
        if (count > 1) for (i in out.indices) out[i] = (out[i] + count / 2) / count
        return out
    }
}

/**
 * A film's colours as an ordinary screen shows them. Films of high range (PQ, HLG) say how bright a dot is in
 * candelas, and in wider colours: shown as they are they look grey, so their light is fitted into what there is.
 * Code points as in ISO 23091-2.
 */
class KeyColours(primaries: Int, transfer: Int, matrix: Int, private val full: Boolean) {
    private val kr: Double
    private val kb: Double
    private val curve = transfer.takeIf { it == PQ || it == HLG }
    private val wider = primaries == 9

    init {
        when (matrix) {
            9, 10 -> { kr = 0.2627; kb = 0.0593 }
            4, 5, 6 -> { kr = 0.299; kb = 0.114 }
            7 -> { kr = 0.212; kb = 0.087 }
            else -> { kr = 0.2126; kb = 0.0722 }
        }
    }

    /** Dots of ten bits a value to ARGB; the three are as long as each other. */
    fun argb(y: IntArray, u: IntArray, v: IntArray): IntArray {
        val low = if (full) 0 else 64
        val lift = if (full) 1.0 / 1023 else 1.0 / 876
        val spread = if (full) 1.0 / 1023 else 1.0 / 896
        val kg = 1 - kr - kb
        val light = if (curve != null || wider) DoubleArray(STEPS + 1) { i -> val e = i.toDouble() / STEPS; when (curve) { PQ -> candelas(e); HLG -> scene(e); else -> e.pow(2.2) } } else null
        return IntArray(y.size) { i ->
            val l = (y[i] - low) * lift
            val r = l + 2 * (1 - kr) * ((v[i] - 512) * spread)
            val b = l + 2 * (1 - kb) * ((u[i] - 512) * spread)
            val g = (l - kr * r - kb * b) / kg
            if (light != null) lit(light, r, g, b) else pack(r, g, b)
        }
    }

    private fun lit(light: DoubleArray, r: Double, g: Double, b: Double): Int {
        fun of(e: Double) = light[(e.coerceIn(0.0, 1.0) * STEPS).roundToInt()]
        var lr = of(r); var lg = of(g); var lb = of(b)
        if (curve == HLG) {
            // As a screen of 1000 candelas shows it.
            val gain = 1000 * max(1e-6, 0.2627 * lr + 0.6780 * lg + 0.0593 * lb).pow(0.2) / WHITE
            lr *= gain; lg *= gain; lb *= gain
        }
        if (wider) {
            val a = 1.6605 * lr - 0.5876 * lg - 0.0728 * lb
            val c = -0.1246 * lr + 1.1329 * lg - 0.0083 * lb
            val d = -0.0182 * lr - 0.1006 * lg + 1.1187 * lb
            lr = max(0.0, a); lg = max(0.0, c); lb = max(0.0, d)
        }
        // By the brightest of the three, so that a colour stays the colour it is.
        val most = max(lr, max(lg, lb))
        val fit = if (curve == null || most <= 0) 1.0 else fitted(most) / most
        return pack(shown(lr * fit), shown(lg * fit), shown(lb * fit))
    }

    companion object {
        const val PQ = 16
        const val HLG = 18
        private const val STEPS = 1023
        /** The candelas white paper has in such films, and the brightest light that is fitted in, white paper being 1. */
        private const val WHITE = 203.0
        private const val PEAK = 1000 / WHITE
        private const val KNEE = 0.6

        /** What a film doesn't say, by its size: a large one has the colours of HD, whatever the system makes of it. */
        fun known(code: Int, width: Int, height: Int): Int = if (code in 1..255 && code != 2) code else if (width >= 1280 || height > 576) 1 else 6

        private fun candelas(e: Double): Double {
            val p = e.pow(1 / 78.84375)
            return 10_000 / WHITE * (max(0.0, p - 0.8359375) / (18.8515625 - 18.6875 * p)).pow(1 / 0.1593017578125)
        }

        private fun scene(e: Double): Double = if (e <= 0.5) e * e / 3 else (exp((e - 0.55991073) / 0.17883277) + 0.28466892) / 12

        /** Light up to the knee stays; what is above it is pressed together, up to the peak. */
        internal fun fitted(l: Double): Double {
            if (l <= KNEE) return l
            val t = (l - KNEE) / (1 - KNEE)
            val top = (PEAK - KNEE) / (1 - KNEE)
            return min(1.0, KNEE + (1 - KNEE) * t * (1 + t / (top * top)) / (1 + t))
        }

        private fun shown(v: Double): Double { val c = v.coerceIn(0.0, 1.0); return if (c <= 0.0031308) c * 12.92 else 1.055 * c.pow(1 / 2.4) - 0.055 }
        private fun dot(v: Double) = (v * 255).roundToInt().coerceIn(0, 255)
        private fun pack(r: Double, g: Double, b: Double): Int = -0x1000000 or (dot(r) shl 16) or (dot(g) shl 8) or dot(b)

        /** As good as black all over: even its lightest part. */
        fun dark(dots: IntArray, w: Int, h: Int): Boolean {
            val across = min(w, 32); val down = min(h, 18)
            for (r in 0 until down) for (c in 0 until across) {
                var sum = 0L; var count = 0
                for (y in r * h / down until (r + 1) * h / down) for (x in c * w / across until (c + 1) * w / across) {
                    val d = dots[y * w + x]
                    // By its strongest colour: deep blue weighs next to nothing, and is no black.
                    sum += max(d shr 16 and 0xFF, max(d shr 8 and 0xFF, d and 0xFF)); count++
                }
                if (sum / count >= 20) return false
            }
            return true
        }

        /** How large a picture gets: [most] wide, no larger than what there is, in the film's own shape. */
        fun small(index: FilmIndex, width: Int, height: Int, most: Int): Pair<Int, Int> {
            val shape = index.shownWidth.toDouble() / index.shownHeight
            val w = min(most, (height * shape).roundToInt()).coerceAtLeast(2)
            return w to (w / shape).roundToInt().coerceAtLeast(2)
        }
    }
}
