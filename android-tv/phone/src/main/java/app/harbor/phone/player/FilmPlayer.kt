package app.harbor.phone.player

import android.app.ActivityManager
import android.content.Context
import android.media.AudioManager
import android.net.Uri
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.ForwardingRenderer
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.RendererConfiguration
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.SampleStream
import androidx.media3.exoplayer.text.TextOutput
import app.harbor.core.usage.Meter
import app.harbor.core.usage.UsageBook
import app.harbor.core.usage.counted
import app.harbor.core.usage.labelled
import io.github.peerless2012.ass.media.AssHandler
import io.github.peerless2012.ass.media.render.AssRenderer
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient

/** How much later than the picture something comes, in ms. Read on the playback thread. */
class Shift(private val most: Long) {
    @Volatile var ms = 0L
        set(value) { field = value.coerceIn(-most, most) }
    val us: Long get() = ms * 1_000
}

/**
 * ExoPlayer set up for a phone: read ahead by the memory there is, FFmpeg's sound behind the
 * phone's own decoders, styled subtitles by libass, and both subtitles and sound movable in time.
 * It outlives the page and is used again for the next source and the next episode.
 */
@OptIn(UnstableApi::class)
class FilmPlayer(context: Context, val styled: Styled = Styled(context), downmix: Boolean = false) {
    val subtitles = Shift(60_000)
    val sound = Shift(60_000)
    val session: Int = (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).generateAudioSessionId()

    /** What the film's server wants to be told, and the addresses that are other people's. */
    @Volatile var headers: Map<String, String> = emptyMap()
    @Volatile var foreign: Set<Uri> = emptySet()
    /** What is played, for the book of what was used. */
    @Volatile var label = Meter.Label(UsageBook.Kind.film)

    val exo: ExoPlayer

    init {
        val memory = (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).memoryClass
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(30_000, 60_000, 1_000, 2_500)
            .setTargetBufferBytes(readAheadBytes(memory))
            .build()
        val web = OkHttpDataSource.Factory { client.labelled(label).newCall(it) }.setUserAgent(AGENT)
        // A film's sign-in is for its own server, never for who serves the subtitles.
        val told = ResolvingDataSource.Factory(web) { spec ->
            val more = headers
            if (more.isEmpty() || spec.uri in foreign) spec else spec.withAdditionalHeaders(more)
        }
        exo = ExoPlayer.Builder(context, FilmRenderers(context, styled.handler, subtitles, sound, downmix))
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, told), styled.files).setSubtitleParserFactory(styled.beside))
            .setLoadControl(load)
            // Calls and headphones are FilmEars': what it was doing before decides what follows.
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), false)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        exo.setAudioSessionId(session)
        styled.start(exo)
    }

    fun release() { exo.release(); styled.release() }

    internal companion object {
        /** What hosts see: some answer browsers and players differently. */
        const val AGENT = "VLC/3.0.20 LibVLC/3.0.20"
        private val client: OkHttpClient by lazy { OkHttpClient.Builder().connectTimeout(15, TimeUnit.SECONDS).readTimeout(20, TimeUnit.SECONDS).counted(UsageBook.Kind.film).build() }
    }
}

/** Media3's renderers with FFmpeg after the phone's decoders, libass's clock, and both kinds of [Shift]. */
@OptIn(UnstableApi::class)
class FilmRenderers(
    context: Context, private val ass: AssHandler, private val text: Shift, private val sound: Shift, private val downmix: Boolean = false,
) : DefaultRenderersFactory(context) {
    init {
        // ON, not PREFER: the phone's own decoder, or a receiver on the other end, still comes first.
        setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)
        setEnableDecoderFallback(true)
    }

    override fun buildTextRenderers(context: Context, output: TextOutput, outputLooper: Looper, extensionRendererMode: Int, out: ArrayList<Renderer>) {
        val from = out.size
        super.buildTextRenderers(context, output, outputLooper, extensionRendererMode, out)
        for (i in from until out.size) out[i] = Shifted(out[i], text)
        out += Shifted(AssRenderer(ass), text)
    }

    override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioOutputPlaybackParams: Boolean): AudioSink? =
        (if (downmix) stereo() else super.buildAudioSink(context, enableFloatOutput, enableAudioOutputPlaybackParams))?.let { ShiftedSound(it, sound) }

    /** Decoded on the phone, never handed on whole to a receiver, so that every channel can be mixed into two. */
    private fun stereo(): AudioSink {
        val mix = ChannelMixingAudioProcessor()
        for (channels in 1..8) mix.putChannelMixingMatrix(ChannelMixingMatrix(channels, 2, twoOf(channels)))
        return DefaultAudioSink.Builder().setAudioProcessors(arrayOf(mix)).build()
    }
}

/**
 * How much of each of [channels] (front left, right, centre, bass, then the surrounds) goes into the left and the right
 * of two, row by channel. The bass channel is left out; a row never adds up to more than the whole, so nothing clips.
 */
internal fun twoOf(channels: Int): FloatArray {
    val half = 0.7071f
    val (l, r) = when (channels) {
        1 -> listOf(1f) to listOf(1f)
        2 -> listOf(1f, 0f) to listOf(0f, 1f)
        3 -> listOf(1f, 0f, half) to listOf(0f, 1f, half)
        4 -> listOf(1f, 0f, half, 0f) to listOf(0f, 1f, 0f, half)
        5 -> listOf(1f, 0f, half, half, 0f) to listOf(0f, 1f, half, 0f, half)
        6 -> listOf(1f, 0f, half, 0f, half, 0f) to listOf(0f, 1f, half, 0f, 0f, half)
        7 -> listOf(1f, 0f, half, 0f, half, 0f, half) to listOf(0f, 1f, half, 0f, 0f, half, half)
        else -> listOf(1f, 0f, half, 0f, half, 0f, half, 0f) to listOf(0f, 1f, half, 0f, 0f, half, 0f, half)
    }
    val most = maxOf(l.sum(), r.sum()).coerceAtLeast(1f)
    return FloatArray(channels * 2) { i -> (if (i % 2 == 0) l else r)[i / 2] / most }
}

/** Runs a renderer on the film's clock moved by [by]. */
@OptIn(UnstableApi::class)
private class Shifted(r: Renderer, private val by: Shift) : ForwardingRenderer(r) {
    override fun enable(
        configuration: RendererConfiguration, formats: Array<out Format>, stream: SampleStream, positionUs: Long,
        joining: Boolean, mayRenderStartOfStream: Boolean, startPositionUs: Long, offsetUs: Long, mediaPeriodId: MediaSource.MediaPeriodId,
    ) = super.enable(configuration, formats, stream, positionUs - by.us, joining, mayRenderStartOfStream, startPositionUs, offsetUs, mediaPeriodId)

    override fun resetPosition(positionUs: Long) = super.resetPosition(positionUs - by.us)
    override fun render(positionUs: Long, elapsedRealtimeUs: Long) = super.render(positionUs - by.us, elapsedRealtimeUs)
    override fun getDurationToProgressUs(positionUs: Long, elapsedRealtimeUs: Long): Long = super.getDurationToProgressUs(positionUs - by.us, elapsedRealtimeUs)
}

/** The film's clock is the sound's: told that it is further on, the picture runs ahead of it. */
@OptIn(UnstableApi::class)
private class ShiftedSound(sink: AudioSink, private val by: Shift) : ForwardingAudioSink(sink) {
    override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
        val at = super.getCurrentPositionUs(sourceEnded)
        return if (at == AudioSink.CURRENT_POSITION_NOT_SET) at else at + by.us
    }
}
