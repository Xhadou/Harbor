package app.harbor.phone.player

import android.annotation.SuppressLint
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.tv.GuessedStart
import app.harbor.tv.SleepTimer
import app.harbor.tv.TrackPrefs

/**
 * Holds the film that runs. Its page comes and goes, and so does the activity: turning the phone,
 * the small window and the lock screen leave the film as it is, and only closing it ends it.
 */
@SuppressLint("StaticFieldLeak") // The app's own context.
object FilmKeeper {
    var film by mutableStateOf<FilmModel?>(null)
        private set
    private var asked: String? = null

    /** It lives through the change of episode, and ends with the player. */
    val sleep = SleepTimer()
    internal val prefs = TrackPrefs()

    /** The film for [r], begun where it isn't running yet. */
    fun film(context: Context, r: PlaybackRequest, host: FilmHost): FilmModel {
        film?.let { if (asked == r.id && !it.closed) return it; it.close() }
        asked = r.id
        return FilmModel(context.applicationContext, r, host).also { film = it; it.exo.addListener(GuessedStart(it.exo) { host.guessedPlace(it.request) }); it.start() }
    }

    /** The page of [r] has gone, whichever way: its film goes with it, and no other. */
    fun close(r: PlaybackRequest) { if (asked == r.id) film?.close() }

    internal fun ended(m: FilmModel) { if (film === m) { film = null; asked = null } }
}
