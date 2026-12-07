package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/*
 * What this TV keeps for itself (Settings). Subtitle size is the TV's own: the screen is read
 * from the sofa, so the Mac's size doesn't carry. Auto-play starts from the profile's Mac and
 * can be changed here for this TV only; the TV never writes the Mac's settings.
 */

/** Subtitle text as a share of the picture's height; Medium is Media3's own default. */
enum class SubSize(val label: String, val fraction: Float) {
    Small("Small", 0.045f),
    Medium("Medium", androidx.media3.ui.SubtitleView.DEFAULT_TEXT_SIZE_FRACTION),
    Large("Large", 0.065f),
    Huge("Extra large", 0.08f),
}

class TvSettings(private val prefs: SharedPreferences) {
    var subSize by mutableStateOf(prefs.getString(SUB_SIZE, null)?.let { s -> SubSize.entries.firstOrNull { it.name == s } } ?: SubSize.Medium)
        private set

    fun nextSubSize() {
        subSize = SubSize.entries[(subSize.ordinal + 1) % SubSize.entries.size]
        prefs.edit().putString(SUB_SIZE, subSize.name).apply()
    }

    /** Bumped on every change, so a page reading [autoPlay] redraws. */
    private var autoPlayRev by mutableStateOf(0)

    /** This TV's choice for the profile, or null to follow its Mac. */
    fun autoPlay(profile: String): Boolean? {
        autoPlayRev
        return if (prefs.contains(autoPlayKey(profile))) prefs.getBoolean(autoPlayKey(profile), true) else null
    }

    fun setAutoPlay(profile: String, on: Boolean) {
        prefs.edit().putBoolean(autoPlayKey(profile), on).apply()
        autoPlayRev++
    }

    private fun autoPlayKey(profile: String) = "autoplay.$profile"

    private companion object { const val SUB_SIZE = "sub_size" }
}
