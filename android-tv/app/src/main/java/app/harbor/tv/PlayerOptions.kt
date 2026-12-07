package app.harbor.tv

import android.media.audiofx.DynamicsProcessing
import android.os.Build
import android.view.View
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.VideoSize

/*
 * The player's Options tab: speed, how the picture fills the screen, the sound and the sleep
 * timer, with the Mac's values (use-video-fill.ts, mpv.ts AUDIO_PROFILE_AF, sleep-timer-store.ts).
 */

/** The Mac's speeds (speed-menu.tsx CURATED_SPEEDS). */
internal val SPEEDS = listOf(0.75f, 1f, 1.25f, 1.5f, 2f)

internal fun speedLabel(s: Float): String = (if (s % 1f == 0f) "%.0f×" else if ((s * 10) % 1f == 0f) "%.1f×" else "%.2f×").format(java.util.Locale.ROOT, s)

/** How the picture fills the screen: the Mac's modes, with a forced shape where it has one. */
enum class Fit(val key: String, val label: String, val aspect: Float? = null) {
    Fit("fit", "Fit"),
    Fill("fill", "Fill"),
    Stretch("stretch", "Stretch"),
    R16x9("16:9", "16:9", 16f / 9f),
    R4x3("4:3", "4:3", 4f / 3f),
    R21x9("21:9", "21:9", 21f / 9f),
    R185("1.85:1", "1.85:1", 1.85f),
    R239("original", "2.39:1", 2.39f);

    companion object { fun of(key: String?) = entries.firstOrNull { it.key == key } }
}

/**
 * Scales the video's frame from where Media3 fits it to where `fit` wants it. The frame is
 * laid out fitted (the video's own shape inside the screen), so every mode is one scale of it.
 */
internal fun applyFit(screen: View, frame: View, fit: Fit, video: VideoSize) {
    val w = screen.width.toFloat(); val h = screen.height.toFloat()
    val fw = frame.width.toFloat(); val fh = frame.height.toFloat()
    var sx = 1f; var sy = 1f
    if (w > 0 && h > 0 && fw > 0 && fh > 0 && video.width > 0) {
        when {
            fit == Fit.Fill -> maxOf(w / fw, h / fh).let { sx = it; sy = it }
            fit == Fit.Stretch -> { sx = w / fw; sy = h / fh }
            fit.aspect != null -> {
                val a = fit.aspect
                val (tw, th) = if (a > w / h) w to w / a else h * a to h
                sx = tw / fw; sy = th / fh
            }
        }
    }
    frame.scaleX = sx; frame.scaleY = sy
}

/** The Mac's audio profiles (mpv.ts AUDIO_PROFILE_AF). */
enum class SoundProfile(val key: String, val label: String) {
    Flat("off", "Flat"), Bass("bass", "Bass boost"), Voice("voice", "Vocal clarity"),
    LessBass("bass-reduce", "Less bass"), Night("night", "Night mode");

    companion object { fun of(key: String?) = entries.firstOrNull { it.key == key } }
}

/**
 * The sound profile and loudness evening on one audio session, through Android's dynamics
 * processor (Android 9 and later): an equaliser for the profiles, a compressor for night mode
 * and evening, a limiter whenever either is on, as the Mac ends its chain with one. Sound
 * sent untouched to a receiver (passthrough) isn't changed.
 */
class SoundEffects(private val session: Int) {
    private var dp: Any? = null

    fun apply(profile: SoundProfile, even: Boolean) {
        release()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || (profile == SoundProfile.Flat && !even)) return
        dp = runCatching { build(profile, even) }.onFailure { android.util.Log.w("HarborTV", "sound effects unavailable: $it") }.getOrNull()
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.P)
    private fun build(profile: SoundProfile, even: Boolean): DynamicsProcessing {
        // Bands up to: 120 Hz, 400 Hz, 1.8 kHz, 4.5 kHz, the top.
        val cutoffs = floatArrayOf(120f, 400f, 1_800f, 4_500f, 20_000f)
        val gains = when (profile) {
            SoundProfile.Bass -> floatArrayOf(7f, 2f, 0f, 0f, 0f)
            SoundProfile.LessBass -> floatArrayOf(-8f, -2f, 0f, 0f, 0f)
            SoundProfile.Voice -> floatArrayOf(0f, -3f, 0f, 5f, 0f)
            else -> FloatArray(5)
        }
        val night = profile == SoundProfile.Night
        val config = DynamicsProcessing.Config.Builder(
            DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION, 2,
            true, cutoffs.size, true, 1, false, 0, true,
        ).build()
        val eq = DynamicsProcessing.Eq(true, true, cutoffs.size)
        cutoffs.indices.forEach { i -> eq.setBand(i, DynamicsProcessing.EqBand(true, cutoffs[i], gains[i])) }
        config.setPreEqAllChannelsTo(eq)
        val mbc = DynamicsProcessing.Mbc(true, night || even, 1)
        // Night mode is the Mac's compressor (3:1 from -20 dB, +4 dB back); evening lifts quiet
        // speech further (dynaudnorm has no Android counterpart); both, the stronger of each.
        val ratio = if (night) 3f else 2f
        val threshold = if (even) -30f else -20f
        val makeup = if (even) 8f else 4f
        mbc.setBand(0, DynamicsProcessing.MbcBand(night || even, 20_000f, 20f, 300f, ratio, threshold, 0f, -90f, 1f, 0f, makeup))
        config.setMbcAllChannelsTo(mbc)
        config.setLimiterAllChannelsTo(DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -0.3f, 0f))
        return DynamicsProcessing(0, session, config).apply { enabled = true }
    }

    fun release() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) (dp as? DynamicsProcessing)?.let { runCatching { it.release() } }
        dp = null
    }

    companion object { val supported get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P }
}

/**
 * The sleep timer (sleep-timer-store.ts): a time, or the end of this or the next episode. It
 * only pauses, as on the Mac. Kept by the app, not the player, so "end of next episode" lives
 * through the change of episode.
 */
class SleepTimer {
    sealed interface Mode { val label: String }
    data object Off : Mode { override val label = "Off" }
    data class Minutes(val minutes: Int, val endsAt: Long) : Mode { override val label = if (minutes % 60 == 0) "${minutes / 60} hr" else "$minutes min" }
    /** Episodes left to finish: 1 is this one. */
    data class Episodes(val left: Int) : Mode { override val label = if (left > 1) "End of next episode" else "End of episode" }

    var mode by mutableStateOf<Mode>(Off)

    /** The next choice on OK: Off, 15, 30, 45 min, 1 and 2 hr, then the episode ones for a series. */
    fun next(episodic: Boolean, now: Long = System.currentTimeMillis()) {
        val order = listOf(15, 30, 45, 60, 120)
        mode = when (val m = mode) {
            Off -> Minutes(order[0], now + order[0] * 60_000L)
            is Minutes -> order.getOrNull(order.indexOf(m.minutes) + 1)?.let { Minutes(it, now + it * 60_000L) }
                ?: if (episodic) Episodes(1) else Off
            is Episodes -> if (m.left == 1) Episodes(2) else Off
        }
    }

    /** Called at an episode's natural end: true when playback should stop here. */
    fun episodeEnded(): Boolean {
        val m = mode as? Episodes ?: return false
        return if (m.left <= 1) { mode = Off; true } else { mode = Episodes(m.left - 1); false }
    }

    /** True once a timed choice has run out (and the timer is off again). */
    fun due(now: Long = System.currentTimeMillis()): Boolean {
        val m = mode as? Minutes ?: return false
        return if (now >= m.endsAt) { mode = Off; true } else false
    }

    fun detail(now: Long = System.currentTimeMillis()): String = when (val m = mode) {
        Off -> "Pauses after a while or an episode"
        is Minutes -> "Pauses in ${((m.endsAt - now + 59_999) / 60_000).coerceAtLeast(1)} min"
        is Episodes -> if (m.left > 1) "Pauses when the next episode ends" else "Pauses when this episode ends"
    }
}
