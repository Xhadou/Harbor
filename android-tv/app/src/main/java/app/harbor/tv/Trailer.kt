package app.harbor.tv

import android.view.TextureView
import androidx.annotation.OptIn
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.VideoStream

/**
 * Trailers, as the Mac plays them behind its hero: Stremio gives a YouTube id, and the Mac asks
 * yt-dlp for a picture-only stream. Here NewPipeExtractor does the same. Only the picture is
 * fetched, since the Mac's background trailers play muted.
 */
object Trailers {
    /** Seconds skipped at the start: trailers open on a ratings card (`heroTrailerLeadIn` on the Mac). */
    const val LEAD_IN_MS = 7_000L

    private val lock = Mutex()
    private var ready = false
    private val found = HashMap<String, String?>()

    private object OkDownloader : Downloader() {
        override fun execute(request: Request): Response {
            val body = request.dataToSend()?.toRequestBody()
            val builder = okhttp3.Request.Builder().url(request.url()).method(request.httpMethod(), body)
            request.headers().forEach { (k, values) -> values.forEach { builder.addHeader(k, it) } }
            Net.client.newCall(builder.build()).execute().use { r ->
                return Response(r.code, r.message, r.headers.toMultimap(), r.body?.string(), r.request.url.toString())
            }
        }
    }

    /**
     * A playable picture-only URL from the first of [ytIds] YouTube will serve here, no taller
     * than [maxHeight], or null. Several ids, as on the Mac: a trailer can be blocked in one
     * country and its re-upload not. H.264 first: every TV decodes it in hardware. Answers are
     * kept for the session, so a slide that comes round again starts at once.
     */
    suspend fun picture(ytIds: List<String>, maxHeight: Int): String? {
        for (id in ytIds) one(id, maxHeight)?.let { return it }
        return null
    }

    private val background = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main)

    /** Looks [meta]'s trailer up ahead of time, so an opening card plays it at once. */
    fun warm(meta: Meta, maxHeight: Int) {
        if (maxHeight == 0) return
        background.launch { idsFor(meta).takeIf { it.isNotEmpty() }?.let { picture(it, maxHeight) } }
    }

    private val metaIds = HashMap<String, List<String>>()

    /**
     * The title's trailer ids. A catalog's entry may carry none (search results do not): then its
     * full meta is asked for, as the Mac does (`fetchMeta` in hero.tsx).
     */
    suspend fun idsFor(meta: Meta): List<String> {
        val own = meta.trailerStreams.map { it.ytId }.filter { it.isNotBlank() }.distinct()
        if (own.isNotEmpty() || !meta.id.startsWith("tt")) return own
        metaIds[meta.id]?.let { return it }
        val ids = runCatching {
            val full = Stremio.meta(emptyList(), meta.type, meta.id, meta.name)
            full.trailerStreams.map { it.ytId }.filter { it.isNotBlank() }.distinct()
        }.getOrDefault(emptyList())
        metaIds[meta.id] = ids
        return ids
    }

    private suspend fun one(ytId: String, maxHeight: Int): String? = lock.withLock {
        found[ytId]?.let { return it }
        if (found.containsKey(ytId)) return null
        val url = withContext(Dispatchers.IO) {
            runCatching {
                if (!ready) { NewPipe.init(OkDownloader); ready = true }
                val info = StreamInfo.getInfo(ServiceList.YouTube, "https://www.youtube.com/watch?v=$ytId")
                pick(info.videoOnlyStreams, maxHeight)?.content
            }.onFailure { android.util.Log.w("HarborTV", "trailer $ytId: ${it.message}") }.getOrNull()
        }
        found[ytId] = url
        url
    }

    private fun pick(streams: List<VideoStream>, maxHeight: Int): VideoStream? {
        val usable = streams.filter { it.isUrl && it.height in 1..maxHeight }
        val avc = usable.filter { it.codec?.startsWith("avc1") == true }
        return (avc.ifEmpty { usable }).maxByOrNull { it.height * 1000 + it.fps }
    }
}

/**
 * A title's trailer over its picture, as the Mac plays them behind the hero and in an opened card:
 * after [waitMs] it fetches the picture, plays it muted from [Trailers.LEAD_IN_MS] once through,
 * fading in on the first frame and back out to the artwork at the end. [onShowing] says when it
 * is on screen. While [paused] it holds still: the hero's waits while a card's plays.
 * Draws nothing on a tier without trailers.
 */
@OptIn(UnstableApi::class)
@Composable
fun TrailerLayer(meta: Meta, waitMs: Long, paused: Boolean = false, onShowing: (Boolean) -> Unit = {}) {
    val fx = LocalFx.current
    if (fx.trailerHeight == 0) return
    val context = LocalContext.current
    val alpha = remember { Animatable(0f) }
    var url by remember { mutableStateOf<String?>(null) }
    var shown by remember { mutableStateOf(false) }
    var aspect by remember { mutableStateOf(0f) }
    val report = rememberUpdatedState(onShowing)
    val pausedNow = rememberUpdatedState(paused)

    LaunchedEffect(meta.id) {
        delay(waitMs)
        val ids = Trailers.idsFor(meta)
        if (ids.isNotEmpty()) url = Trailers.picture(ids, fx.trailerHeight)
    }
    val player = remember {
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(4_000, 12_000, 1_000, 2_000)
            .build()
        ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(OkHttpDataSource.Factory(Net.client)))
            .setLoadControl(load)
            .build().apply { volume = 0f }
    }
    LaunchedEffect(url) {
        val u = url ?: return@LaunchedEffect
        player.setMediaItem(MediaItem.fromUri(u), Trailers.LEAD_IN_MS)
        player.prepare()
        player.playWhenReady = !paused
    }
    LaunchedEffect(paused, url) {
        if (url != null && player.playbackState != Player.STATE_ENDED) player.playWhenReady = !paused
    }
    LaunchedEffect(shown) {
        report.value(shown)
        alpha.animateTo(if (shown) 1f else 0f, tween(fx.crossfadeMs * 2))
    }
    DisposableEffect(Unit) {
        val listener = object : Player.Listener {
            override fun onRenderedFirstFrame() { shown = true }
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.height > 0) aspect = size.width * size.pixelWidthHeightRatio / size.height
            }
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) shown = false
            }
            override fun onPlayerError(error: PlaybackException) {
                android.util.Log.w("HarborTV", "trailer ${meta.id}: ${error.errorCodeName}")
                shown = false
            }
        }
        player.addListener(listener)
        onDispose { player.removeListener(listener); player.release(); report.value(false) }
    }
    // Paused while the app is away, so a trailer never plays to an empty room.
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val obs = LifecycleEventObserver { _, e ->
            when (e) {
                Lifecycle.Event.ON_STOP -> player.playWhenReady = false
                Lifecycle.Event.ON_START -> if (player.playbackState != Player.STATE_ENDED) player.playWhenReady = !pausedNow.value
                else -> {}
            }
        }
        lifecycle.addObserver(obs)
        onDispose { lifecycle.removeObserver(obs) }
    }
    AndroidView(
        factory = { ctx ->
            TextureView(ctx).also { v ->
                player.setVideoTextureView(v)
                v.alpha = 0f
                v.isFocusable = false
                v.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> v.cover(v.tag as? Float ?: 0f) }
            }
        },
        update = { v ->
            v.alpha = alpha.value
            if (v.tag != aspect) { v.tag = aspect; v.cover(aspect) }
        },
        // The scaled picture would otherwise draw past the hero, over the rows below. A view's
        // holder takes part in focus; a picture never should, or focus vanishes into it.
        modifier = Modifier.fillMaxSize().clipToBounds().focusProperties { canFocus = false },
    )
}

/**
 * Fills the view with the picture and crops what spills over, as the Mac's `object-cover` does.
 * A TextureView otherwise stretches the frame to its own shape, and the hero is wider than 16:9.
 */
private fun TextureView.cover(videoAspect: Float) {
    if (videoAspect <= 0f || width == 0 || height == 0) return
    val viewAspect = width.toFloat() / height
    val m = android.graphics.Matrix()
    if (videoAspect > viewAspect) m.setScale(videoAspect / viewAspect, 1f, width / 2f, height / 2f)
    else m.setScale(1f, viewAspect / videoAspect, width / 2f, height / 2f)
    setTransform(m)
}
