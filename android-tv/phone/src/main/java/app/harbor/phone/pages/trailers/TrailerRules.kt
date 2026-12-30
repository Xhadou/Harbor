package app.harbor.phone.pages.trailers

import android.content.Context
import android.media.AudioManager
import android.os.PowerManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.tv.TrailerMode

/** Whether a trailer may play by itself behind a picture. */
data class TrailerLeave(
    val mode: TrailerMode = TrailerMode.Muted,
    /** Wi-Fi or a cable, that nobody pays for by the gigabyte. */
    val free: Boolean = true,
    val online: Boolean = true,
    /** Mobile data may be used for it. */
    val mobile: Boolean = false,
    /** The month's limit for it is reached. */
    val spent: Boolean = false,
    /** Its picture is on screen, in front and left alone. */
    val rests: Boolean = true,
    /** Animations are off. */
    val still: Boolean = false,
    /** The page is read out. */
    val spoken: Boolean = false,
    /** Battery saver. */
    val saving: Boolean = false,
    /** On the phone with somebody. */
    val calling: Boolean = false,
    /** A film is open. */
    val film: Boolean = false,
    val child: Boolean = false,
) {
    val given: Boolean
        get() = mode != TrailerMode.Off && rests && !still && !spoken && !saving && !calling && !film && !child && (free || online && mobile && !spent)
}

/** How long a trailer that was asked for may stand still: until its first picture, and once it has begun. */
class Patience(private val first: Long = 10_000, private val midway: Long = 15_000, private var since: Long = 0) {
    var begun = false
        private set
    private var last = 0L

    /** It has moved since it was last looked at, or is `held`: paused by whoever watches. */
    fun goesOn(at: Long, held: Boolean, now: Long): Boolean {
        val moved = at != last
        if (moved) { last = at; if (at > 0) begun = true }
        if (moved || held) since = now
        return moved || held
    }

    fun isOver(now: Long): Boolean = now - since > if (begun) midway else first

    /** For another address, from now. */
    fun anew(now: Long) = Patience(first, midway, now)
}

/** Trailers open on a ratings card, which is skipped where there is time for it. */
fun trailerStart(lengthMs: Long): Long = if (lengthMs > 30_000) 7_000 else 0

val TrailerMode.words: String
    get() = when (this) { TrailerMode.Sound -> tr("With sound"); TrailerMode.Muted -> tr("Muted"); TrailerMode.Off -> tr("Off") }

/**
 * How trailers play by themselves while looking around, on this phone: each profile's own. A phone is
 * on mobile data, and in company, so it starts silent and on Wi-Fi only.
 */
object TrailerChoice {
    private var changes by mutableIntStateOf(0)
    private fun prefs(context: Context) = context.getSharedPreferences("harbor.phone.trailers", Context.MODE_PRIVATE)

    fun mode(context: Context, profile: String?): TrailerMode {
        changes
        val kept = prefs(context).getString("mode.$profile", null)
        return TrailerMode.entries.firstOrNull { it.name == kept } ?: TrailerMode.Muted
    }

    fun set(context: Context, profile: String?, mode: TrailerMode) {
        prefs(context).edit().putString("mode.$profile", mode.name).apply()
        changes++
        TrailerStage.forgetSound()
    }

    fun mobile(context: Context, profile: String?): Boolean {
        changes
        return prefs(context).getBoolean("mobile.$profile", false)
    }

    fun setMobile(context: Context, profile: String?, on: Boolean) {
        prefs(context).edit().putBoolean("mobile.$profile", on).apply()
        changes++
    }
}

/** Battery saver, and a call: looked at when a page is about to start a trailer. */
internal fun saving(context: Context): Boolean = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
internal fun calling(context: Context): Boolean =
    context.getSystemService(AudioManager::class.java)?.mode.let { it != null && it != AudioManager.MODE_NORMAL }
