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
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import kotlinx.coroutines.delay

/** Which stream YouTube turned away, and how: the picture and the sound are asked for apart. */
@OptIn(UnstableApi::class)
private fun refused(error: PlaybackException): String? =
    (error.cause as? HttpDataSource.InvalidResponseCodeException)
        ?.let { " (${it.responseCode}, itag ${it.dataSpec.uri.getQueryParameter("itag")})" }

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
fun TrailerLayer(meta: Meta, waitMs: Long, maxHeight: Int, paused: Boolean = false, corner: androidx.compose.ui.unit.Dp = 0.dp, onShowing: (Boolean) -> Unit = {}) {
    val fx = LocalFx.current
    val cornerPx = with(androidx.compose.ui.platform.LocalDensity.current) { corner.toPx() }
    val mode = Trailers.mode
    if (mode == TrailerMode.Off) return
    val sound = mode == TrailerMode.Sound
    val context = LocalContext.current
    val alpha = remember { Animatable(0f) }
    val volume = remember { Animatable(0f) }
    var picked by remember { mutableStateOf<Trailers.Picked?>(null) }
    // Stays true once a trailer was found, so asking again never takes the picture away mid-fade.
    var found by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    var ended by remember { mutableStateOf(false) }
    var aspect by remember { mutableStateOf(0f) }
    var bar by remember { mutableStateOf<Float?>(null) }
    var refusals by remember { mutableStateOf(0) }
    val report = rememberUpdatedState(onShowing)
    val pausedNow = rememberUpdatedState(paused)

    LaunchedEffect(meta.id, refusals) {
        if (refusals == 0) delay(waitMs) else picked?.let { Trailers.forget(it.id) }
        val answer = Trailers.resolve(meta, maxHeight, sound)
        // Measured before the picture starts, so it never changes size in front of anyone.
        bar = answer?.let { Trailers.bar(it.id) }
        picked = answer
        if (answer != null) found = true
    }
    LaunchedEffect(shown) {
        report.value(shown)
        alpha.animateTo(if (shown) 1f else 0f, tween(fx.crossfadeMs * 2))
    }
    // No player until there is something to play: many titles have no trailer.
    if (!found) return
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
        player.setMediaSource(Trailers.source(p, sound), maxOf(Trailers.LEAD_IN_MS, player.currentPosition))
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
    DisposableEffect(Unit) {
        val listener = object : Player.Listener {
            override fun onRenderedFirstFrame() { shown = true }
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.height > 0) aspect = size.width * size.pixelWidthHeightRatio / size.height
                if (size.height > 0) android.util.Log.i("HarborTV", "trailer ${meta.id}: ${size.width}x${size.height} of $maxHeight, zoom ${barZoom(bar, aspect)}")
            }
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) {
                    player.videoDecoderCounters?.let { android.util.Log.i("HarborTV", "trailer ${meta.id}: ${it.droppedBufferCount} dropped, ${it.renderedOutputBufferCount} shown") }
                    ended = true; shown = false
                }
            }
            override fun onPlayerError(error: PlaybackException) {
                val refusal = refused(error)
                android.util.Log.w("HarborTV", "trailer ${meta.id}: ${error.errorCodeName}${refusal.orEmpty()}")
                shown = false
                if (refusal != null && refusals < Trailers.ASK_AGAIN) refusals++
            }
        }
        player.addListener(listener)
        onDispose {
            player.videoDecoderCounters?.let { android.util.Log.i("HarborTV", "trailer ${meta.id}: ${it.droppedBufferCount} dropped, ${it.renderedOutputBufferCount} shown") }
            player.removeListener(listener); player.clearVideoSurface(); Trailers.fadeAndRelease(player); report.value(false)
        }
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
                v.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> (v.tag as? Pair<*, *>)?.let { (a, b) -> v.cover(a as Float, b as Float?) } }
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
            val shape = aspect to bar
            if (v.tag != shape) { v.tag = shape; v.cover(aspect, bar) }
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
private fun TextureView.cover(videoAspect: Float, bar: Float?) {
    if (videoAspect <= 0f || width == 0 || height == 0) return
    val viewAspect = width.toFloat() / height
    val m = android.graphics.Matrix()
    // Behind the page the trailer is scenery: it is enlarged past the bars in its own picture.
    val z = barZoom(bar, videoAspect)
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
    var playing by remember { mutableStateOf<String?>(null) }
    var refusals by remember { mutableStateOf(0) }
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
    LaunchedEffect(meta.id, refusals) {
        playing?.let { Trailers.forget(it) }
        val picked = if (ids != null) Trailers.withSound(ids, Trailers.bigHeight) else Trailers.resolveWithSound(meta, Trailers.bigHeight)
        if (picked == null) { failed = true; return@LaunchedEffect }
        playing = picked.id
        player.setMediaSource(Trailers.source(picked, withSound = true), player.currentPosition)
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
                val refusal = refused(error)
                android.util.Log.w("HarborTV", "trailer ${meta.id}: ${error.errorCodeName}${refusal.orEmpty()}")
                if (refusal != null && refusals < Trailers.ASK_AGAIN) refusals++ else failed = true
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
