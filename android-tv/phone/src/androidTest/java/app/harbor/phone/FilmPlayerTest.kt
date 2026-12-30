package app.harbor.phone

import android.graphics.ImageFormat
import android.media.ImageReader
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Surface
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.text.Cue
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.harbor.phone.player.FilmPlayer
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Takes a film's pictures and drops them, as the screen would show them. */
internal class Nowhere {
    init { assumeTrue("Android 9's emulator has no room for a picture nobody sees, and its decoder falls over that", Build.VERSION.SDK_INT >= 29) }
    private val reader = ImageReader.newInstance(320, 180, ImageFormat.PRIVATE, 3).apply { setOnImageAvailableListener({ it.acquireLatestImage()?.close() }, Handler(Looper.getMainLooper())) }
    val surface: Surface get() = reader.surface
    fun close() = reader.close()
}

/*
 * What films come with, through the phone's own player: the sound formats many phones have no
 * decoder for (a second of a 5.1 tone each), and the three kinds of subtitles in one file.
 */
@RunWith(AndroidJUnit4::class)
@OptIn(UnstableApi::class)
class FilmPlayerTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    @Test fun aac() = plays("aac.mkv")
    @Test fun dolbyDigital() = plays("ac3.mkv")
    @Test fun dolbyDigitalInMp4() = plays("ac3.mp4")
    @Test fun dolbyDigitalPlus() = plays("eac3.mkv")
    @Test fun dts() = plays("dts.mkv")
    @Test fun dolbyTrueHd() = plays("truehd.mkv")

    @Test fun plainSubtitles() = assertTrue(shows("de").any { it.text?.toString() == "Plain line" })
    @Test fun drawnSubtitles() = assertTrue(shows("fr").any { it.bitmap != null })
    /** libass draws these itself: Media3 gets no words to write. */
    @Test fun styledSubtitles() = assertEquals(emptyList<Cue>(), shows("en"))

    private class Run { var failure: String? = null; var decoder: String? = null; val cues = mutableListOf<Cue>(); var ended = false; var chosen = false }

    private fun plays(clip: String) {
        val run = run(clip, null)
        assertNull(run.failure)
        assertTrue("$clip did not play to the end", run.ended)
        assertNotNull("no sound decoder ran for $clip", run.decoder)
    }

    private fun shows(language: String): List<Cue> {
        val run = run("subtitles.mkv", language)
        assertNull(run.failure)
        assertTrue("no track in $language", run.chosen)
        assertTrue("it did not play to the end", run.ended)
        return run.cues
    }

    private fun run(clip: String, language: String?): Run {
        val app = instrumentation.targetContext
        val file = File(app.cacheDir, clip)
        instrumentation.context.assets.open(clip).use { from -> file.outputStream().use { from.copyTo(it) } }
        val run = Run()
        lateinit var player: FilmPlayer
        val nowhere = Nowhere()
        instrumentation.runOnMainSync {
            player = FilmPlayer(app)
            player.exo.addAnalyticsListener(object : AnalyticsListener {
                override fun onAudioDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long) { run.decoder = decoderName }
            })
            player.exo.addListener(object : Player.Listener {
                override fun onPlayerError(error: PlaybackException) { run.failure = "${error.errorCodeName}: ${error.cause}" }
                override fun onPlaybackStateChanged(state: Int) {
                    if (state == Player.STATE_ENDED) run.ended = true
                    if (state != Player.STATE_READY || language == null || run.chosen) return
                    val g = player.exo.currentTracks.groups.firstOrNull { it.type == C.TRACK_TYPE_TEXT && it.getTrackFormat(0).language == language && it.isTrackSupported(0) } ?: return
                    run.chosen = true
                    player.exo.trackSelectionParameters = player.exo.trackSelectionParameters.buildUpon().setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, 0)).build()
                }
                override fun onCues(cueGroup: CueGroup) { run.cues += cueGroup.cues }
            })
            // Without anywhere to draw, a film with a picture never comes to its end.
            player.exo.setVideoSurface(nowhere.surface)
            player.exo.setMediaItem(MediaItem.fromUri(Uri.fromFile(file)))
            player.exo.prepare()
            player.exo.play()
        }
        val until = SystemClock.elapsedRealtime() + 60_000
        while (!run.ended && run.failure == null && SystemClock.elapsedRealtime() < until) SystemClock.sleep(50)
        instrumentation.runOnMainSync { player.release(); nowhere.close() }
        return run
    }
}
