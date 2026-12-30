package app.harbor.phone.pages.search

import kotlin.math.PI
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/** A picture as packed ARGB, row by row. */
class Pixels(val argb: IntArray, val width: Int, val height: Int)

/** A picture in two colours: its shadows run into a deep one, its lights into another. */
object Duotone {
    const val WIDTH = 480
    const val HEIGHT = 720

    /** [p] cut to [WIDTH] by [HEIGHT] and coloured; null where little would be seen of it: it is flat, or nearly all dark. */
    fun make(p: Pixels, deep: Int, light: Int): Pixels? {
        val cut = cut(p)
        val grey = lights(cut, WIDTH, HEIGHT)
        if (!stretch(grey) || grey.sumOf { it.toLong() } <= 42L * grey.size) return null
        val map = colours(deep, light)
        val out = IntArray(WIDTH * HEIGHT)
        for (y in 0 until HEIGHT) {
            // Darker towards the foot, where the name stands.
            val fall = maxOf(0.0, (y.toDouble() / HEIGHT - 0.5) / 0.5)
            val keep = 1 - 0.42 * fall * fall
            for (x in 0 until WIDTH) out[y * WIDTH + x] = map[(grey[y * WIDTH + x] * keep).toInt()]
        }
        return Pixels(out, WIDTH, HEIGHT)
    }

    /** The part of a wide picture where the most is to be seen, as tall as the picture is. A standing one is kept whole. */
    fun cut(p: Pixels): Pixels {
        val wide = p.height * WIDTH.toDouble() / HEIGHT
        if (p.width <= wide * 1.02) return p
        val w = 160
        val h = maxOf(1, 160 * p.height / p.width)
        val at = place(lights(p, w, h), w, h, (h * WIDTH.toDouble() / HEIGHT).roundToInt())
        val cw = wide.roundToInt()
        val x0 = (at.toDouble() * p.width / w).toInt().coerceIn(0, p.width - cw)
        val out = IntArray(cw * p.height)
        for (y in 0 until p.height) p.argb.copyInto(out, y * cw, y * p.width + x0, y * p.width + x0 + cw)
        return Pixels(out, cw, p.height)
    }

    /** Where a window [across] wide holds the most edges. Those at its own sides count against it: what is cut there is cut through. */
    fun place(grey: IntArray, w: Int, h: Int, across: Int): Int {
        val wide = minOf(across, w)
        val columns = DoubleArray(w)
        for (y in 0 until maxOf(0, h - 1)) for (x in 0 until w - 1) {
            val i = y * w + x
            columns[x] += (kotlin.math.abs(grey[i] - grey[i + 1]) + kotlin.math.abs(grey[i] - grey[i + w])).toDouble()
        }
        var at = 0
        var best = Double.NEGATIVE_INFINITY
        for (x in 0..w - wide) {
            var sum = 0.0
            // Most in the middle, nothing gained at the sides.
            for (c in 0 until wide) sum += columns[x + c] * sin(PI * (c + 0.5) / wide)
            sum *= 1 - 0.25 * kotlin.math.abs(x + wide / 2.0 - w / 2.0) / w
            if (sum > best) { best = sum; at = x }
        }
        return at
    }

    /** How light each point is, filled into [w] by [h] whatever the shape; each the mean of what it covers. */
    private fun lights(p: Pixels, w: Int, h: Int): IntArray {
        val by = maxOf(w.toDouble() / p.width, h.toDouble() / p.height)
        val left = (p.width - w / by) / 2
        val top = (p.height - h / by) / 2
        val step = 1 / by
        val n = step.roundToInt().coerceIn(1, 4)
        return IntArray(w * h) { i ->
            var sum = 0
            for (j in 0 until n) for (k in 0 until n) {
                val x = (left + (i % w + (k + 0.5) / n) * step).toInt().coerceIn(0, p.width - 1)
                val y = (top + (i / w + (j + 0.5) / n) * step).toInt().coerceIn(0, p.height - 1)
                val c = p.argb[y * p.width + x]
                sum += (((c shr 16) and 0xFF) * 299 + ((c shr 8) and 0xFF) * 587 + (c and 0xFF) * 114) / 1000
            }
            sum / (n * n)
        }
    }

    /** From the darkest to the lightest it has, so a dull picture is as strong as the next. False where there is nothing between them. */
    fun stretch(grey: IntArray): Boolean {
        val counts = IntArray(256)
        for (g in grey) counts[g]++
        fun at(share: Double): Int {
            var left = (grey.size * share).toInt()
            for (i in 0..255) { left -= counts[i]; if (left < 0) return i }
            return 255
        }
        val low = at(0.02)
        val high = at(0.98)
        if (high - low <= 40) return false
        // The middle of what it has comes to stand a little under the middle.
        val middle = ((at(0.5) - low).toDouble() / (high - low)).coerceIn(0.15, 0.85)
        val bend = (ln(0.42) / ln(middle)).coerceIn(0.6, 1.8)
        val map = IntArray(256) { (((it - low).toDouble() / (high - low)).coerceIn(0.0, 1.0).pow(bend).coerceAtMost(1.0) * 255).toInt() }
        for (i in grey.indices) grey[i] = map[grey[i]]
        return true
    }

    /** 256 steps from nearly black through the deep colour to the light one. */
    private fun colours(deep: Int, light: Int): IntArray = IntArray(256) { i ->
        val t = i / 255.0
        val middle = 0.47
        fun mix(s: Int): Int {
            val d = ((deep shr s) and 0xFF).toDouble()
            val dark = d * 0.09
            val l = ((light shr s) and 0xFF).toDouble()
            val v = if (t < middle) dark + (d - dark) * (t / middle) else d + (l - d) * ((t - middle) / (1 - middle))
            return v.coerceIn(0.0, 255.0).toInt()
        }
        (0xFF shl 24) or (mix(16) shl 16) or (mix(8) shl 8) or mix(0)
    }
}
