package app.harbor.phone.player

import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

/**
 * The film outside of Harbor: the lock screen, headphones, a watch, and the notification with the
 * title's picture. It holds nothing itself; the film is the [FilmKeeper]'s.
 */
@OptIn(UnstableApi::class)
class FilmService : MediaSessionService() {
    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = FilmKeeper.film?.session

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val session = FilmKeeper.film?.session
        if (session == null) stopSelf() else if (!isSessionAdded(session)) addSession(session)
        super.onStartCommand(intent, flags, startId)
        // Started again by Android there would be no film to show.
        return START_NOT_STICKY
    }

    /** Harbor was swiped away: the place is kept, and the film goes. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        FilmKeeper.film?.close()
        stopSelf()
    }

    override fun onDestroy() {
        sessions.toList().forEach(::removeSession)
        super.onDestroy()
    }
}

/** What the outside sees and moves: every press goes through the film's own rules. */
@OptIn(UnstableApi::class)
internal class FilmRemote(private val film: FilmModel, player: Player) : ForwardingPlayer(player) {
    override fun play() = film.run()
    /** A session prepares a player that stands still: this one is still because its source failed. */
    override fun prepare() {}
    override fun pause() = film.rest()
    override fun setPlayWhenReady(playWhenReady: Boolean) = if (playWhenReady) film.run() else film.rest()
    override fun seekBack() = film.go(-film.settings.seekBackMs)
    override fun seekForward() = film.go(film.settings.seekForwardMs)
    override fun getSeekBackIncrement() = film.settings.seekBackMs
    override fun getSeekForwardIncrement() = film.settings.seekForwardMs
    override fun seekToNext() = film.playNext()
    override fun seekToNextMediaItem() = film.playNext()
    override fun hasNextMediaItem() = film.next != null
    override fun seekToPrevious() = film.settle(0)

    override fun getAvailableCommands(): Player.Commands = super.getAvailableCommands().buildUpon()
        .addIf(Player.COMMAND_SEEK_TO_NEXT, film.next != null).addIf(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, film.next != null)
        .removeAll(Player.COMMAND_STOP, Player.COMMAND_SET_MEDIA_ITEM, Player.COMMAND_CHANGE_MEDIA_ITEMS).build()
    override fun isCommandAvailable(command: Int) = availableCommands.contains(command)
}
