package app.harbor.core.browse

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.net.URI
import java.security.MessageDigest
import java.util.Base64

/**
 * The pictures people chose for their collections, as files beside them. What is stored of a
 * picture is its file's name; whoever reads a collection gets the file's address.
 */
class CollectionPictures(private val folder: File) {
    /** The collection as it is read. */
    fun shown(c: JsonObject): JsonObject =
        change(c) { if (it.startsWith(MARK)) File(folder, it.removePrefix(MARK)).toURI().toString() else it }

    /** The collection as it is stored; null where a picture couldn't be written. */
    fun kept(c: JsonObject): JsonObject? {
        var failed = false
        val out = change(c) { v ->
            if (v.startsWith("data:")) {
                val at = v.indexOf(";base64,")
                val data = if (at < 0) null else runCatching { Base64.getDecoder().decode(v.substring(at + 8)) }.getOrNull()
                if (data == null) return@change v
                write(data)?.let { MARK + it } ?: v.also { failed = true }
            } else if (v.startsWith("file:")) {
                // The app's folder can have another name after an update; the file has not.
                runCatching { MARK + File(URI(v).path).name }.getOrDefault(v)
            } else {
                v
            }
        }
        return if (failed) null else out
    }

    private fun change(c: JsonObject, to: (String) -> String): JsonObject {
        val o = LinkedHashMap(c)
        for (f in FIELDS) c.str(f)?.let { o[f] = JsonPrimitive(to(it)) }
        return JsonObject(o)
    }

    /** By what is in it, so the same picture is one file. Written anew each time: [tidy] goes by its day. */
    private fun write(d: ByteArray): String? {
        val name = MessageDigest.getInstance("SHA-256").digest(d).take(16).joinToString("") { "%02x".format(it) } + ".jpg"
        return runCatching {
            folder.mkdirs()
            val part = File(folder, "$name.part")
            part.writeBytes(d)
            check(part.renameTo(File(folder, name)))
            name
        }.getOrNull()
    }

    /**
     * Takes away the pictures no collection has any more; [kept] are the stored texts of every
     * `harbor.collections.*` key. One of the last day stays.
     */
    fun tidy(kept: List<String>, now: Long = System.currentTimeMillis()) {
        for (file in folder.listFiles().orEmpty()) {
            if (kept.any { file.name in it }) continue
            val day = file.lastModified()
            if (day > 0 && now - day > DAY_MS) file.delete()
        }
    }

    companion object {
        /** What is stored in all stays well below this. */
        const val MOST_STORED = 3_500_000
        const val MARK = "harbor-picture:"
        private val FIELDS = listOf("coverImage", "bgImage")
    }
}
