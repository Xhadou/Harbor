package app.harbor.tv

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * A profile's own picture. An account carries only the apps' pictures, so one from a file stays on this
 * device (portableAvatar in profile-sync/roster.ts), and covers the one the account has.
 */
class OwnPictures(private val dir: File) {
    private var rev by mutableIntStateOf(0)

    private fun at(syncId: String) = File(dir, syncId.filter { it.isLetterOrDigit() || it in "-_" } + ".png")

    /** The profile's picture here, and when it was put there, for a page's picture cache; null without one. */
    fun file(syncId: String): Pair<File, Long>? { rev; return at(syncId).takeIf { it.isFile }?.let { it to it.lastModified() } }

    /** `picture` as [avatar] makes one; null takes it off. */
    fun put(picture: ByteArray?, syncId: String): Boolean {
        val to = at(syncId)
        val ok = runCatching {
            if (picture == null) { to.delete(); return@runCatching }
            dir.mkdirs()
            val part = File(dir, "${to.name}.part")
            part.writeBytes(picture)
            check(part.renameTo(to))
        }.isSuccess
        rev++
        return ok
    }

    fun forget(ids: Collection<String>) = ids.forEach { put(null, it) }

    companion object {
        /** A square from the middle of any picture, small enough to keep; null for a file that isn't one. */
        fun avatar(data: ByteArray, side: Int = 320): ByteArray? = runCatching {
            val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, size)
            val least = minOf(size.outWidth, size.outHeight)
            if (least <= 0) return null
            var sample = 1
            while (least / (sample * 2) >= side) sample *= 2
            val read = BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
            val edge = minOf(read.width, read.height)
            val square = Bitmap.createBitmap(read, (read.width - edge) / 2, (read.height - edge) / 2, edge, edge)
            val small = if (edge > side) Bitmap.createScaledBitmap(square, side, side, true) else square
            ByteArrayOutputStream().also { small.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
        }.getOrNull()
    }
}
