package app.harbor.tv

import android.content.Context
import android.os.Looper
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.Format
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ForwardingRenderer
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.RendererConfiguration
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.SampleStream
import androidx.media3.exoplayer.text.TextOutput

/*
 * Subtitles shown earlier or later than the picture (the Mac's sub-delay; Media3 has none).
 * The text renderer runs on the playback clock moved by the delay: later reads it behind the
 * picture, earlier ahead, out of the subtitles already loaded (the buffer holds 15 to 30 s,
 * far more than any offset needs).
 */

/** The offset for one playback. Positive: subtitles later. */
class SubtitleDelay {
    var ms by mutableLongStateOf(0L)
        private set
    /** Read on the playback thread. */
    @Volatile var us = 0L
        private set

    fun set(value: Long) {
        ms = value.coerceIn(-MAX_MS, MAX_MS)
        us = ms * 1_000
    }

    fun nudge(stepMs: Long) = set(ms + stepMs)

    companion object {
        const val STEP_MS = 250L
        const val MAX_MS = 10_000L
    }
}

@OptIn(UnstableApi::class)
private class DelayedText(text: Renderer, private val delay: SubtitleDelay) : ForwardingRenderer(text) {
    override fun enable(
        configuration: RendererConfiguration, formats: Array<out Format>, stream: SampleStream, positionUs: Long,
        joining: Boolean, mayRenderStartOfStream: Boolean, startPositionUs: Long, offsetUs: Long, mediaPeriodId: MediaSource.MediaPeriodId,
    ) = super.enable(configuration, formats, stream, positionUs - delay.us, joining, mayRenderStartOfStream, startPositionUs, offsetUs, mediaPeriodId)

    override fun resetPosition(positionUs: Long) = super.resetPosition(positionUs - delay.us)

    override fun render(positionUs: Long, elapsedRealtimeUs: Long) = super.render(positionUs - delay.us, elapsedRealtimeUs)

    override fun getDurationToProgressUs(positionUs: Long, elapsedRealtimeUs: Long): Long =
        super.getDurationToProgressUs(positionUs - delay.us, elapsedRealtimeUs)
}

/** Media3's renderers, with the text ones on [delay]'s clock. */
@OptIn(UnstableApi::class)
fun delayedTextRenderers(context: Context, delay: SubtitleDelay): DefaultRenderersFactory =
    object : DefaultRenderersFactory(context) {
        override fun buildTextRenderers(context: Context, output: TextOutput, outputLooper: Looper, extensionRendererMode: Int, out: java.util.ArrayList<Renderer>) {
            val from = out.size
            super.buildTextRenderers(context, output, outputLooper, extensionRendererMode, out)
            for (i in from until out.size) out[i] = DelayedText(out[i], delay)
        }
    }
