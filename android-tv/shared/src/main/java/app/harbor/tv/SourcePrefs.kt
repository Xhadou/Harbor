package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/*
 * Which sources come first and which are left out, on this TV. The Mac has no such setting (its
 * own are sorting by size or seeders and filters of its own making), and what this TV can play is
 * this TV's, so both are kept here, for every profile alike.
 */

/** The quality put first; Best keeps the TV's own ranking, which already weighs what suits it. */
enum class PreferredQuality(val label: String, val resolution: String?) {
    Best("Best", null),
    Uhd("4K", "4K"),
    Fhd("1080p", "1080p"),
    Hd("720p", "720p"),
}

data class SourceChoice(val quality: PreferredQuality = PreferredQuality.Best, val hideUnplayable: Boolean = false)

/**
 * Whether this TV can play the stream at all: it has an address (torrents it can't), and the TV
 * has a decoder for its codec, its bit depth and its height. What it plays badly is ranking's.
 */
fun canPlay(s: Stream, p: DeviceProfile): Boolean {
    if (!s.playable) return false
    val t = "${s.name} ${s.detail}".lowercase()
    fun has(vararg k: String) = k.any { it in t }
    val height = when {
        has("2160", "4k", "uhd") -> 2160
        has("1440") -> 1440
        else -> 0
    }
    if (height > p.maxVideoHeight) return false
    val hevc = has("x265", "hevc", "h265", "h.265")
    if (hevc && !p.hevc) return false
    if (has("av1") && !p.av1) return false
    if (hevc && has("10bit", "10-bit", "hi10", "hdr", "dolby vision", "dovi") && !p.hevc10) return false
    return true
}

/** The ranked list with the choice applied: the preferred quality first, each part in its ranked order. */
internal fun applyChoice(rankedStreams: List<Stream>, choice: SourceChoice, p: DeviceProfile): List<Stream> {
    val kept = if (choice.hideUnplayable) rankedStreams.filter { canPlay(it, p) } else rankedStreams
    val want = choice.quality.resolution ?: return kept
    // Stable: playable ahead as before, then the wanted quality, then the order ranking gave.
    return kept.sortedWith(compareByDescending<Stream> { it.playable }.thenByDescending { streamTags(it.name, it.detail).resolution == want })
}

/** The choice, kept on this TV. */
class SourcePrefs(private val prefs: SharedPreferences) {
    var quality by mutableStateOf(prefs.getString(QUALITY, null)?.let { s -> PreferredQuality.entries.firstOrNull { it.name == s } } ?: PreferredQuality.Best)
        private set
    var hideUnplayable by mutableStateOf(prefs.getBoolean(HIDE, false))
        private set

    fun choice() = SourceChoice(quality, hideUnplayable)

    fun chooseQuality(q: PreferredQuality) {
        quality = q
        prefs.edit().putString(QUALITY, q.name).apply()
    }

    fun chooseHideUnplayable(on: Boolean) {
        hideUnplayable = on
        prefs.edit().putBoolean(HIDE, on).apply()
    }

    private companion object { const val QUALITY = "sources.quality"; const val HIDE = "sources.hideUnplayable" }
}
