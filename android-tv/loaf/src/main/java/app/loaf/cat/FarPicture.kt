package app.loaf.cat

import android.graphics.Bitmap
import android.util.LruCache
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * What the page takes from a title's picture: the picture far out of focus and already darkened, and the cat's colours.
 * One small bitmap, so the halves that show it cost a weak TV two plain pictures.
 */
class FarPicture internal constructor(val picture: Bitmap, val coat: Coat) {
    companion object {
        private const val WIDTH = 384
        private const val HEIGHT = 216
        private val made = LruCache<String, FarPicture>(6)

        fun ready(url: String?): FarPicture? = url?.let(made::get)

        /** [load] gives the picture at about [WIDTH] pixels or more. */
        suspend fun of(url: String, load: suspend (String) -> Bitmap?): FarPicture? {
            made[url]?.let { return it }
            val from = load(url) ?: return null
            return withContext(Dispatchers.Default) { runCatching { make(from) }.getOrNull() }?.also { made.put(url, it) }
        }

        internal fun make(picture: Bitmap): FarPicture {
            val from = if (picture.config == Bitmap.Config.HARDWARE) picture.copy(Bitmap.Config.ARGB_8888, false) else picture
            // The part of it a wide screen shows.
            val high = minOf(from.height, from.width * HEIGHT / WIDTH).coerceAtLeast(1); val wide = minOf(from.width, high * WIDTH / HEIGHT).coerceAtLeast(1)
            val shown = Bitmap.createBitmap(from, (from.width - wide) / 2, (from.height - high) / 2, wide, high)
            fun at(w: Int, h: Int): IntArray {
                // Halved step by step: in one step only a few of its pixels would count.
                var b = shown
                while (b.width > w * 2 && b.height > h * 2) b = Bitmap.createScaledBitmap(b, b.width / 2, b.height / 2, true)
                return IntArray(w * h).also { Bitmap.createScaledBitmap(b, w, h, true).getPixels(it, 0, w, 0, 0, w, h) }
            }
            val coat = Coat.of(Light.of(at(Light.WIDTH, Light.HEIGHT)))
            val far = darkened(blurred(at(WIDTH, HEIGHT), WIDTH, HEIGHT, 8), WIDTH, HEIGHT)
            return FarPicture(Bitmap.createBitmap(far, WIDTH, HEIGHT, Bitmap.Config.ARGB_8888), coat)
        }
    }
}

/** Three plain averages over one another, which nobody can tell from a real blur. */
internal fun blurred(from: IntArray, w: Int, h: Int, r: Int): IntArray {
    var a = from.copyOf(); var b = IntArray(from.size)
    fun run(lines: Int, length: Int, step: Int, next: Int) {
        for (line in 0 until lines) {
            val start = line * next
            for (shift in intArrayOf(16, 8, 0)) {
                fun at(i: Int) = a[start + i.coerceIn(0, length - 1) * step] shr shift and 255
                var sum = 0
                for (i in -r..r) sum += at(i)
                for (i in 0 until length) {
                    val k = start + i * step
                    b[k] = (if (shift == 16) 0xFF shl 24 else b[k]) or ((sum / (2 * r + 1)) shl shift)
                    sum += at(i + r + 1) - at(i - r)
                }
            }
        }
        val t = a; a = b; b = t
    }
    repeat(3) { run(h, w, 1, w); run(w, h, w, 1) }
    return a
}

/** More colour, and as dark as the page is: a fifth to an eighth of its light, darkest at the foot. */
internal fun darkened(from: IntArray, w: Int, h: Int): IntArray = IntArray(from.size) { i ->
    val down = (i / w) / (h - 1f)
    val black = if (down < 0.5f) 0.65f - 0.2f * down else 0.55f + 0.6f * (down - 0.5f)
    val share = 0.4f * (1 - black); val p = from[i]
    val r = p shr 16 and 255; val g = p shr 8 and 255; val b = p and 255
    val grey = 0.2126f * r + 0.7152f * g + 0.0722f * b
    fun shown(v: Int) = ((grey + (v - grey) * 1.4f).coerceIn(0f, 255f) * share + 0.5f).toInt()
    (0xFF shl 24) or (shown(r) shl 16) or (shown(g) shl 8) or shown(b)
}
