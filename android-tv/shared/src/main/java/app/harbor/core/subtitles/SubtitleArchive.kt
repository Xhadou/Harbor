package app.harbor.core.subtitles

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.GZIPInputStream
import java.util.zip.Inflater
import kotlin.math.max

/**
 * The subtitles inside a downloaded zip (extractSafeSubtitleEntries in subtitles/prepare.ts). The archive comes from
 * a stranger: sizes are counted as it unpacks rather than believed, a path that climbs out or an archive within the
 * archive refuses the whole of it, and nothing is written.
 */
object SubtitleArchive {
    const val INFLATED_LIMIT = 32 shl 20
    const val ENTRY_LIMIT = 100
    const val FILE_LIMIT = 4 shl 20
    val subtitles = setOf("srt", "vtt", "ass", "ssa")
    private val archives = setOf("zip", "rar", "7z", "gz", "tgz", "bz2", "xz", "tar")
    private val drive = Regex("^[A-Za-z]:/")

    fun isZip(d: ByteArray): Boolean = d.size >= 4 && d[0] == 0x50.toByte() && d[1] == 0x4B.toByte() &&
        (d[2].toInt() to d[3].toInt()) in listOf(3 to 4, 5 to 6, 7 to 8)

    fun ext(name: String): String {
        val base = name.substringBefore('?').substringBefore('#')
        return if ('.' in base) base.substringAfterLast('.').lowercase() else ""
    }

    private fun isSafe(name: String): Boolean {
        if (name.isEmpty() || '\u0000' in name) return false
        val n = name.replace('\\', '/')
        return !n.startsWith("/") && !drive.containsMatchIn(n) && ".." !in n.split('/')
    }

    fun entries(b: ByteArray): List<Pair<String, ByteArray>> {
        fun u8(i: Int) = b[i].toInt() and 0xFF
        fun u16(i: Int) = u8(i) or (u8(i + 1) shl 8)
        fun u32(i: Int): Long = (u16(i) or (u16(i + 2) shl 16)).toLong() and 0xFFFFFFFFL
        fun bad(): Nothing = throw SubtitleProblem.BadArchive()
        if (!isZip(b) || b.size < 22) bad()
        // The end record, behind at most a comment.
        val end = (b.size - 22 downTo max(0, b.size - 65_557)).firstOrNull {
            u8(it) == 0x50 && u8(it + 1) == 0x4B && u8(it + 2) == 5 && u8(it + 3) == 6 && it + 22 + u16(it + 20) <= b.size
        } ?: bad()
        val count = u16(end + 10)
        if (count > ENTRY_LIMIT) bad()
        var at = u32(end + 16)
        var total = 0L
        val out = mutableListOf<Pair<String, ByteArray>>()
        repeat(count) {
            if (at + 46 > b.size) bad()
            val a = at.toInt()
            if (u32(a) != 0x02014B50L) bad()
            val flags = u16(a + 8)
            val method = u16(a + 10)
            val packed = u32(a + 20)
            val local = u32(a + 42)
            val nameEnd = a + 46 + u16(a + 28)
            if (nameEnd > b.size) bad()
            val name = String(b, a + 46, nameEnd - a - 46, Charsets.UTF_8)
            at = (nameEnd + u16(a + 30) + u16(a + 32)).toLong()
            if (!isSafe(name) || ext(name) in archives) bad()
            if (ext(name) !in subtitles) return@repeat
            if (flags and 1 != 0 || local + 30 > b.size || u32(local.toInt()) != 0x04034B50L) bad()
            val from = local + 30 + u16(local.toInt() + 26) + u16(local.toInt() + 28)
            if (from + packed > b.size) bad()
            val body = b.copyOfRange(from.toInt(), (from + packed).toInt())
            val file = when (method) {
                0 -> body
                8 -> inflate(body, FILE_LIMIT) ?: throw SubtitleProblem.TooLarge()
                else -> bad()
            }
            total += file.size
            if (file.size > FILE_LIMIT || total > INFLATED_LIMIT) throw SubtitleProblem.TooLarge()
            if (isZip(file)) bad()
            out += name to file
        }
        if (out.isEmpty()) throw SubtitleProblem.NoSubtitle()
        return out
    }

    /** A zip's bare stream unpacked, or null for damaged data and anything past `limit`. */
    private fun inflate(input: ByteArray, limit: Int): ByteArray? {
        val z = Inflater(true)
        return try {
            z.setInput(input)
            val out = ByteArrayOutputStream()
            val chunk = ByteArray(64 * 1024)
            while (!z.finished()) {
                val n = z.inflate(chunk)
                if (n == 0 && !z.finished()) return null
                out.write(chunk, 0, n)
                if (out.size() > limit) return null
            }
            out.toByteArray()
        } catch (_: Exception) {
            null
        } finally {
            z.end()
        }
    }

    fun gunzip(input: ByteArray, limit: Int): ByteArray? = runCatching {
        GZIPInputStream(ByteArrayInputStream(input)).use { from ->
            val out = ByteArrayOutputStream()
            val chunk = ByteArray(64 * 1024)
            while (true) {
                val n = from.read(chunk)
                if (n < 0) break
                out.write(chunk, 0, n)
                if (out.size() > limit) return null
            }
            out.toByteArray()
        }
    }.getOrNull()
}
