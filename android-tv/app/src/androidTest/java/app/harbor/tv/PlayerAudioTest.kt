package app.harbor.tv

import android.net.Uri
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/*
 * The sound formats films come with, played through the player's own renderers. Many TVs have
 * no decoder for Dolby or DTS; each clip (a second of a 5.1 tone) must still play through.
 */
@RunWith(AndroidJUnit4::class)
@OptIn(UnstableApi::class)
class PlayerAudioTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    @Test fun aac() = plays("aac.mkv")
    @Test fun dolbyDigital() = plays("ac3.mkv")
    @Test fun dolbyDigitalInMp4() = plays("ac3.mp4")
    @Test fun dolbyDigitalPlus() = plays("eac3.mkv")
    @Test fun dts() = plays("dts.mkv")
    @Test fun dolbyTrueHd() = plays("truehd.mkv")

    private fun plays(clip: String) {
        val app = instrumentation.targetContext
        val file = File(app.cacheDir, clip)
        instrumentation.context.assets.open(clip).use { from -> file.outputStream().use { from.copyTo(it) } }
        val done = CountDownLatch(1)
        var failure: String? = null
        var decoder: String? = null
        var player: ExoPlayer? = null
        instrumentation.runOnMainSync {
            player = ExoPlayer.Builder(app, playerRenderers(app, SubtitleDelay())).build().apply {
                addAnalyticsListener(object : AnalyticsListener {
                    override fun onAudioDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long) {
                        decoder = decoderName
                    }
                })
                addListener(object : Player.Listener {
                    override fun onTracksChanged(tracks: Tracks) {
                        val audio = tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
                        if (audio.isNotEmpty() && audio.none { it.isSelected }) {
                            failure = "can't play ${audio[0].getTrackFormat(0).sampleMimeType} on this TV"
                            done.countDown()
                        }
                    }

                    override fun onPlaybackStateChanged(state: Int) {
                        if (state == Player.STATE_ENDED) done.countDown()
                    }

                    override fun onPlayerError(error: PlaybackException) {
                        failure = "${error.errorCodeName}: ${error.cause}"
                        done.countDown()
                    }
                })
                setMediaItem(MediaItem.fromUri(Uri.fromFile(file)))
                prepare()
                play()
            }
        }
        val finished = done.await(20, TimeUnit.SECONDS)
        instrumentation.runOnMainSync { player?.release() }
        Log.i("PlayerAudioTest", "$clip: decoder=$decoder failure=$failure finished=$finished")
        assertNull(failure)
        assertTrue("$clip did not play to the end", finished)
        assertNotNull("no audio decoder ran for $clip", decoder)
    }
}
