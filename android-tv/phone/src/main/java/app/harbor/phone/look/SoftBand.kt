package app.harbor.phone.look

import android.graphics.Bitmap
import android.util.LruCache
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The foot of a card's picture, blurred and dimmed in its own colours, over nothing at its upper edge.
 * Made once as a small picture: a blur made anew for each frame of a scrolling row isn't free.
 */
object SoftBand {
    const val WIDTH = 180
    const val HEIGHT = 126
    private val made = LruCache<String, Bitmap>(120)

    fun cached(url: String): Bitmap? = made.get(url)

    /** Off the main thread. */
    fun of(picture: Bitmap, url: String): Bitmap? = cached(url) ?: runCatching {
        // Filled as the card is, then cut.
        val by = max(WIDTH.toFloat() / picture.width, HEIGHT.toFloat() / picture.height)
        val w = max(WIDTH, (picture.width * by).roundToInt())
        val h = max(HEIGHT, (picture.height * by).roundToInt())
        val all = Pictures.small(picture, w, h)
        val x0 = (w - WIDTH) / 2
        val y0 = (h - HEIGHT) / 2
        val cut = IntArray(WIDTH * HEIGHT) { i -> all[(i / WIDTH + y0) * w + i % WIDTH + x0] }
        Bitmap.createBitmap(band(cut), WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
    }.getOrNull()?.also { made.put(url, it) }

    /** The same shares and strengths as the iPhone's; row 0 is the upper edge. */
    internal fun band(px: IntArray): IntArray {
        var soft = px
        // Three passes of a box are as good as a Gaussian of radius 3.
        repeat(3) { soft = box(box(soft, 1), WIDTH) }
        val foot = (HEIGHT * 0.78f).toInt() * WIDTH until HEIGHT * WIDTH
        val level = max(foot.sumOf { Pictures.light(soft[it]) } / foot.count() * 1.2, foot.maxOf { Pictures.light(soft[it]) } * 0.8)
        // Dimmed by one measure, so its colours stay, and only as far as white words need.
        val dim = min(0.86, 0.4 / min(1.0, max(level, 0.01)))
        return IntArray(px.size) { i ->
            val up = 1 - (i / WIDTH + 0.5) / HEIGHT
            val shade = dim * (0.94 + 0.06 * smooth(up / 0.2))
            val alpha = 1 - smooth((up - 0.1) / 0.24)
            val c = soft[i]
            fun part(shift: Int) = ((c shr shift and 255) * shade).roundToInt().coerceIn(0, 255) shl shift
            ((alpha * 255).roundToInt() shl 24) or part(16) or part(8) or part(0)
        }
    }

    private fun smooth(t: Double): Double = t.coerceIn(0.0, 1.0).let { it * it * (3 - 2 * it) }

    private fun box(px: IntArray, step: Int): IntArray = IntArray(px.size) { i ->
        val at = if (step == 1) i % WIDTH else i / WIDTH
        val last = if (step == 1) WIDTH - 1 else HEIGHT - 1
        var r = 0; var g = 0; var b = 0
        for (d in -3..3) {
            val c = px[i + ((at + d).coerceIn(0, last) - at) * step]
            r += c shr 16 and 255; g += c shr 8 and 255; b += c and 255
        }
        (255 shl 24) or (r / 7 shl 16) or (g / 7 shl 8) or b / 7
    }
}
