package app.harbor.core.playback

import java.io.File
import java.security.MessageDigest
import kotlin.math.roundToLong

/**
 * The timeline's pictures of the films watched last, kept on this device: a film opened again has them at once. The
 * oldest go first when there are too many. [most]: how many films it keeps, one or two megabytes each.
 */
class PictureShelf(private val folder: File, private val most: Int = 60) {
    /** What is there of a film, by the place each stands for. */
    @Synchronized fun pictures(film: String): Map<Int, ByteArray> {
        val own = folder.resolve(film)
        val files = own.listFiles() ?: return emptyMap()
        own.setLastModified(System.currentTimeMillis())
        return files.filter { it.extension == "jpg" }.mapNotNull { f -> f.nameWithoutExtension.toIntOrNull()?.let { at -> runCatching { at to f.readBytes() }.getOrNull() } }.toMap()
    }

    @Synchronized fun keep(jpeg: ByteArray, at: Int, film: String) {
        val own = folder.resolve(film)
        runCatching {
            if (!own.exists()) { own.mkdirs(); tidy() }
            val half = own.resolve("$at.half")
            half.writeBytes(jpeg)
            half.renameTo(own.resolve("$at.jpg"))
        }
    }

    private fun tidy() {
        val all = folder.listFiles()?.filter { it.isDirectory } ?: return
        all.map { it to it.lastModified() }.sortedBy { it.second }.take((all.size - most).coerceAtLeast(0)).forEach { it.first.deleteRecursively() }
    }

    companion object {
        /** Another file of the same cut is as long to the second; another cut isn't, and its places differ. */
        fun name(title: String, video: String, duration: Double): String =
            MessageDigest.getInstance("SHA-256").digest("$title|$video|${duration.roundToLong()}".toByteArray()).take(12).joinToString("") { "%02x".format(it) }
    }
}
