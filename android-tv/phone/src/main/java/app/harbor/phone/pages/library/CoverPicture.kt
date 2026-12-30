package app.harbor.phone.pages.library

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.util.Base64
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * A picture from the phone's photos as a collection's cover or its page's background (collection-images.ts): cut to
 * 16:9 and made small enough to be kept with the collection itself. Null where it can't be read.
 */
object CoverPicture {
    enum class Size(val width: Int, val height: Int, val most: Int) { cover(1200, 675, 150_000), page(1920, 1080, 300_000) }

    suspend fun address(context: Context, from: Uri, size: Size): String? = withContext(Dispatchers.IO) {
        runCatching {
            val whole = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, from)) { d, info, _ ->
                d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val long = max(info.size.width, info.size.height)
                if (long > 2400) d.setTargetSize(info.size.width * 2400 / long, info.size.height * 2400 / long)
            }
            val scale = max(size.width.toFloat() / whole.width, size.height.toFloat() / whole.height)
            val w = (size.width / scale).roundToInt().coerceIn(1, whole.width)
            val h = (size.height / scale).roundToInt().coerceIn(1, whole.height)
            val cut = Bitmap.createScaledBitmap(Bitmap.createBitmap(whole, (whole.width - w) / 2, (whole.height - h) / 2, w, h), size.width, size.height, true)
            listOf(82, 65, 50, 35).firstNotNullOfOrNull { quality ->
                val out = ByteArrayOutputStream()
                cut.compress(Bitmap.CompressFormat.JPEG, quality, out)
                out.takeIf { it.size() <= size.most || quality == 35 }
            }?.let { "data:image/jpeg;base64," + Base64.encodeToString(it.toByteArray(), Base64.NO_WRAP) }
        }.getOrNull()
    }
}
