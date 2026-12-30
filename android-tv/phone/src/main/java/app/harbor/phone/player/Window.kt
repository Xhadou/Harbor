package app.harbor.phone.player

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational
import androidx.activity.ComponentActivity
import androidx.annotation.OptIn
import androidx.core.app.PictureInPictureModeChangedInfo
import androidx.core.util.Consumer
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.media3.common.util.UnstableApi
import app.harbor.core.base.tr
import app.harbor.phone.R

/**
 * The film in the small window. Leaving Harbor while it plays opens it, by itself from Android 12 and
 * by hand below; closing it pauses and keeps the place; coming back finds the film running.
 */
@OptIn(UnstableApi::class)
class Window(private val activity: ComponentActivity, private val film: FilmModel) : DefaultLifecycleObserver {
    /** Where the picture stands on the screen: the window grows out of it. */
    var from: Rect? = null
        set(r) { if (field != r) { field = r; tell() } }

    private val leaves = Runnable { if (Build.VERSION.SDK_INT < 31 && goes) open() }
    private val mode = Consumer<PictureInPictureModeChangedInfo> { info ->
        if (info.isInPictureInPictureMode) film.windowChanged(true)
        // Android stops the activity before it says that the window was closed.
        else if (activity.lifecycle.currentState == Lifecycle.State.CREATED) film.windowClosed()
        else film.windowChanged(false)
    }
    private val goes: Boolean get() = !film.closed && film.cameUp && film.failure == null && !film.resting

    fun attach() {
        activity.addOnUserLeaveHintListener(leaves)
        activity.addOnPictureInPictureModeChangedListener(mode)
        activity.lifecycle.addObserver(this)
        film.window = this
        tell()
    }

    fun detach() {
        activity.removeOnUserLeaveHintListener(leaves)
        activity.removeOnPictureInPictureModeChangedListener(mode)
        activity.lifecycle.removeObserver(this)
        if (film.window === this) film.window = null
        if (has(activity) && Build.VERSION.SDK_INT >= 31) runCatching { activity.setPictureInPictureParams(PictureInPictureParams.Builder().setAutoEnterEnabled(false).build()) }
    }

    // In the small window too: Android stops that only when the screen goes off or it is closed.
    override fun onStop(owner: LifecycleOwner) { if (!activity.isChangingConfigurations) film.hear(FilmAudience.Event.Gone) }
    override fun onStart(owner: LifecycleOwner) = film.hear(FilmAudience.Event.Back)

    fun open(): Boolean = has(activity) && runCatching { activity.enterPictureInPictureMode(params()) }.getOrDefault(false)

    /** Its buttons and its shape follow the film. */
    fun tell() { if (has(activity)) runCatching { activity.setPictureInPictureParams(params()) } }

    private fun params(): PictureInPictureParams = PictureInPictureParams.Builder().apply {
        val s = film.size
        val wide = if (s.width > 0 && s.height > 0) s.width * s.pixelWidthHeightRatio / s.height else 16f / 9
        // Android refuses anything narrower or wider.
        setAspectRatio(Rational((wide.coerceIn(0.42f, 2.38f) * 1_000).toInt(), 1_000))
        from?.let(::setSourceRectHint)
        setActions(listOf(
            action(BACK, R.drawable.pip_back, tr("Back {n}s", "n" to film.settings.seekBackMs / 1_000)),
            if (film.resting) action(PLAY, R.drawable.pip_play, tr("Play")) else action(PAUSE, R.drawable.pip_pause, tr("Pause")),
            action(FORWARD, R.drawable.pip_forward, tr("Forward {n}s", "n" to film.settings.seekForwardMs / 1_000)),
        ))
        if (Build.VERSION.SDK_INT >= 31) { setAutoEnterEnabled(goes); setSeamlessResizeEnabled(true) }
    }.build()

    private fun action(what: String, icon: Int, words: String) = RemoteAction(
        Icon.createWithResource(activity, icon), words, words,
        PendingIntent.getBroadcast(activity, what.hashCode(), Intent(activity, WindowButtons::class.java).setAction(what), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
    )

    companion object {
        internal const val BACK = "app.harbor.phone.window.BACK"
        internal const val PLAY = "app.harbor.phone.window.PLAY"
        internal const val PAUSE = "app.harbor.phone.window.PAUSE"
        internal const val FORWARD = "app.harbor.phone.window.FORWARD"
        fun has(a: Activity): Boolean = a.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }
}

/** The small window's buttons, which Android presses from outside. */
class WindowButtons : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val film = FilmKeeper.film ?: return
        when (intent.action) {
            Window.BACK -> film.go(-film.settings.seekBackMs)
            Window.FORWARD -> film.go(film.settings.seekForwardMs)
            Window.PLAY -> film.run()
            Window.PAUSE -> film.rest()
        }
    }
}
