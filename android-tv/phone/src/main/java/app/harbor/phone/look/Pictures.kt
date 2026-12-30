package app.harbor.phone.look

import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.BitmapDrawable
import android.util.LruCache
import androidx.core.graphics.drawable.toBitmap
import coil.imageLoader
import coil.memory.MemoryCache
import coil.request.ErrorResult
import coil.request.ImageRequest
import coil.request.SuccessResult
import coil.size.Precision
import coil.size.Scale
import kotlin.math.ceil
import kotlin.math.min

/** Pictures from the web, kept by the size they are drawn at: one that is in memory is there in the first frame. */
object Pictures {
    /** In steps, so that places of nearly one size share a picture. */
    fun bucket(px: Float): Int = (ceil(min(px, 2560f) / 64f) * 64f).toInt().coerceAtLeast(64)

    private fun key(url: String, px: Int) = MemoryCache.Key("$url#$px")

    fun held(context: Context, url: String, px: Int): Bitmap? = context.imageLoader.memoryCache?.get(key(url, px))?.bitmap

    /** What there is in memory of it at any size. */
    fun largest(context: Context, url: String): Bitmap? =
        generateSequence(2560) { it - 64 }.takeWhile { it > 0 }.firstNotNullOfOrNull { held(context, url, it) }

    private fun request(context: Context, url: String, px: Int) = ImageRequest.Builder(context).data(url)
        .memoryCacheKey(key(url, px)).size(px, px).scale(Scale.FIT).precision(Precision.INEXACT).build()

    /** Null where it couldn't be had. */
    suspend fun get(context: Context, url: String, px: Int): Bitmap? = when (val r = context.imageLoader.execute(request(context, url, px))) {
        is SuccessResult -> (r.drawable as? BitmapDrawable)?.bitmap ?: runCatching { r.drawable.toBitmap() }.getOrNull()
        is ErrorResult -> null
    }

    fun prefetch(context: Context, url: String, px: Int) { if (held(context, url, px) == null) context.imageLoader.enqueue(request(context, url, px)) }

    private val black = LruCache<String, Boolean>(200)

    /** As [isBlack] found it; null where nobody looked yet. */
    fun knownBlack(url: String): Boolean? = black.get(url)

    /** Lettering drawn in black, for a white page. It reads the picture: not for the main thread. */
    fun isBlack(bitmap: Bitmap, url: String): Boolean = black.get(url) ?: run {
        val px = small(bitmap, 32, 32)
        val seen = px.filter { (it ushr 24) > 128 }
        (seen.isNotEmpty() && seen.count { light(it) < 0.16 } > seen.size * 0.85).also { black.put(url, it) }
    }

    /** A picture's pixels at a small size, also of one that lies in the graphics chip's memory. */
    internal fun small(bitmap: Bitmap, width: Int, height: Int): IntArray {
        val soft = if (bitmap.config == Bitmap.Config.HARDWARE) bitmap.copy(Bitmap.Config.ARGB_8888, false) else bitmap
        val scaled = Bitmap.createScaledBitmap(soft, width, height, true)
        return IntArray(width * height).also { scaled.getPixels(it, 0, width, 0, 0, width, height) }
    }

    internal fun light(c: Int): Double = (0.3 * (c shr 16 and 255) + 0.59 * (c shr 8 and 255) + 0.11 * (c and 255)) / 255
}
