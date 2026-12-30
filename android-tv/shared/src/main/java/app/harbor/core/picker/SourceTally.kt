package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ScoredStream
import java.net.URLEncoder

/** What was found and by whom, before and after the same source twice became one (source-diagnostic.tsx). */
data class SourceTally(
    val cached: Int = 0,
    val kept: Int = 0,
    /** Most first. */
    val found: List<Found> = emptyList(),
) {
    data class Found(val name: String, val count: Int)

    val total: Int get() = found.sumOf { it.count }

    companion object {
        fun of(raw: List<AddonStream>, kept: List<ScoredStream>) = SourceTally(
            cached = kept.count { it.parsed.isInstant }, kept = kept.size,
            found = raw.ifEmpty { kept.map { it.stream } }.groupBy { it.addonName.ifEmpty { it.addonId } }
                .map { Found(it.key, it.value.size) }.sortedByDescending { it.count },
        )
    }
}

internal val String.queryEncoded: String get() = URLEncoder.encode(this, "UTF-8").replace("+", "%20")

/** The issue a viewer can open when nothing played (auto-exhausted-modal.tsx): the words are for whoever reads it. */
data class StreamReport(val title: String, val id: String, val tried: Int) {
    val url: String
        get() {
            val body = "Title: $title\nIMDb: $id\nStreams tried: $tried\n\nWhat happened: Harbor could not find a working stream automatically.\n\n(Add any extra detail here)"
            return "https://github.com/Xhadou/Harbor/issues/new?title=${encoded("Harbor: no working stream for $title")}&body=${encoded(body)}"
        }

    /** As `encodeURIComponent` has it. */
    private fun encoded(s: String): String =
        listOf("%7E" to "~", "%21" to "!", "%27" to "'", "%28" to "(", "%29" to ")").fold(s.queryEncoded) { t, (code, sign) -> t.replace(code, sign) }
}
