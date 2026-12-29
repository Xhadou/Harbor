package app.harbor.tv

import java.io.ByteArrayOutputStream
import java.util.Base64
import java.util.zip.Deflater
import java.util.zip.Inflater

/**
 * Stremio's watched-episodes field on a series' library item (stremio-core WatchedBitField;
 * the Mac's stremio-watched.ts): "anchorVideoId:anchorLength:base64(zlib(bits))". Bit i is
 * the i-th video ordered by (season, episode, released); matching that order is what keeps
 * ticks on the same episodes in Stremio, on the Mac and here. Keys are "season:episode".
 */
object WatchedBits {
    private const val MAX_BYTES = 64 * 1024

    private fun releasedMs(v: Video): Long =
        v.released?.let { runCatching { java.time.Instant.parse(it).toEpochMilli() }.getOrNull() } ?: Long.MIN_VALUE

    private fun ordered(videos: List<Video>): List<Video> =
        videos.sortedWith(compareBy<Video>({ it.season }, { it.episode }, { releasedMs(it) }))

    /**
     * The watched episodes, or null when the field can't be read. With `strict`, also null
     * when it can't be lined up with this episode list: a write built on that would move
     * ticks to the wrong episodes.
     */
    fun decode(field: String?, videos: List<Video>, strict: Boolean = false): Set<String>? {
        if (field.isNullOrEmpty() || videos.isEmpty()) return emptySet()
        val parts = field.split(':')
        if (parts.size < 3) return null
        val anchorLength = parts[parts.size - 2].toIntOrNull()?.takeIf { it > 0 } ?: return null
        val anchorVideoId = parts.subList(0, parts.size - 2).joinToString(":")
        val bytes = runCatching { inflate(Base64.getDecoder().decode(parts.last())) }.getOrNull() ?: return null
        val sorted = ordered(videos)
        val anchorIdx = sorted.indexOfFirst { it.id == anchorVideoId }
        if (strict && (anchorIdx < 0 || anchorLength > bytes.size * 8)) return null
        val offset = anchorLength - anchorIdx - 1
        fun bit(i: Int) = i >= 0 && i < bytes.size * 8 && (bytes[i shr 3].toInt() and (1 shl (i and 7))) != 0
        return sorted.indices.filter { bit(it + offset) }.map { "${sorted[it].season}:${sorted[it].episode}" }.toSet()
    }

    fun encode(keys: Set<String>, videos: List<Video>): String? {
        if (videos.isEmpty()) return null
        val sorted = ordered(videos)
        val bytes = ByteArray((sorted.size + 7) / 8)
        var last = -1
        sorted.forEachIndexed { i, v ->
            if ("${v.season}:${v.episode}" in keys) {
                bytes[i shr 3] = (bytes[i shr 3].toInt() or (1 shl (i and 7))).toByte()
                last = i
            }
        }
        val anchor = maxOf(0, last)
        val b64 = Base64.getEncoder().encodeToString(deflate(bytes))
        return "${sorted[anchor].id}:${anchor + 1}:$b64"
    }

    /** The field with `videoId` ticked; the field as it was when it already is; null when it can't be read. */
    fun withWatched(field: String?, videos: List<Video>, videoId: String): String? {
        val v = videos.firstOrNull { it.id == videoId } ?: return null
        val keys = decode(field, videos, strict = true)?.toMutableSet() ?: return null
        return if (keys.add("${v.season}:${v.episode}")) encode(keys, videos) else field
    }

    private fun inflate(input: ByteArray): ByteArray {
        val inflater = Inflater()
        try {
            inflater.setInput(input)
            val out = ByteArrayOutputStream()
            val buf = ByteArray(1024)
            while (!inflater.finished()) {
                val n = inflater.inflate(buf)
                if (n == 0 && (inflater.needsInput() || inflater.needsDictionary())) break
                out.write(buf, 0, n)
                if (out.size() > MAX_BYTES) error("watched field too large")
            }
            return out.toByteArray()
        } finally {
            inflater.end()
        }
    }

    private fun deflate(input: ByteArray): ByteArray {
        val deflater = Deflater()
        try {
            deflater.setInput(input)
            deflater.finish()
            val out = ByteArrayOutputStream()
            val buf = ByteArray(1024)
            while (!deflater.finished()) out.write(buf, 0, deflater.deflate(buf))
            return out.toByteArray()
        } finally {
            deflater.end()
        }
    }
}
