package app.harbor.tv

import android.view.TextureView
import androidx.annotation.OptIn
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.unit.dp
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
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
import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.stream.StreamInfo
import org.schabi.newpipe.extractor.stream.VideoStream

/** How trailers play on their own while browsing (Settings): with their sound, without, or not at all. */
enum class TrailerMode(val label: String) { Sound("With sound"), Muted("Muted"), Off("Off") }

/**
 * Trailers, as the Mac plays them behind its hero: Stremio gives a YouTube id, and the Mac asks
 * yt-dlp for a stream. Here NewPipeExtractor does the same. The picture comes as one stream and
 * the sound as another; on a TV the trailers that play by themselves play with their sound, as
 * Netflix's and the Apple TV app's do, and a remote has no spare button to unmute them with.
 */
object Trailers {
    /** Seconds skipped at the start: trailers open on a ratings card (`heroTrailerLeadIn` on the Mac). */
    const val LEAD_IN_MS = 7_000L

    /** This TV's choice, kept by [TvSettings]; read by every trailer that plays by itself. */
    var mode by mutableStateOf(TrailerMode.Sound)

    private val lock = Mutex()
    private var ready = false
    /** A trailer's picture-only stream, and its best sound for when it is played full screen. */
    class Picked(val video: String, val audio: String?)
    private val found = HashMap<String, Picked?>()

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
        for (id in ytIds) one(id, maxHeight)?.let { return it.video }
        return null
    }

    /**
     * For a trailer that plays by itself: with [sound], the first of [ytIds] that has both
     * picture and sound, else the first with a picture at all, played silent rather than not.
     */
    suspend fun forBackground(ytIds: List<String>, maxHeight: Int, sound: Boolean): Picked? {
        if (sound) withSound(ytIds, maxHeight)?.let { return it }
        return picture(ytIds, maxHeight)?.let { Picked(it, null) }
    }

    /** The picture, with the sound laid alongside where there is one. */
    @OptIn(UnstableApi::class)
    fun source(picked: Picked, withSound: Boolean): androidx.media3.exoplayer.source.MediaSource {
        val sources = DefaultMediaSourceFactory(OkHttpDataSource.Factory(Net.client))
        val video = sources.createMediaSource(MediaItem.fromUri(picked.video))
        val audio = picked.audio?.takeIf { withSound } ?: return video
        return androidx.media3.exoplayer.source.MergingMediaSource(video, sources.createMediaSource(MediaItem.fromUri(audio)))
    }

    /**
     * A trailer taken off the screen mid-sentence: its sound falls away over a moment instead of
     * stopping dead, then its player is let go. The picture has already gone with its view.
     */
    @OptIn(UnstableApi::class)
    fun fadeAndRelease(player: ExoPlayer) {
        if (player.volume <= 0.01f || !player.isPlaying) { player.release(); return }
        background.launch {
            val from = player.volume
            val steps = 12
            for (i in 1..steps) { player.volume = from * (1f - i / steps.toFloat()); delay(SOUND_OUT_MS / steps) }
            player.release()
        }
    }

    /** How long a trailer's sound takes to come up, and to fall away. */
    const val SOUND_IN_MS = 900
    const val SOUND_OUT_MS = 320L

    /** The picture and the sound of the first of [ytIds] that has both: the Trailer button's. */
    suspend fun withSound(ytIds: List<String>, maxHeight: Int): Picked? {
        for (id in ytIds) one(id, maxHeight)?.takeIf { it.audio != null }?.let { return it }
        return null
    }

    private val background = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main)

    /** Looks [meta]'s trailer up ahead of time, so an opening card plays it at once. */
    suspend fun warm(meta: Meta, maxHeight: Int) {
        if (maxHeight == 0) return
        // The caller's: moving on to another card drops what had not started yet.
        withContext(Dispatchers.Default) { idsFor(meta).takeIf { it.isNotEmpty() }?.let { picture(it, maxHeight) } }
    }

    private val metaIds = java.util.concurrent.ConcurrentHashMap<String, List<String>>()

    /** The profile's TMDB key, where its Mac has one: set by the model. */
    var tmdbKey: () -> String? = { null }

    /**
     * The title's trailer ids. A catalog's entry may carry none (search results do not): then its
     * full meta is asked for, as the Mac does (`fetchMeta` in hero.tsx). A title known only to
     * TMDB (its lists' cards) is looked up by its IMDb id too, since Cinemeta's trailer is the
     * title's own where TMDB's newest is often a re-release's; failing both, TMDB's trailers.
     */
    suspend fun idsFor(meta: Meta): List<String> {
        val own = meta.trailerStreams.map { it.ytId }.filter { it.isNotBlank() }.distinct()
        if (own.isNotEmpty()) return own
        metaIds[meta.id]?.let { return it }
        val tt = imdbOf(meta.imdb_id ?: meta.id)
            ?: tmdbKey()?.let { key -> runCatching { Tmdb.imdbId(key, meta.id) }.getOrNull() }
        val cinemeta = if (tt == null) emptyList() else runCatching {
            val full = Stremio.meta(emptyList(), meta.type, tt, meta.name)
            full.trailerStreams.map { it.ytId }.filter { it.isNotBlank() }.distinct()
        }.getOrDefault(emptyList())
        val ids = cinemeta.ifEmpty { tmdbTrailers(meta) }
        metaIds[meta.id] = ids
        return ids
    }

    private suspend fun tmdbTrailers(meta: Meta): List<String> =
        tmdbKey()?.let { key -> runCatching { Tmdb.videos(key, meta).filter { it.kind == "Trailer" || it.kind == "Teaser" }.map { it.ytId }.take(4) }.getOrNull() }.orEmpty()

    /**
     * The trailer to play by itself for [meta]: its own ids first; where YouTube serves none of
     * them here (a trailer blocked in this country), TMDB's other trailers for the title.
     */
    suspend fun resolve(meta: Meta, maxHeight: Int, sound: Boolean): Picked? {
        val ids = idsFor(meta)
        if (ids.isNotEmpty()) forBackground(ids, maxHeight, sound)?.let { return it }
        val more = tmdbTrailers(meta).filter { it !in ids }
        return if (more.isEmpty()) null else forBackground(more, maxHeight, sound)
    }

    /** As [resolve], for the Trailer button: picture and sound, or nothing. */
    suspend fun resolveWithSound(meta: Meta, maxHeight: Int): Picked? {
        val ids = idsFor(meta)
        if (ids.isNotEmpty()) withSound(ids, maxHeight)?.let { return it }
        val more = tmdbTrailers(meta).filter { it !in ids }
        return if (more.isEmpty()) null else withSound(more, maxHeight)
    }

    private suspend fun one(ytId: String, maxHeight: Int): Picked? = lock.withLock {
        found[ytId]?.let { return it }
        if (found.containsKey(ytId)) return null
        val url = withContext(Dispatchers.IO) {
            runCatching {
                if (!ready) { NewPipe.init(OkDownloader); ready = true }
                val info = StreamInfo.getInfo(ServiceList.YouTube, "https://www.youtube.com/watch?v=$ytId")
                val video = pick(info.videoOnlyStreams, maxHeight)?.content ?: return@runCatching null
                // AAC first, as H.264 first: every TV decodes it.
                val sounds = info.audioStreams.filter { it.isUrl }
                val audio = (sounds.filter { it.format == MediaFormat.M4A }.ifEmpty { sounds }).maxByOrNull { it.averageBitrate }?.content
                Picked(video, audio)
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
 * A title's trailer over its picture, as Netflix plays them in its billboard and an opened card:
 * after [waitMs] it fetches the trailer and plays it from [Trailers.LEAD_IN_MS] once through,
 * the picture fading in on its first frame and back out to the artwork at the end. Its sound
 * (where [Trailers.mode] keeps it) comes up slowly once the picture is in, and falls away
 * before anything stops it: while [paused] it holds still and silent; taken away, it fades out.
 * [onShowing] says when it is on screen; `corner` rounds it to a card's. Draws nothing where
 * trailers are turned off.
 */
@OptIn(UnstableApi::class)
@Composable
fun TrailerLayer(meta: Meta, waitMs: Long, paused: Boolean = false, corner: androidx.compose.ui.unit.Dp = 0.dp, onShowing: (Boolean) -> Unit = {}) {
    val fx = LocalFx.current
    val cornerPx = with(androidx.compose.ui.platform.LocalDensity.current) { corner.toPx() }
    val mode = Trailers.mode
    if (mode == TrailerMode.Off) return
    val sound = mode == TrailerMode.Sound
    val context = LocalContext.current
    val alpha = remember { Animatable(0f) }
    val volume = remember { Animatable(0f) }
    var picked by remember { mutableStateOf<Trailers.Picked?>(null) }
    var shown by remember { mutableStateOf(false) }
    var ended by remember { mutableStateOf(false) }
    var aspect by remember { mutableStateOf(0f) }
    val report = rememberUpdatedState(onShowing)
    val pausedNow = rememberUpdatedState(paused)

    LaunchedEffect(meta.id) {
        delay(waitMs)
        picked = Trailers.resolve(meta, fx.trailerHeight, sound)
    }
    val player = remember {
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(4_000, 12_000, 1_000, 2_000)
            .build()
        ExoPlayer.Builder(context)
            .setLoadControl(load)
            .build().apply { this.volume = 0f }
    }
    LaunchedEffect(picked) {
        val p = picked ?: return@LaunchedEffect
        player.setMediaSource(Trailers.source(p, sound), Trailers.LEAD_IN_MS)
        player.prepare()
        player.playWhenReady = !paused
    }
    // Paused, the sound goes first and the picture stops after it; let go, it plays and comes up.
    LaunchedEffect(paused, picked) {
        if (picked == null || ended) return@LaunchedEffect
        if (paused) {
            volume.animateTo(0f, tween(Trailers.SOUND_OUT_MS.toInt()))
            player.playWhenReady = false
        } else player.playWhenReady = true
    }
    LaunchedEffect(shown, paused) {
        if (shown && !paused && sound) volume.animateTo(1f, tween(Trailers.SOUND_IN_MS))
    }
    LaunchedEffect(Unit) { snapshotFlow { volume.value }.collect { player.volume = it } }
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
                if (state == Player.STATE_ENDED) { ended = true; shown = false }
            }
            override fun onPlayerError(error: PlaybackException) {
                android.util.Log.w("HarborTV", "trailer ${meta.id}: ${error.errorCodeName}")
                shown = false
            }
        }
        player.addListener(listener)
        onDispose { player.removeListener(listener); player.clearVideoSurface(); Trailers.fadeAndRelease(player); report.value(false) }
    }
    // Paused while the app is away, so a trailer never plays to an empty room.
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val obs = LifecycleEventObserver { _, e ->
            when (e) {
                Lifecycle.Event.ON_STOP -> player.playWhenReady = false
                Lifecycle.Event.ON_START -> if (!ended) player.playWhenReady = !pausedNow.value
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
                // In a card the picture keeps the card's corners: the view's own outline clip,
                // which the renderer does for a rounded rectangle without a mask.
                if (cornerPx > 0f) {
                    v.outlineProvider = object : android.view.ViewOutlineProvider() {
                        override fun getOutline(view: android.view.View, outline: android.graphics.Outline) =
                            outline.setRoundRect(0, 0, view.width, view.height, cornerPx)
                    }
                    v.clipToOutline = true
                }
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
    // Most trailers are a wide film letterboxed into a 16:9 frame: the black bars are in the
    // picture itself. Behind the page the trailer is scenery, so it is enlarged past the bars.
    val z = LETTERBOX_ZOOM
    if (videoAspect > viewAspect) m.setScale(videoAspect / viewAspect * z, z, width / 2f, height / 2f)
    else m.setScale(z, viewAspect / videoAspect * z, width / 2f, height / 2f)
    setTransform(m)
}

/**
 * The Trailer button's trailer, full screen and with its sound (the Mac's trailer overlay). It
 * fades up from black, plays from the start, and goes back to the title page with Back:
 * Center pauses, Left and Right skip ten seconds. Fades back out before it closes.
 * `ids`: one clip of Trailers & More, instead of the title's own trailer.
 */
@OptIn(UnstableApi::class)
@Composable
fun TrailerScreen(meta: Meta, ids: List<String>? = null, onClose: () -> Unit) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val cover = remember { Animatable(0f) }
    var leaving by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var aspect by remember { mutableStateOf(0f) }
    var position by remember { mutableStateOf(0f) }
    val focus = remember { androidx.compose.ui.focus.FocusRequester() }
    val player = remember {
        ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(OkHttpDataSource.Factory(Net.client)))
            .build()
    }
    LaunchedEffect(Unit) {
        runCatching { focus.requestFocus() }
        cover.animateTo(1f, tween(fx.fadeInMs))
    }
    LaunchedEffect(meta.id) {
        val picked = if (ids != null) Trailers.withSound(ids, fx.trailerHeight) else Trailers.resolveWithSound(meta, fx.trailerHeight)
        if (picked == null) { failed = true; return@LaunchedEffect }
        player.setMediaSource(Trailers.source(picked, withSound = true))
        player.prepare()
        player.playWhenReady = true
    }
    LaunchedEffect(leaving) {
        if (!leaving) return@LaunchedEffect
        player.pause()
        cover.animateTo(0f, tween(fx.fadeOutMs))
        onClose()
    }
    // The line along the bottom: read twice a second, so nothing composes in between.
    LaunchedEffect(shown) {
        while (shown) {
            val d = player.duration
            if (d > 0) position = player.currentPosition.toFloat() / d
            delay(500)
        }
    }
    DisposableEffect(Unit) {
        val listener = object : Player.Listener {
            override fun onRenderedFirstFrame() { shown = true }
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.height > 0) aspect = size.width * size.pixelWidthHeightRatio / size.height
            }
            override fun onPlaybackStateChanged(state: Int) { if (state == Player.STATE_ENDED) leaving = true }
            override fun onPlayerError(error: PlaybackException) {
                android.util.Log.w("HarborTV", "trailer ${meta.id}: ${error.errorCodeName}")
                failed = true
            }
        }
        player.addListener(listener)
        onDispose { player.removeListener(listener); player.release() }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val obs = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_STOP) player.pause() }
        lifecycle.addObserver(obs)
        onDispose { lifecycle.removeObserver(obs) }
    }
    androidx.activity.compose.BackHandler { leaving = true }
    androidx.compose.foundation.layout.Box(
        Modifier.fillMaxSize()
            .fadeWith { cover.value }
            .background(androidx.compose.ui.graphics.Color.Black)
            .focusRequester(focus)
            .focusable()
            .onPreviewKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (e.key) {
                    Key.DirectionCenter, Key.Enter, Key.MediaPlayPause, Key.Spacebar -> { player.playWhenReady = !player.playWhenReady; true }
                    Key.DirectionRight -> { player.seekTo((player.currentPosition + 10_000).coerceAtMost(player.duration.coerceAtLeast(0))); true }
                    Key.DirectionLeft -> { player.seekTo((player.currentPosition - 10_000).coerceAtLeast(0)); true }
                    Key.DirectionUp, Key.DirectionDown -> true
                    else -> false
                }
            },
    ) {
        AndroidView(
            factory = { ctx ->
                TextureView(ctx).also { v ->
                    player.setVideoTextureView(v)
                    v.isFocusable = false
                    v.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> v.fit(v.tag as? Float ?: 0f) }
                }
            },
            update = { v ->
                v.alpha = if (shown) cover.value else 0f
                if (v.tag != aspect) { v.tag = aspect; v.fit(aspect) }
            },
            modifier = Modifier.fillMaxSize().clipToBounds().focusProperties { canFocus = false },
        )
        val words = when {
            failed -> "This trailer can't be played here."
            !shown -> "Loading the trailer…"
            else -> null
        }
        if (words != null) {
            androidx.tv.material3.Text(
                words, style = H.body,
                modifier = Modifier.align(androidx.compose.ui.Alignment.Center),
            )
        }
        if (shown) {
            androidx.compose.foundation.layout.Box(
                Modifier.align(androidx.compose.ui.Alignment.BottomStart).fillMaxWidth().height(3.dp)
                    .drawBehind { drawRect(H.light, size = androidx.compose.ui.geometry.Size(size.width * position, size.height)) },
            )
        }
    }
}

private fun Modifier.fadeWith(alpha: () -> Float): Modifier = graphicsLayer {
    this.alpha = alpha()
    compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha
}

/** Shows the whole picture, letterboxed, as a player does: the opposite of [cover]. */
private fun TextureView.fit(videoAspect: Float) {
    if (videoAspect <= 0f || width == 0 || height == 0) return
    val viewAspect = width.toFloat() / height
    val m = android.graphics.Matrix()
    if (videoAspect > viewAspect) m.setScale(1f, viewAspect / videoAspect, width / 2f, height / 2f)
    else m.setScale(videoAspect / viewAspect, 1f, width / 2f, height / 2f)
    setTransform(m)
}

/**
 * 2.39:1 in a 16:9 frame fills it at about 1.34×. At 1.3 a sliver of bar stayed along the top
 * of the screen, a hard dark line over the page; 1.36 takes it all, with a little to spare.
 */
private const val LETTERBOX_ZOOM = 1.36f
