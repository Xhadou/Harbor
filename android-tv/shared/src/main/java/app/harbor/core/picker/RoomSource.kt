package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.core.streams.ScoredStream
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max

/**
 * What another device has on, as a room describes it: its release, quality, size and torrent, not where it is
 * (source-match.ts, source-descriptor.ts). The phone joins no rooms yet; the rule for what starts knows them.
 */
data class RoomSource(
    val title: String? = null,
    val resolution: String? = null,
    val sizeBytes: Double? = null,
    val infoHash: String? = null,
    val fileIdx: Int? = null,
) {
    /** How surely `p` is this source: 1000 and more the same torrent, 300 and more a close one. */
    fun match(p: ParsedStream): Double {
        var score = 0.0
        if (infoHash != null && p.infoHash?.lowercase(Locale.ROOT) == infoHash) {
            score += 1000
            if (fileIdx != null && p.fileIdx == fileIdx.toDouble()) score += 50
        }
        tidy(resolution)?.let { if (it == tidy(p.resolution.text)) score += 200 }
        if (sizeBytes != null && sizeBytes > 0 && p.size != null && p.size > 0) {
            score += 150 * max(0.0, 1 - abs(p.size - sizeBytes) / (sizeBytes * 0.35))
        }
        if (title != null) {
            val mine = words(title)
            val theirs = words(p.parsedTitle.ifBlank { p.title ?: "" })
            if (mine.isNotEmpty() && theirs.isNotEmpty()) {
                val shared = (mine intersect theirs).size.toDouble()
                score += 120 * shared / (mine.size + theirs.size - shared)
            }
            val group = (p.releaseGroupNormalized ?: p.releaseGroup ?: "").lowercase(Locale.ROOT).filter(::plain)
            if (group.isNotEmpty() && group in mine) score += 40
        }
        return score
    }

    /** The likeliest first, the rest in the order they had. */
    fun nearest(list: List<ScoredStream>): List<ScoredStream> = list.map { it to match(it.parsed) }.sortedByDescending { it.second }.map { it.first }

    /** The host's own torrent as a source, for a viewer whose addons don't list it. */
    val stream: AddonStream?
        get() = infoHash?.takeIf { it.length == 40 }?.let {
            AddonStream(
                addonId = "watch-together-host", addonName = "Host", name = "Watch Together",
                title = listOfNotNull(title, resolution).joinToString(" ").ifBlank { "Host stream" }, infoHash = it, fileIdx = fileIdx?.toDouble(),
            )
        }

    companion object {
        fun tidy(r: String?): String? {
            val name = r?.trim()?.lowercase(Locale.ROOT)?.ifEmpty { null } ?: return null
            return if (name == "4k" || name == "2160p" || name == "uhd") "2160p" else name.take(16)
        }

        private fun plain(c: Char): Boolean = c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9'
        private val between = Regex("[^a-z0-9]+")
        private fun words(s: String): Set<String> = s.lowercase(Locale.ROOT).split(between).filterTo(HashSet()) { it.isNotEmpty() }
    }
}
