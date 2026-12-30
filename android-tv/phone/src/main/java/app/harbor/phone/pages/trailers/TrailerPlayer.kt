package app.harbor.phone.pages.trailers

import android.content.Intent
import android.content.pm.ActivityInfo
import android.net.Uri
import android.os.SystemClock
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalWay
import app.harbor.phone.look.Question
import app.harbor.phone.look.RoundButton
import app.harbor.phone.look.Says
import app.harbor.phone.look.Working
import app.harbor.phone.pages.LocalMe
import app.harbor.phone.pages.player.activity
import app.harbor.tv.Meta
import app.harbor.tv.Trailers
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The trailer asked for with its button: full screen over the page, with sound. */
object TrailerPlayer {
    internal class Asked(val title: Meta, val child: Boolean)
    internal var asked by mutableStateOf<Asked?>(null)
    val open: Boolean get() = asked != null

    fun press(title: Meta, child: Boolean) {
        if (asked != null) return
        TrailerStage.drop()
        asked = Asked(title, child)
    }

    fun close() {
        asked = null
        TrailerStage.free()
    }

    private val ids = mutableStateMapOf<String, List<String>>()
    private val asking = HashSet<String>()
    private val scope by lazy { CoroutineScope(SupervisorJob() + Dispatchers.Main) }

    /** A title's trailers, for its button and menu: null while it isn't known, which this sees to; empty where there are none. */
    fun known(title: Meta): List<String>? {
        ids[title.id]?.let { return it }
        if (asking.add(title.id)) scope.launch {
            TrailerWork.within { Trailers.idsFor(title) }?.let { ids[title.id] = it }
            asking.remove(title.id)
        }
        return null
    }
}

/** Draws the trailer that was asked for, over everything; put once, above the tabs. */
@OptIn(UnstableApi::class)
@Composable
fun TrailerPlayerLayer() {
    val way = LocalWay.current
    val profile = LocalMe.current?.profile?.syncId
    // One profile's trailer, and what was seen, are never another's.
    LaunchedEffect(profile) { TrailerPlayer.close(); TrailerStage.forget() }
    LaunchedEffect(way.film) { if (way.film != null) TrailerPlayer.close() }
    val asked = TrailerPlayer.asked ?: return
    val context = LocalContext.current
    val player = remember(asked) {
        ExoPlayer.Builder(context.applicationContext).build().apply {
            setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
            setHandleAudioBecomingNoisy(true)
        }
    }
    var shown by remember(asked) { mutableStateOf(false) }
    DisposableEffect(player) { onDispose { player.release() } }
    DisposableEffect(context) {
        val activity = context.activity()
        val turned = activity?.requestedOrientation
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_USER
        onDispose { if (turned != null) activity.requestedOrientation = turned }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { player.pause() }
    BackHandler { TrailerPlayer.close() }

    fun cannot() {
        val id = TrailerPlayer.known(asked.title)?.firstOrNull()
        TrailerPlayer.close()
        // A grown-up may see it where it is kept; a child is never sent there.
        val there = id?.takeUnless { asked.child }?.let { Uri.parse("https://www.youtube.com/watch?v=$it") }
        Says.ask(Question(tr("This trailer can't be played right now."), "", there?.let { tr("Open on YouTube") }, dismiss = tr("OK")) {
            if (there != null) runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, there).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        })
    }

    LaunchedEffect(player) {
        TrailerPlayer.known(asked.title)
        var picked = TrailerWork.within { Trailers.resolveWithSound(asked.title, 1080) } ?: return@LaunchedEffect cannot()
        var again = false
        player.setMediaSource(Trailers.source(picked, withSound = true))
        player.prepare()
        player.play()
        var wait = Patience().anew(SystemClock.elapsedRealtime())
        while (true) {
            val now = SystemClock.elapsedRealtime()
            if (player.playbackState == Player.STATE_ENDED) {
                TrailerStage.saw(asked.title.id)
                return@LaunchedEffect TrailerPlayer.close()
            }
            if (player.isPlaying) shown = true
            val failed = player.playerError != null
            val goes = !failed && wait.goesOn(player.currentPosition, player.playbackState == Player.STATE_READY && !player.playWhenReady, now)
            if (failed || !goes && wait.isOver(now)) {
                // A second address is asked for only where the first never played or broke.
                if (again || !failed && wait.begun) return@LaunchedEffect cannot()
                again = true
                Trailers.forget(picked.id)
                picked = TrailerWork.within { Trailers.resolveWithSound(asked.title, 1080) } ?: return@LaunchedEffect cannot()
                player.setMediaSource(Trailers.source(picked, withSound = true))
                player.prepare()
                player.play()
                wait = wait.anew(SystemClock.elapsedRealtime())
            }
            delay(100)
        }
    }

    Box(Modifier.fillMaxSize().background(Color.Black), Alignment.Center) {
        AndroidView({ PlayerView(it).also { v -> v.player = player; v.setShowNextButton(false); v.setShowPreviousButton(false) } }, Modifier.fillMaxSize(), onRelease = { it.player = null })
        if (!shown) Working(size = 32.dp)
        RoundButton("xmark", tr("Close"), Modifier.align(Alignment.TopStart).safeDrawingPadding().padding(12.dp)) { TrailerPlayer.close() }
    }
}
