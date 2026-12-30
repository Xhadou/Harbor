package app.harbor.phone.player

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import androidx.core.content.ContextCompat
import app.harbor.phone.player.FilmAudience.Event

/** Asks Android for the sound while the film plays, and tells of calls, other apps and pulled headphones. */
class FilmEars(private val context: Context, private val hear: (Event) -> Unit) {
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var held = false
    private val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
        .setOnAudioFocusChangeListener { change ->
            when (change) {
                AudioManager.AUDIOFOCUS_GAIN -> hear(Event.CallEnded)
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> hear(Event.CallBegan)
                // A message's chime: Android lowers the film by itself.
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {}
                AudioManager.AUDIOFOCUS_LOSS -> { held = false; hear(Event.SoundLost) }
            }
        }.build()
    private val pulled = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) = hear(Event.HeadphonesOut)
    }

    init { ContextCompat.registerReceiver(context, pulled, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY), ContextCompat.RECEIVER_NOT_EXPORTED) }

    /** False while a call has the sound. */
    fun ask(): Boolean {
        if (!held) held = manager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return held
    }

    fun stop() {
        manager.abandonAudioFocusRequest(request)
        runCatching { context.unregisterReceiver(pulled) }
    }
}
