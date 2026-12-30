package app.harbor.phone.player

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import app.harbor.core.playback.FilmCamera
import app.harbor.core.playback.FilmPicture
import app.harbor.core.playback.KeyCamera
import app.harbor.phone.base.Reach
import app.harbor.phone.pages.trailers.saving
import kotlinx.coroutines.flow.Flow

/** The line's pictures with an eye on the phone: over the whole film only on Wi-Fi, else none but where the finger is. */
class PhoneCamera(private val pictures: FilmCamera, private val local: Boolean, private val spare: (Boolean) -> Spare) : FilmCamera {
    /** What the phone can spare for pictures nobody has asked for yet. */
    enum class Spare { All, Finger, None }

    override val taken: Flow<FilmPicture> get() = pictures.taken
    override suspend fun open(): Boolean = pictures.open()

    /** Not opened a second time for nothing where that costs somebody. */
    override suspend fun prepare() { if (spare(local) == Spare.All) pictures.prepare() }
    override suspend fun picture(at: Double) { if (spare(local) != Spare.None) pictures.picture(at) }

    override suspend fun prefetch(places: List<Double>, pointed: Boolean, duration: Double?, helpers: Int) = when (spare(local)) {
        Spare.None -> pictures.prefetch(emptyList(), pointed, null, 0)
        // The two nearest the finger, not a whole stretch of them.
        Spare.Finger -> pictures.prefetch(if (pointed) places.take(2) else emptyList(), pointed, null, 0)
        Spare.All -> pictures.prefetch(places, pointed, duration, helpers)
    }

    override fun place(seconds: Double): Double = pictures.place(seconds)
    override fun know(places: Set<Int>) = pictures.know(places)
    override fun stop() = pictures.stop()

    companion object {
        /** Over a whole film on Wi-Fi: as many as this, no closer than this in seconds, and no more than fifty megabytes. */
        val limits = KeyCamera.Limits(most = 120, apart = 15.0, budget = 50L shl 20, together = 4)

        fun now(context: Context, local: Boolean, seen: Boolean): Spare = when {
            !seen -> Spare.None
            saving(context) || hot(context) || context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true -> Spare.Finger
            local || Reach.free -> Spare.All
            else -> Spare.Finger
        }

        private fun hot(context: Context) = Build.VERSION.SDK_INT >= 29 && (context.getSystemService(PowerManager::class.java)?.currentThermalStatus ?: 0) >= PowerManager.THERMAL_STATUS_SEVERE
    }
}
