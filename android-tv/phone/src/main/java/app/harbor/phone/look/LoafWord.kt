package app.harbor.phone.look

import androidx.compose.ui.graphics.Path
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * The name as it comes about when the app starts: a bun runs out to a loaf, its slices become the letters, the o gets
 * its ears, and two baker's cuts open like eyes. What `pose` in docs/identity/v2/phone-launch/opening.js does, on its
 * grid: 336 wide, the baseline at 0.
 */
object LoafWord {
    const val WIDE = 336f
    /** From here on, in seconds, the word stands still. */
    const val STANDS = 2f

    /** Points are x and y in turn. A cut: one end, the other, and how wide it is open. */
    class Pose(val letters: List<FloatArray>, val ears: List<FloatArray>, val cuts: List<FloatArray>) {
        /** The ears there is something of. Android draws a hairline where a shape has no area. */
        val grown get() = ears.filter { area(it) > 1 }
    }

    private const val SIDE = 32
    private val lean = floatArrayOf(-5f, -2.5f, 2.5f, 6f)
    private val roots = listOf(104f to -58f, 150f to -58f)
    private val ends = listOf(floatArrayOf(138f, -58f, 117f, -13f), floatArrayOf(232f, -58f, 211f, -13f))

    /** The same points four times over, as the bun, the loaf and the word; then the ears. */
    private val shapes: List<FloatArray> by lazy { LOAF_WORD.trim().lines().map { l -> l.split(' ').map { it.toInt() / 100f }.toFloatArray() } }

    fun pose(t: Float): Pose {
        val stretch = 0.3f; val slice = 0.66f; val ears = 1.08f; val eyes = 1.3f; val twitch = 1.62f
        // The bun gathers itself, then runs out to both sides. What it gains in width it loses in height, and gets back.
        val gather = soft(span(t, 0.08f, stretch)) * (1 - soft(span(t, stretch, stretch + 0.14f)))
        val wide = mix(gather * 0.08f, 1f, spring(t - stretch, 1.75f, 0.62f))
        val high = 1 - gather * 0.24f - bump(span(t, stretch, stretch + 0.34f)) * 0.15f + soft(span(t, stretch + 0.1f, slice)) * 0.11f
        fun since(i: Int) = t - slice - i * 0.055f
        fun hop(i: Int) = -bump(span(since(i), 0f, 0.36f)) * 9

        val letters = List(4) { i ->
            val bun = shapes[i]; val loaf = shapes[4 + i]; val word = shapes[8 + i]
            val k = spring(since(i), 1.9f, 0.56f)
            val out = FloatArray(word.size)
            for (j in word.indices step 2) {
                out[j] = mix(mix(bun[j], loaf[j], wide), word[j], k)
                out[j + 1] = mix(mix(bun[j + 1], loaf[j + 1], wide) * high, word[j + 1], k)
            }
            out.turn(lean[i] * bump(span(since(i), 0f, 0.42f)), (word[0] + word[2 * SIDE]) / 2, 0f, hop(i))
        }
        val tips = List(2) { i ->
            val k = spring(t - ears - i * 0.07f, 2.5f, 0.42f)
            val flick = if (i == 1) sin(2 * PI.toFloat() * span(t, twitch, twitch + 0.22f)) * 9 else 0f
            val (x, y) = roots[i]
            shapes[12 + i].copyOf().turn((1 - k) * (if (i == 1) -26 else 26) + flick, x, y, hop(1), mix(0.2f, 1f, min(1f, k * 1.6f)) * max(1f, k), max(0.001f, k))
        }
        // The cuts are drawn from the top, then open.
        val cuts = ends.mapIndexed { i, (x1, y1, x2, y2) ->
            val late = i * 0.05f
            val left = 1 - span(t, eyes - 0.14f + late, eyes + 0.1f + late)
            val u = 1 - left * left * left
            floatArrayOf(x1, y1, mix(x1, x2, u), mix(y1, y2, u), u * (1.2f + 12.8f * max(0f, spring(t - eyes - late, 1.9f, 0.5f))))
        }
        return Pose(letters, tips, cuts)
    }

    private fun FloatArray.turn(degrees: Float, cx: Float, cy: Float, down: Float, sx: Float = 1f, sy: Float = 1f): FloatArray {
        val r = degrees * PI.toFloat() / 180
        val c = cos(r); val s = sin(r)
        for (j in indices step 2) {
            val x = (this[j] - cx) * sx; val y = (this[j + 1] - cy) * sy
            this[j] = cx + x * c - y * s
            this[j + 1] = cy + x * s + y * c + down
        }
        return this
    }

    private fun area(s: FloatArray): Float {
        var twice = 0f
        for (j in s.indices step 2) { val n = (j + 2) % s.size; twice += s[j] * s[n + 1] - s[n] * s[j + 1] }
        return abs(twice) / 2
    }

    private fun mix(a: Float, b: Float, t: Float) = a + (b - a) * t
    private fun span(t: Float, a: Float, b: Float) = ((t - a) / (b - a)).coerceIn(0f, 1f)
    internal fun soft(x: Float) = x * x * (3 - 2 * x)
    private fun bump(x: Float) = sin(PI.toFloat() * x)
    /** From 0 to 1: [swings] a second, damped by [z] (1: none over). */
    private fun spring(t: Float, swings: Float, z: Float): Float {
        if (t <= 0) return 0f
        val w = 2 * PI.toFloat() * swings; val d = w * sqrt(1 - z * z)
        return 1 - exp(-z * w * t) * (cos(d * t) + z * w / d * sin(d * t))
    }
}

/** The letters and ears into [body], the cuts into [cuts]. */
fun LoafWord.Pose.draw(body: Path, cuts: Path) {
    body.rewind(); cuts.rewind()
    for (s in letters + grown) {
        body.moveTo(s[0], s[1])
        for (j in 2 until s.size step 2) body.lineTo(s[j], s[j + 1])
        body.close()
    }
    for ((x1, y1, x2, y2, open) in this.cuts) {
        val long = max(hypot(x2 - x1, y2 - y1), 0.001f)
        val nx = -(y2 - y1) / long * open; val ny = (x2 - x1) / long * open
        val mx = (x1 + x2) / 2; val my = (y1 + y2) / 2
        cuts.moveTo(x1, y1)
        cuts.quadraticTo(mx + nx, my + ny, x2, y2)
        cuts.quadraticTo(mx - nx, my - ny, x1, y1)
        cuts.close()
    }
}
