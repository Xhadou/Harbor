package app.harbor.phone.pages.trailers

import android.content.Context
import android.content.IntentFilter
import android.os.PowerManager
import android.view.TextureView
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateSetOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import app.harbor.core.base.tr
import app.harbor.core.usage.MobileLimit
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Reach
import app.harbor.phone.look.LocalInFront
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.Says
import app.harbor.phone.look.SymbolSwap
import app.harbor.phone.look.press
import app.harbor.phone.look.spoken
import app.harbor.phone.pages.LocalMe
import app.harbor.phone.usage.UsageDesk
import app.harbor.tv.Meta
import app.harbor.tv.TrailerMode
import app.harbor.tv.Trailers
import app.harbor.tv.barZoom
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** Where a trailer may play: a picture of a page, the title it is of, and which slide of a big picture. */
data class TrailerSpot(val place: String, val title: String, val slide: Int = 0)

/** A player in a picture's place, and what is known of its picture. */
@Stable
class Showing(val player: ExoPlayer) {
    var aspect by mutableFloatStateOf(16f / 9f)
    var zoom by mutableFloatStateOf(1f)
}

/** Looking a trailer up goes on when whoever asked has gone, and is waited for only so long. */
internal object TrailerWork {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    suspend fun <T> within(ms: Long = 8_000, work: suspend () -> T): T? {
        val task = scope.async { runCatching { work() }.getOrNull() }
        return withTimeoutOrNull(ms) { task.await() }
    }
}

/** The one trailer there is at a time, behind a page's picture. */
object TrailerStage {
    /** The spot whose trailer is seen. */
    var showing by mutableStateOf<TrailerSpot?>(null)
    /** The spot whose trailer is on its way: a big picture waits for it before its own time runs. */
    var awaited by mutableStateOf<TrailerSpot?>(null)
    /** How much of it has gone by, 0 to 1. */
    var done by mutableFloatStateOf(0f)
    /** Titles whose trailer was seen to the end. */
    val ended = mutableStateSetOf<String>()
    /** What the sound sign was last pressed to; until then the setting says. */
    var loud by mutableStateOf<Boolean?>(null)
        private set
    /** The players there are: the one that plays, and one that is fading out. */
    internal val players = mutableStateMapOf<TrailerSpot, Showing>()
    /** One that was asked for is open: it alone plays. */
    private var yields = false
    /** Where each stopped, to go on there. */
    private val places = HashMap<String, Long>()
    private val scope by lazy { CoroutineScope(SupervisorJob() + Dispatchers.Main) }

    fun shows(spot: TrailerSpot?): Boolean = spot != null && showing == spot
    /** The title may play again the next time it is in front. */
    fun again(title: String) { ended.remove(title) }
    /** Seen to its end, here or full screen. */
    fun saw(title: String) { ended.add(title); places.remove(title) }
    fun mayStart(spot: TrailerSpot): Boolean = !yields && spot.title !in ended
    fun forgetSound() { loud = null }
    /** Another profile: nothing of the last one's stays. */
    fun forget() { drop(); free(); loud = null; awaited = null; done = 0f; ended.clear(); places.clear() }

    /** Gone at once, and none starts until [free]: the one asked for comes over it, and two never play. */
    fun drop() {
        yields = true
        showing = null
        players.values.toList().forEach { it.player.release() }
        players.clear()
    }

    fun free() { yields = false }

    /** The sign at the picture's edge. */
    fun sound(on: Boolean) {
        loud = on
        val player = showing?.let { players[it] }?.player ?: return
        // Pressed for: heard like a film, and others' sound stops for it.
        player.setAudioAttributes(attributes, on)
        player.volume = if (on) 1f else 0f
    }

    private val attributes by lazy { AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build() }

    /** Runs until the trailer is over or the caller is cancelled: then the picture is back and the player goes. */
    @OptIn(UnstableApi::class)
    internal suspend fun play(context: Context, spot: TrailerSpot, title: Meta, afterMs: Long, usual: () -> Boolean) {
        if (!mayStart(spot)) return
        awaited = spot
        try {
            delay(afterMs)
            for (turn in 0..1) {
                val height = if (Reach.free) 1080 else 720
                val picked = TrailerWork.within { Trailers.resolve(title, height, sound = true) }
                if (picked == null) {
                    // What couldn't be had isn't kept as not there: another time it may be given.
                    TrailerWork.within { Trailers.idsFor(title).forEach { Trailers.forget(it) } }
                    return
                }
                val bar = TrailerWork.within(3_000) { Trailers.bar(picked.id) }
                if (!mayStart(spot)) return
                if (!show(context, spot, picked, bar, usual)) return
                // It led to nothing: once more, with addresses asked for anew.
                Trailers.forget(picked.id)
            }
        } finally {
            if (awaited == spot) awaited = null
            close(spot)
        }
    }

    /** True where the address turned out to lead to nothing. */
    @OptIn(UnstableApi::class)
    private suspend fun show(context: Context, spot: TrailerSpot, picked: Trailers.Picked, bar: Float?, usual: () -> Boolean): Boolean {
        players.remove(spot)?.player?.release()
        val player = ExoPlayer.Builder(context.applicationContext).build()
        val on = Showing(player)
        var rendered = false
        player.addListener(object : Player.Listener {
            override fun onVideoSizeChanged(videoSize: VideoSize) {
                if (videoSize.width == 0 || videoSize.height == 0) return
                on.aspect = videoSize.width * videoSize.pixelWidthHeightRatio / videoSize.height
                on.zoom = barZoom(bar, on.aspect)
            }
            override fun onRenderedFirstFrame() { rendered = true }
        })
        val heard = loud ?: usual()
        player.setAudioAttributes(attributes, loud == true)
        player.volume = if (heard) 1f else 0f
        player.setMediaSource(Trailers.source(picked, withSound = true))
        player.prepare()
        players[spot] = on
        done = 0f

        suspend fun wait(until: () -> Boolean): Boolean {
            repeat(125) {
                if (player.playerError != null) return false
                if (until()) return true
                delay(80)
            }
            return false
        }
        if (!wait { player.playbackState == Player.STATE_READY }) return true
        player.seekTo(places[spot.title] ?: trailerStart(player.duration))
        player.play()
        if (!wait { rendered }) return true
        showing = spot
        awaited = null
        var stuck = 0
        while (players[spot] === on) {
            if (player.playerError != null) return true
            if (player.playbackState == Player.STATE_ENDED) { saw(spot.title); return false }
            val length = player.duration
            places[spot.title] = player.currentPosition
            if (length > 0) done = (player.currentPosition.toFloat() / length).coerceIn(0f, 1f)
            // Its network went: the picture is better than a trailer that stands still.
            stuck = if (player.isPlaying) 0 else stuck + 1
            if (stuck > 20) return false
            delay(250)
        }
        return false
    }

    /** The picture comes back over it; it moves on, silent, while it fades. */
    private fun close(spot: TrailerSpot) {
        val gone = players[spot] ?: return
        if (showing == spot) showing = null
        gone.player.volume = 0f
        scope.launch {
            delay(500)
            if (players[spot] === gone) { players.remove(spot); gone.player.release() }
        }
    }
}

/** The trailer's picture, over the banner's own and under all else. Fills its place. */
@Composable
fun BoxScope.TrailerBehind(spot: TrailerSpot) {
    val on = TrailerStage.players[spot] ?: return
    val seen by animateFloatAsState(if (TrailerStage.shows(spot)) 1f else 0f, tween(700), label = "trailer")
    BoxWithConstraints(Modifier.matchParentSize().clipToBounds().graphicsLayer { alpha = seen }.background(Color.Black).clearAndSetSemantics { }, Alignment.Center) {
        // Covers its place, as the picture under it does.
        val wide = maxOf(maxWidth, maxHeight * on.aspect)
        key(on) {
            AndroidView(
                { TextureView(it).also(on.player::setVideoTextureView) },
                Modifier.requiredSize(wide, wide / on.aspect).graphicsLayer { scaleX = on.zoom; scaleY = on.zoom },
                onRelease = { on.player.clearVideoTextureView(it) },
            )
        }
    }
}

/** That a trailer plays with sound or without, and the way to change it; at a picture's lower end. */
@Composable
fun TrailerSign(spot: TrailerSpot?, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val profile = LocalMe.current?.profile?.syncId
    val on = TrailerStage.loud ?: (TrailerChoice.mode(context, profile) == TrailerMode.Sound)
    AnimatedVisibility(TrailerStage.shows(spot), modifier, fadeIn(), fadeOut()) {
        val label = if (on) tr("Mute trailer") else tr("Unmute trailer")
        Box(Modifier.press(to = 0.92f, role = Role.Button) { TrailerStage.sound(!on) }.size(48.dp).semantics { contentDescription = label }, Alignment.Center) {
            SymbolSwap(if (on) "speaker.wave.2.fill" else "speaker.slash.fill", 22.dp, Color.White.copy(alpha = 0.85f))
        }
    }
}

/** Plays `title`'s trailer in `spot` once the page rested for `afterMs`; `next` is fetched ahead. */
@Composable
fun PlaysTrailer(title: Meta?, spot: TrailerSpot?, afterMs: Long, rests: Boolean, next: Meta? = null) {
    if (spot == null) return
    val context = LocalContext.current
    val me = LocalMe.current?.profile
    val way = LocalWay.current
    val mode = TrailerChoice.mode(context, me?.syncId)
    val life by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    var saver by remember { mutableStateOf(saving(context)) }
    DisposableEffect(context) {
        val heard = object : android.content.BroadcastReceiver() {
            override fun onReceive(c: Context, i: android.content.Intent) { saver = saving(c) }
        }
        ContextCompat.registerReceiver(context, heard, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED), ContextCompat.RECEIVER_NOT_EXPORTED)
        onDispose { context.unregisterReceiver(heard) }
    }
    val leave = TrailerLeave(
        mode = mode, free = Reach.free, online = Reach.on, mobile = TrailerChoice.mobile(context, me?.syncId),
        spent = UsageDesk.get(context).state == MobileLimit.State.over,
        rests = rests && LocalInFront.current && !way.covered && Says.question == null && !TrailerPlayer.open && life.isAtLeast(Lifecycle.State.RESUMED),
        still = LocalReduced.current, spoken = spoken(), saving = saver, calling = calling(context), film = way.film != null, child = me?.kid == true,
    )
    // Looked for ahead of time: it begins as soon as its picture has come to rest.
    LaunchedEffect(title?.id, next?.id, leave.copy(rests = true).given) {
        if (!leave.copy(rests = true).given) return@LaunchedEffect
        for (t in listOfNotNull(title, next)) TrailerWork.within { Trailers.warm(t, if (Reach.free) 1080 else 720) }
    }
    LaunchedEffect(spot, leave.given) {
        if (leave.given && title != null) TrailerStage.play(context, spot, title, afterMs) { mode == TrailerMode.Sound }
    }
}
