package app.harbor.tv

import app.loaf.cat.CoverMoves
import app.loaf.cat.FilmCover
import androidx.compose.runtime.snapshotFlow
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.Subtitles
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import app.harbor.core.usage.labelled
import coil.compose.AsyncImage
import coil.request.ImageRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/*
 * The player, as the Mac's ten-foot player draws it (views/big-picture/player): the picture,
 * and over it chrome that comes up on a key and goes away on its own while the film runs.
 * The chrome is the title's logo and episode, the seek bar with the time left and when it
 * ends, and the transport. Near the end of an episode Up Next counts down to the next one.
 * ExoPlayer decodes; everything drawn over it is Compose.
 */

/** Chrome: up (controls, focus among them), peek (the seek bar alone, after a seek), down. */
private enum class Phase { Up, Peek, Down }

/** The Mac's timings (use-bp-player-chrome.ts). */
private const val IDLE_UP_MS = 4_600L
private const val PEEK_MS = 1_800L
/** A second press sooner than this is the same press. */
private const val DOUBLE_PRESS_MS = 400L
private const val UNDO_LABEL = "Undo skip"
/** Presses on the seek bar gather into one seek this long after the last (bp-player-scrub.tsx). */
private const val COMMIT_MS = 420L
private const val STEP_MS = 10_000L

private val PlayerEdge = 56.dp
/** Where subtitles sit with the chrome away: Media3's own default. */
private const val SUB_FLOOR = androidx.media3.ui.SubtitleView.DEFAULT_BOTTOM_PADDING_FRACTION

/** What the player is doing, read from ExoPlayer. The position is polled; the rest is pushed. */
private class Clock {
    var position by mutableLongStateOf(0L)
    var duration by mutableLongStateOf(0L)
    var buffered by mutableLongStateOf(0L)
    var playing by mutableStateOf(false)
    /** Asked to play, whether or not it has anything to show yet: what the play button answers to. */
    var wanted by mutableStateOf(true)
    var buffering by mutableStateOf(true)
    var ended by mutableStateOf(false)
    var failed by mutableStateOf(false)
    /** The first frame is on screen: the source plays. */
    var started by mutableStateOf(false)
}

/** How far off a jump may land. */
@UnstableApi
private val NEARBY = SeekParameters(2_000_000, 2_000_000)

/**
 * Left and Right on the seek bar, and on the remote while the chrome is away. A held button
 * repeats every few frames, and a seek per repeat stutters the decoder, so presses gather
 * into one seek. Held longer, each press goes further: 10 s, then 30 s after ten presses,
 * then 60 s after twenty-six.
 */
@OptIn(UnstableApi::class)
private class Scrub(private val scope: CoroutineScope, private val player: ExoPlayer) {
    var pending by mutableStateOf<Long?>(null)
        private set
    private var run = 0
    private var commit: Job? = null

    fun nudge(ahead: Boolean) {
        val scale = when { run < 10 -> 1; run < 26 -> 3; else -> 6 }
        run++
        val base = pending ?: player.currentPosition
        val duration = player.duration.takeIf { it > 0 } ?: return
        pending = (base + (if (ahead) STEP_MS else -STEP_MS) * scale).coerceIn(0L, duration - 1_000L)
        commit?.cancel()
        commit = scope.launch { delay(COMMIT_MS); flush() }
    }

    fun flush() {
        commit?.cancel()
        pending?.let {
            // The nearest whole picture close by shows sooner than the exact spot, which is decoded up to first.
            // For these jumps alone: a resume point, a skipped intro and its undo go where they say.
            player.setSeekParameters(NEARBY)
            player.seekTo(it)
            player.setSeekParameters(SeekParameters.EXACT)
        }
        pending = null
        run = 0
    }
}

@OptIn(UnstableApi::class)
@Composable
fun PlayerScreen(model: AppModel, p: Screen.Play) {
    val context = LocalContext.current
    val fx = LocalFx.current
    val scope = rememberCoroutineScope()
    val startMs = remember {
        p.startMs ?: model.placeIn(p)
    }
    // Another source of the same video keeps the addon subtitle in use, in its first prepare.
    val seeded = remember { model.trackPrefs.textSub?.takeIf { model.trackPrefs.textVideo == p.videoId } }
    val subDelay = remember { SubtitleDelay() }
    // Its own audio session, so the sound options have one to attach to from the start.
    val session = remember { (context.getSystemService(android.content.Context.AUDIO_SERVICE) as android.media.AudioManager).generateAudioSessionId() }
    val label = remember { playLabel(p, model.streams?.firstOrNull { it.url == p.url }, model.active?.syncId) }
    val player = remember {
        val http = OkHttpDataSource.Factory(Net.client.labelled(label))
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15_000, 30_000, 1_000, 3_000)
            .setTargetBufferBytes(24 * 1024 * 1024)
            .build()
        ExoPlayer.Builder(context, playerRenderers(context, subDelay))
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .setLoadControl(load)
            .build().apply {
                val item = MediaItem.Builder().setUri(p.url)
                    .setSubtitleConfigurations(listOfNotNull(seeded?.let(TrackPicker::config))).build()
                // A tracker's place is a share of a length that is only known now.
                model.guessedPlace(p)?.let { guess -> addListener(GuessedStart(this) { guess }) }
                setMediaItem(item, startMs)
                setAudioSessionId(session)
                setPlaybackSpeed(model.speedFor(p.id))
                prepare()
                playWhenReady = true
            }
    }
    val clock = remember { Clock() }
    val scrub = remember { Scrub(scope, player) }
    val picker = remember {
        val show = model.showTracks(p.id)
        val anime = isAnime(p.id, model.meta?.takeIf { it.id == p.id || it.imdb_id == p.id }?.genres.orEmpty())
        val defaults = model.trackDefaults()
        val plan = trackPlan(defaults, show, anime)
        android.util.Log.i("HarborTV", "tracks: audio ${plan.audio}, subtitles ${if (plan.textOff) "off" else plan.text.toString()}; " +
            "${if (defaults.fromMac) "the Mac's languages" else "this TV's language"}${if (show != null) ", chosen for the show" else ""}")
        TrackPicker(
            player, model.trackPrefs, p.videoId,
            plan = plan,
            addonsFirst = show?.text != null && show.text != OFF_KEY,
            remember = { change -> model.rememberTracks(p.id, change) },
        ).also { pk -> seeded?.let(pk::seed) }
    }
    var panelOpen by remember { mutableStateOf(false) }
    val panelFocus = remember { FocusRequester() }
    var sleepNotice by remember { mutableStateOf<String?>(null) }
    // The Options tab's choices, put on the player as they change.
    var speed by remember { mutableStateOf(player.playbackParameters.speed) }
    var fit by remember { mutableStateOf(model.fit()) }
    var sound by remember { mutableStateOf(model.soundProfile()) }
    var even by remember { mutableStateOf(model.evenLoudness()) }
    val effects = remember { SoundEffects(session) }
    LaunchedEffect(sound, even) { effects.apply(sound, even) }
    DisposableEffect(Unit) {
        onDispose {
            effects.release()
            // Leaving the player ends the timer; the next episode or another source keeps it.
            if (model.screen !is Screen.Play) model.sleepTimer.mode = SleepTimer.Off
        }
    }
    // The sleep timer's minutes, as the Options tab shows them.
    var sleepNow by remember { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(sleepNotice) { if (sleepNotice != null) { delay(4_000); sleepNotice = null } }
    // The addons' subtitles, and any the stream came with, looked up once as playback starts.
    var addonSubs by remember { mutableStateOf<List<AddonSubtitle>?>(null) }
    LaunchedEffect(Unit) {
        val carried = model.streams?.firstOrNull { it.url == p.url }?.subtitles.orEmpty()
        addonSubs = (carried + model.subtitlesFor(p.type, p.videoId)).distinctBy { it.url }
    }
    // The show's last choice, else the profile's languages, put on this playback.
    LaunchedEffect(picker.tracks, addonSubs) { picker.carry(addonSubs) }

    // The series' episodes in order, and where this one sits among them.
    val episodes = remember(model.meta) {
        model.meta?.takeIf { it.type != "movie" }?.videos.orEmpty().filter { it.season > 0 }
            .sortedWith(compareBy({ it.season }, { it.episode }))
    }
    val at = episodes.indexOfFirst { it.id == p.videoId }
    val current = episodes.getOrNull(at)
    val next = if (at >= 0) episodes.getOrNull(at + 1) else null
    val prev = if (at > 0) episodes.getOrNull(at - 1) else null

    var phase by remember { mutableStateOf(Phase.Up) }
    val lastKey = remember { longArrayOf(System.currentTimeMillis()) }
    var keptWatching by remember { mutableStateOf(false) }
    // Are you still watching?: up instead of the next episode after a few in a row untouched.
    var asking by remember { mutableStateOf(false) }
    // The Up Next countdown has started the next episode (or stopped for the question or the
    // sleep timer): once per playback, whether or not the source switches under it.
    val startedNext = remember(p) { booleanArrayOf(false) }
    val rootFocus = remember { FocusRequester() }
    val playFocus = remember { FocusRequester() }
    val keepFocus = remember { FocusRequester() }

    fun wake() { phase = Phase.Up; lastKey[0] = System.currentTimeMillis() }
    // By what was asked for, not by what is running: a press while it buffers pauses it too.
    fun toggle() { if (player.playWhenReady && !clock.ended) player.pause() else { if (clock.ended) player.seekTo(0); player.play() } }
    fun playNext() { next?.let { model.playEpisode(p, it) } }
    // Off, the Up Next card still offers the episode but nothing starts by itself (the Mac's autoPlayNextEpisode).
    val autoPlay = remember { model.autoPlayNext() }
    // The share of it that counts as watched, where the profile chose one.
    val point = remember { model.watchedPoint(p.id) }
    val anime = remember { AnimeWatch(point) { ready -> model.animeProgress(p, ready) } }
    val places = remember { model.placeKeeper(p) }
    // Going on from the credits, or running out, sees the episode off: a point past where the
    // credits start would otherwise never be reached.
    val seenOff = remember { booleanArrayOf(false) }
    fun moveOn() { seenOff[0] = true; playNext() }
    fun reached(): Long {
        val over = player.playbackState == Player.STATE_ENDED || (seenOff[0] && model.episodeFailed == null)
        return if (point != null && over && player.duration > 0) player.duration else player.currentPosition
    }

    DisposableEffect(Unit) {
        val save = {
            model.saveProgress(p, reached(), player.duration.coerceAtLeast(0))
            anime.at(reached(), player.duration.coerceAtLeast(0))
        }
        val scrobbler = Scrobbler(point) { action, progress -> model.scrobble(p, action, progress) }
        fun place(tell: PlaceKeeper.(Long, Long) -> Unit) { places?.tell(player.currentPosition, player.duration.coerceAtLeast(0)) }
        val listener = object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                clock.playing = isPlaying
                val dur = player.duration.coerceAtLeast(0)
                if (isPlaying) scrobbler.playing(player.currentPosition, dur)
                else if (player.playbackState != Player.STATE_ENDED) scrobbler.paused(player.currentPosition, dur)
                place { pos, d -> if (isPlaying) playing(pos, d) else paused(pos, d) }
                if (!isPlaying) save()
            }
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) { clock.wanted = playWhenReady }
            override fun onPlaybackStateChanged(state: Int) {
                clock.buffering = state == Player.STATE_BUFFERING || state == Player.STATE_IDLE
                clock.ended = state == Player.STATE_ENDED
                if (player.duration > 0) clock.duration = player.duration
                if (state == Player.STATE_ENDED) {
                    scrobbler.finished(player.duration.coerceAtLeast(0), player.duration.coerceAtLeast(0))
                    // Up Next's countdown already saw this episode off: the sleep timer and the question counted it then.
                    if (startedNext[0]) { if (model.episodeLoading == null) wake(); return }
                    // The natural end: on to the next episode, unless asked to stay or the sleep timer ends here.
                    val sleep = model.sleepTimer.episodeEnded()
                    if (sleep) sleepNotice = "Stopped by the sleep timer"
                    if (!sleep && autoPlay && next != null && !keptWatching && player.duration >= STUB_MAX_MS) {
                        if (model.mayPlayOn()) playNext() else asking = true
                    } else wake()
                }
            }
            override fun onTracksChanged(tracks: Tracks) { picker.onTracks(tracks) }
            override fun onRenderedFirstFrame() { clock.started = true; model.rememberSource(p) }
            override fun onPlayerError(error: PlaybackException) {
                android.util.Log.w("HarborTV", "playback failed: ${error.errorCodeName}")
                // The next source of the same video, by rank, before giving up.
                if (model.fallBack(p, player.currentPosition)) return
                model.fallbackNotice = null
                clock.failed = true
                wake()
            }
        }
        player.addListener(listener)
        onDispose { scrub.flush(); save(); scrobbler.finished(reached(), player.duration.coerceAtLeast(0)); places?.finished(reached(), player.duration.coerceAtLeast(0)); player.removeListener(listener); player.release() }
    }
    // The sleep timer's countdown: when it runs out, a pause with the controls up, as a press would.
    // Ticks only while a time is set: otherwise the player composed every second for nothing.
    val timed = model.sleepTimer.mode is SleepTimer.Minutes
    LaunchedEffect(timed) {
        while (timed) {
            delay(1_000)
            sleepNow = System.currentTimeMillis()
            if (model.sleepTimer.due(sleepNow) && player.isPlaying) { player.pause(); sleepNotice = "Paused by the sleep timer"; wake() }
        }
    }
    CountPlayed(player, p.url, label)
    // A source that shows no picture in 30 s is as good as dead (a stalled torrent, a slow
    // debrid link): the next one, if there is one; otherwise it keeps waiting.
    LaunchedEffect(Unit) {
        delay(30_000)
        if (!clock.started && !clock.failed) model.fallBack(p, player.currentPosition)
    }
    // "Trying the next one" stays until the new source shows, and a moment after.
    LaunchedEffect(clock.started) {
        if (clock.started && model.fallbackNotice != null) { delay(2_500); model.fallbackNotice = null }
    }
    // The clock, four times a second; only what reads it redraws.
    LaunchedEffect(Unit) {
        while (true) {
            clock.position = player.currentPosition
            clock.buffered = player.bufferedPosition
            if (player.duration > 0) clock.duration = player.duration
            if (player.isPlaying) places?.playing(player.currentPosition, player.duration.coerceAtLeast(0))
            delay(250)
        }
    }
    // A killed app or a power cut keeps at most the last minute: pause and close save as well.
    LaunchedEffect(Unit) {
        while (true) {
            delay(60_000)
            if (player.isPlaying) model.saveProgress(p, player.currentPosition, player.duration.coerceAtLeast(0))
            if (player.isPlaying) anime.at(player.currentPosition, player.duration.coerceAtLeast(0))
        }
    }
    // The chrome goes away on its own only while the film runs: a paused film is a title card.
    LaunchedEffect(Unit) {
        while (true) {
            delay(200)
            val idle = System.currentTimeMillis() - lastKey[0]
            when (phase) {
                Phase.Up -> if (clock.playing && scrub.pending == null && !panelOpen && idle > IDLE_UP_MS) phase = Phase.Down
                Phase.Peek -> if (scrub.pending == null && idle > PEEK_MS) phase = Phase.Down
                Phase.Down -> {}
            }
        }
    }

    // Intros, recaps and credits (the Mac's skip-pill.tsx), looked up once the length is known and
    // taken up as each source answers.
    val skipSettings = remember { model.skipSettings() }
    var segments by remember { mutableStateOf(emptyList<SkipSegment>()) }
    // What was offered or skipped keeps its times: a better answer that comes later moves only what is still ahead.
    val met = remember { mutableListOf<SkipSegment>() }
    val lengthKnown = clock.duration > 0
    LaunchedEffect(lengthKnown) {
        if (lengthKnown) SkipTimes.fetch(p.id, p.videoId, clock.duration, model.introDbKey(), p.url).collect { segments = keeping(met, it) }
    }

    // Up Next (skip-pill-container.tsx): with the credits as they start, else the lead before the
    // end (the profile's nextEpisodeLeadSec; by default 4% of the episode, 15 to 45 s).
    val leadSetting = remember { model.nextEpisodeLeadSec() }
    val plan by remember(next) {
        derivedStateOf { upNextPlan(segments, clock.duration, nextEpisodeLeadMs(leadSetting, clock.duration), next != null, autoPlay, skipSettings.autoOutro) }
    }
    val upNext by remember(next) { derivedStateOf { plan?.let { upNextDue(it, clock.position, clock.duration) } == true && !keptWatching && !clock.ended && !asking } }
    LaunchedEffect(upNext) { if (upNext && !panelOpen) runCatching { keepFocus.requestFocus() } }
    // The card's countdown runs out: the next episode, once in this playback, behind the same
    // question and sleep timer as the episode's end, which then leaves it alone.
    val countedOut by remember(next) { derivedStateOf { upNext && plan?.let { upNextLeftMs(it, clock.position, clock.duration) } == 0L } }
    LaunchedEffect(countedOut) {
        if (!countedOut || startedNext[0]) return@LaunchedEffect
        startedNext[0] = true
        when {
            model.sleepTimer.episodeEnded() -> { player.pause(); keptWatching = true; sleepNotice = "Stopped by the sleep timer"; wake() }
            model.mayPlayOn() -> moveOn()
            else -> { player.pause(); keptWatching = true; asking = true }
        }
    }

    val segment by remember { derivedStateOf { activeSegment(segments, clock.position)?.takeIf { worthSkipping(it, clock.position, offered = it == met.lastOrNull()) } } }
    LaunchedEffect(segment) { segment?.let { met.remove(it); met += it } }
    var dismissed by remember { mutableStateOf<SkipSegment?>(null) }
    val autoSkipped = remember { SkippedSegments() }
    var skippedNotice by remember { mutableStateOf<String?>(null) }
    // When the button came up, for the Mac's "hide after" setting.
    var shownSince by remember { mutableStateOf(0L) }
    LaunchedEffect(segment) { shownSince = System.currentTimeMillis() }
    var pastHide by remember { mutableStateOf(false) }
    LaunchedEffect(segment, skipSettings.hideAfterSec) {
        pastHide = false
        if (segment != null && skipSettings.hideAfterSec > 0) { delay(skipSettings.hideAfterSec * 1000L); pastHide = true }
    }
    val skipFocus = remember { FocusRequester() }
    // "Undo skip", in the button's place for a few seconds after a skip.
    var undo by remember { mutableStateOf<SkipUndo?>(null) }
    val undoSince = remember { longArrayOf(0L) }
    fun skip(s: SkipSegment) {
        if (skipsToNext(s, clock.duration, next != null)) { moveOn(); return }
        undo = undoAfter(s, player.currentPosition, undo)
        undoSince[0] = System.currentTimeMillis()
        player.seekTo(s.endMs); clock.position = s.endMs
    }
    fun undoSkip() {
        // The second press of a double press on Skip isn't one on the undo that took its place.
        if (System.currentTimeMillis() - undoSince[0] < DOUBLE_PRESS_MS) return
        val u = undo ?: return
        u.segments.forEach(autoSkipped::undo)
        undo = null
        skippedNotice = null
        player.seekTo(u.backToMs); clock.position = u.backToMs
        if (clock.ended) player.play()
    }
    LaunchedEffect(undo) { if (undo != null) { delay(UNDO_SKIP_MS); undo = null } }
    // Seeking somewhere else is the viewer's own move: there is nothing left to take back.
    LaunchedEffect(scrub.pending != null) { if (scrub.pending != null) undo = null }
    val undoShown = undo != null && !panelOpen && !upNext && !asking
    // Credits with a card are the card's: after Keep watching no pill offers them again.
    val skipShown = !undoShown && segment.let { s ->
        s != null && s != dismissed && skipButtonWanted(s, skipSettings, autoSkipped) && !cardStandsFor(s, plan) &&
            !pastHide && !panelOpen && !upNext && !clock.ended && !asking
    }
    // Auto-skip once per segment in a playback, as the Mac's settings ask; seeking back into it
    // plays it, with the button. Credits with a card aren't jumped: its short countdown is their skip.
    LaunchedEffect(segment) {
        val s = segment ?: return@LaunchedEffect
        if (autoSkips(s, skipSettings, plan) && autoSkipped.first(s)) {
            // Skipping the credits starts the next episode: that too waits on the question.
            if (skipsToNext(s, clock.duration, next != null) && !model.mayPlayOn()) { player.pause(); keptWatching = true; asking = true; return@LaunchedEffect }
            skip(s)
            skippedNotice = when (s.kind) { SkipKind.Intro -> "Skipped the intro"; SkipKind.Recap -> "Skipped the recap"; SkipKind.Outro -> "Skipped the credits" }
        }
    }
    // The skip itself changes the segment, which ends the effect above: the notice times out on its own.
    LaunchedEffect(skippedNotice) {
        if (skippedNotice != null) { delay(2_000); skippedNotice = null }
    }
    // The button takes focus as it comes, so OK skips; with the controls up, play keeps it.
    var skipFocused by remember { mutableStateOf(false) }
    val pillShown = skipShown || undoShown
    val skipShownNow by rememberUpdatedState(pillShown)
    suspend fun focusSkip() {
        // The pill attaches a frame or two after it is asked for.
        repeat(10) { if (skipFocused) return; runCatching { skipFocus.requestFocus() }; withFrameNanos { } }
    }
    LaunchedEffect(pillShown) {
        if (pillShown && phase != Phase.Up) focusSkip()
        else if (!pillShown && skipFocused) runCatching { (if (phase == Phase.Up) playFocus else rootFocus).requestFocus() }
    }
    // Up puts focus on play/pause; away, the skip pill holds it while it shows, else the screen
    // itself, so no hidden button takes a key.
    LaunchedEffect(phase) {
        when {
            phase == Phase.Up -> runCatching { playFocus.requestFocus() }
            skipShownNow -> focusSkip()
            else -> runCatching { rootFocus.requestFocus() }
        }
    }
    // Closing the panel puts focus back on its button.
    val panelWasOpen = remember { booleanArrayOf(false) }
    LaunchedEffect(panelOpen) {
        if (panelOpen) panelWasOpen[0] = true
        else if (panelWasOpen[0]) { panelWasOpen[0] = false; wake(); runCatching { panelFocus.requestFocus() } }
    }
    // The Source list: what the title page found for this video, or found now.
    LaunchedEffect(panelOpen) { if (panelOpen && model.streamsFor != p.videoId) model.loadStreams(p.type, p.videoId) }

    // Back: Up Next first (keep watching), then the chrome, then out of the player (the app's handler).
    // Taken as a key, not with a BackHandler: Compose turns an unconsumed Back into a focus Exit, which
    // moved focus from a control up to the focusable root and swallowed the press. The release of a
    // press handled here is swallowed too, or it would reach the app's handler and close the player.
    val backTaken = remember { booleanArrayOf(false) }
    fun back(): Boolean = when {
        // Back from the question leaves the player, as its second button does.
        asking -> { asking = false; false }
        panelOpen -> { panelOpen = false; true }
        undoShown && phase == Phase.Down -> { undo = null; true }
        skipShown && phase == Phase.Down -> { dismissed = segment; true }
        upNext -> { keptWatching = true; runCatching { rootFocus.requestFocus() }; true }
        phase != Phase.Down -> { scrub.flush(); phase = Phase.Down; true }
        else -> false
    }

    fun media(e: KeyEvent): Boolean {
        when (e.key) {
            Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { toggle(); wake() }
            Key.MediaFastForward -> { scrub.nudge(true); if (phase == Phase.Down) phase = Phase.Peek }
            Key.MediaRewind -> { scrub.nudge(false); if (phase == Phase.Down) phase = Phase.Peek }
            Key.MediaNext -> playNext()
            else -> return false
        }
        return true
    }

    var rootHeight by remember { mutableStateOf(0f) }
    var playerView by remember { mutableStateOf<PlayerView?>(null) }
    Box(
        Modifier.fillMaxSize().background(Color.Black)
            .onSizeChanged { rootHeight = it.height.toFloat() }
            .onPreviewKeyEvent { e ->
                lastKey[0] = System.currentTimeMillis()
                if (e.key == Key.Back) {
                    if (e.type == KeyEventType.KeyDown) { if (e.nativeKeyEvent.repeatCount == 0) backTaken[0] = back(); return@onPreviewKeyEvent backTaken[0] }
                    return@onPreviewKeyEvent backTaken[0].also { backTaken[0] = false }
                }
                e.type == KeyEventType.KeyDown && media(e)
            }
            .focusRequester(rootFocus)
            // What no control took: with the chrome away, the remote's keys land here.
            .onKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onKeyEvent (phase != Phase.Up && e.key in Arrows) || e.key in Selects
                when {
                    // With the chrome up, arrows are left alone: Compose moves focus among the
                    // controls only for a key no handler consumed.
                    phase == Phase.Up && e.key in Arrows -> false
                    e.key == Key.DirectionUp || e.key == Key.DirectionDown -> { wake(); true }
                    e.key == Key.DirectionLeft || e.key == Key.DirectionRight -> {
                        scrub.nudge(e.key == Key.DirectionRight); phase = Phase.Peek; true
                    }
                    e.key in Selects -> { toggle(); wake(); true }
                    else -> false
                }
            }
            .focusable(),
    ) {
        val fitNow = rememberUpdatedState(fit)
        LaunchedEffect(fit, playerView) {
            playerView?.let { v -> v.findViewById<android.view.View>(androidx.media3.ui.R.id.exo_content_frame)?.let { applyFit(v, it, fit, player.videoSize) } }
        }
        AndroidView(
            modifier = Modifier.fillMaxSize().focusProperties { canFocus = false },
            factory = { ctx ->
                PlayerView(ctx).also { playerView = it }.apply {
                    this.player = player
                    useController = false
                    isFocusable = false
                    keepScreenOn = true
                    setShutterBackgroundColor(android.graphics.Color.BLACK)
                    // Every fit is a scale of the fitted frame: put again whenever it is laid out anew.
                    val screen = this
                    findViewById<android.view.View>(androidx.media3.ui.R.id.exo_content_frame)?.addOnLayoutChangeListener { frame, _, _, _, _, _, _, _, _ ->
                        applyFit(screen, frame, fitNow.value, player.videoSize)
                    }
                }
            },
        )

        // The cat holds the screen until there is a picture to show, and opens into it.
        val art = remember(current?.id) { listOfNotNull(current?.thumbnail, model.metaFor(p.id)?.background, backdropOf(p.id), Stage.image?.takeUnless { it.startsWith(AMBIENT) }).distinct() }
        var opening by remember { mutableStateOf(!clock.started) }
        FilmCover(
            waits = !clock.started, art = art, load = { farPicture(context, it) }, moves = CoverMoves(rate = if (fx.introWall) 60 else 30),
            stuck = clock.failed, widest = 460.dp,
            // The controls stay their full time from when they are seen.
            there = { opening = it; if (!it) lastKey[0] = System.currentTimeMillis() },
        ) {
            Text("Loafing…", Modifier.align(Alignment.TopCenter).padding(top = 24.dp).graphicsLayer { alpha = if (clock.failed) 0f else 0.85f }, style = H.label.copy(fontSize = 18.sp_()))
            if (!clock.failed) Identity(model, p, current, Modifier.align(Alignment.BottomStart).padding(start = PlayerEdge, bottom = 48.dp))
        }

        Spinner(visible = clock.started && clock.buffering && !clock.failed && model.episodeLoading == null)

        // Until the page is gone it is alone; the controls are there, unseen, and come up over the film.
        val shown = phase != Phase.Down && (!opening || clock.failed)
        // Read while drawing: read here, every frame of a fade or slide composed the whole player.
        val alpha = animateFloatAsState(
            if (shown) 1f else 0f,
            tween(if (shown) fx.fadeInMs + 120 else fx.fadeOutMs + 160),
            label = "chrome",
        )
        val chromeThere by remember { derivedStateOf { alpha.value > 0f } }
        var chromeHeight by remember { mutableStateOf(0) }
        var barTop by remember { mutableStateOf(0f) }
        // Subtitles rise above the chrome while it shows, and settle back as it goes (the band's
        // empty top, where the gradient starts, doesn't count).
        val band = with(LocalDensity.current) { 96.dp.toPx() }
        val lifted = if (shown && rootHeight > 0f) ((chromeHeight - band) / rootHeight).coerceIn(SUB_FLOOR, 0.6f) else SUB_FLOOR
        val subLift = animateFloatAsState(lifted, tween(if (shown) fx.fadeInMs + 120 else fx.fadeOutMs + 160), label = "subLift")
        LaunchedEffect(playerView) { snapshotFlow { subLift.value }.collect { playerView?.subtitleView?.setBottomPaddingFraction(it) } }
        // The panel covers the right half: subtitles move into the left half with it, so none
        // runs underneath (the subtitle view lays its lines out inside its padding).
        val subRight = animateFloatAsState(
            if (panelOpen) PANEL_WIDTH else 0f,
            tween(if (panelOpen) fx.fadeInMs + 120 else fx.fadeOutMs + 120), label = "subRight",
        )
        // The lines are laid out once in the half they end in (padding) and slid there (translation),
        // not laid out again on every frame of the slide.
        LaunchedEffect(panelOpen, playerView) {
            snapshotFlow { subRight.value }.collect { slid ->
                playerView?.subtitleView?.let {
                    val pad = if (panelOpen || slid > 0f) PANEL_WIDTH else 0f
                    val right = (it.width * pad).toInt()
                    if (it.paddingRight != right) it.setPadding(0, 0, right, 0)
                    it.translationX = (pad - slid) * it.width / 2f
                }
            }
        }
        val subSize = model.tvSettings.subSize
        // A styled file's own sizes stand at Medium, as before; another size is asked for, so it wins.
        LaunchedEffect(subSize, playerView) {
            playerView?.subtitleView?.apply { setApplyEmbeddedFontSizes(subSize == SubSize.Medium); setFractionalTextSize(subSize.fraction) }
        }
        val subBackground = model.tvSettings.subBackground
        LaunchedEffect(subBackground, playerView) {
            playerView?.subtitleView?.apply {
                when (subBackground) {
                    SubBackground.Standard -> setUserDefaultStyle()
                    SubBackground.Box -> setStyle(subtitleStyle(0xB3000000.toInt(), androidx.media3.ui.CaptionStyleCompat.EDGE_TYPE_NONE))
                    SubBackground.None -> setStyle(subtitleStyle(android.graphics.Color.TRANSPARENT, androidx.media3.ui.CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW))
                }
            }
        }
        if (phase != Phase.Down || chromeThere) {
            Chrome(
                model, p, current, clock, scrub, up = phase == Phase.Up,
                prev = prev, next = next,
                playFocus = playFocus,
                onToggle = { toggle(); wake() },
                onPrev = { prev?.let { model.playEpisode(p, it) } },
                onNext = ::playNext,
                panelFocus = panelFocus,
                onPanel = { panelOpen = true },
                onBarTop = { barTop = it },
                modifier = Modifier.align(Alignment.BottomStart)
                    .onSizeChanged { chromeHeight = it.height }
                    .graphicsLayer { this.alpha = alpha.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
            )
        }

        // The card rises with the chrome so the two never overlap, but stops at the top safe margin:
        // the full chrome is taller than the room above the card. The identity sits left, the card right.
        var cardHeight by remember { mutableStateOf(0) }
        val room = with(LocalDensity.current) { (rootHeight - cardHeight - 40.dp.toPx() - 27.dp.toPx()).coerceAtLeast(0f) }
        val lift = animateFloatAsState(if (shown) chromeHeight.toFloat().coerceAtMost(room) else 0f, tween(fx.fadeInMs + 120), label = "upNextLift")
        if (next != null) UpNext(
            next, model.meta, clock, visible = upNext, plan = plan,
            loading = model.episodeLoading == next.id,
            keepFocus = keepFocus,
            onPlay = ::moveOn,
            onKeep = { keptWatching = true; runCatching { rootFocus.requestFocus() } },
            modifier = Modifier.align(Alignment.BottomEnd).padding(end = PlayerEdge, bottom = 40.dp)
                .onSizeChanged { cardHeight = it.height }
                .graphicsLayer { translationY = -lift.value },
        )

        // With the controls up the pill sits just above the seek bar, beside the title, as on Netflix's TV app.
        val pillRise = with(LocalDensity.current) { (rootHeight - barTop - 40.dp.toPx() + 20.dp.toPx()).coerceAtLeast(0f) }
        val skipLift = animateFloatAsState(if (shown && barTop > 0f) pillRise else 0f, tween(if (shown) fx.fadeInMs + 120 else fx.fadeOutMs + 160), label = "skipLift")
        SkipPill(
            label = if (undoShown) UNDO_LABEL else segment?.kind?.label,
            icon = if (undoShown) Icons.AutoMirrored.Filled.Undo else Icons.Filled.FastForward,
            visible = pillShown,
            focus = skipFocus,
            onFocused = { skipFocused = it },
            onPress = { if (undoShown) undoSkip() else segment?.let(::skip) },
            modifier = Modifier.align(Alignment.BottomEnd).padding(end = PlayerEdge, bottom = 40.dp)
                .graphicsLayer { translationY = -skipLift.value },
        )

        PlayerPanel(
            visible = panelOpen, picker = picker, addonSubs = addonSubs, delay = subDelay,
            streams = model.streams.takeIf { model.streamsFor == p.videoId },
            playing = p,
            onSource = { s -> model.switchSource(p, s, player.currentPosition) },
            onClose = { panelOpen = false },
            options = listOf(
                OptionLine("speed", "Speed", speedLabel(speed), "Kept for this show") {
                    speed = SPEEDS[(SPEEDS.indexOf(speed).takeIf { it >= 0 }?.plus(1) ?: SPEEDS.indexOf(1f)) % SPEEDS.size]
                    player.setPlaybackSpeed(speed); model.setSpeedFor(p.id, speed)
                },
                OptionLine("fit", "Picture", fit.label, "How the picture fills the screen") {
                    fit = Fit.entries[(fit.ordinal + 1) % Fit.entries.size]; model.setFit(fit)
                },
                OptionLine("sound", "Sound", sound.label, "On this TV, not through a receiver passed the sound as is") {
                    sound = SoundProfile.entries[(sound.ordinal + 1) % SoundProfile.entries.size]; model.setSoundProfile(sound)
                },
                OptionLine("even", "Even loudness", if (even) "On" else "Off", "Quiet voices up, loud moments down") {
                    even = !even; model.setEvenLoudness(even)
                },
                OptionLine("sleep", "Sleep timer", model.sleepTimer.mode.label, model.sleepTimer.detail(sleepNow)) {
                    // The clock stood still while no timer was set.
                    sleepNow = System.currentTimeMillis()
                    model.sleepTimer.next(episodic = p.type != "movie", now = sleepNow)
                },
            ),
        )

        StillWatching(
            visible = asking, show = model.meta?.name, next = next,
            onContinue = { asking = false; keptWatching = false; moveOn() },
            onDone = { asking = false; model.back() },
        )

        Notice(
            when {
                model.episodeFailed != null -> "No source found for the next episode. Back shows its sources."
                clock.failed -> "This source can't be played here. Back to choose another."
                model.fallbackNotice != null -> model.fallbackNotice
                model.episodeLoading != null && !upNext -> "Finding a source…"
                sleepNotice != null -> sleepNotice
                skippedNotice != null -> skippedNotice
                else -> null
            },
        )
    }
}

/**
 * Are you still watching?: after a few episodes have played on with no press of the remote, the
 * next waits behind a calm question over the darkened picture. Continuing plays it; the other
 * button, or Back, goes back to browsing. The darkening is one flat colour, cheap on any TV.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun StillWatching(visible: Boolean, show: String?, next: Video?, onContinue: () -> Unit, onDone: () -> Unit) {
    val fx = LocalFx.current
    val focus = remember { FocusRequester() }
    var held by remember { mutableStateOf(false) }
    // As the episode ends the player's own root may take the focus back: asked again until it lands.
    LaunchedEffect(visible) {
        if (!visible) return@LaunchedEffect
        delay(fx.fadeInMs.toLong())
        repeat(20) { if (held) return@LaunchedEffect; runCatching { focus.requestFocus() }; delay(60) }
    }
    AnimatedVisibility(visible, enter = fadeIn(tween(fx.fadeInMs + 240)), exit = fadeOut(tween(fx.fadeOutMs + 120))) {
        Box(Modifier.fillMaxSize().background(Color(0xD9000000)), contentAlignment = Alignment.CenterStart) {
            Column(Modifier.padding(start = PlayerEdge, end = PlayerEdge).widthIn(max = 620.dp)) {
                show?.let { Eyebrow(it); Spacer(Modifier.height(14.dp)) }
                Text("Are you still watching?", style = H.display.copy(fontSize = 40.sp_()))
                next?.let { v ->
                    Spacer(Modifier.height(12.dp))
                    val name = (v.name ?: v.title)?.takeIf { it.isNotBlank() && !Regex("(?i)episode \\d+").matches(it.trim()) }
                    Text(
                        listOfNotNull("Next: S${v.season} · E${v.episode}", name).joinToString("  ·  "),
                        style = H.body.copy(color = H.text.copy(alpha = 0.72f)), maxLines = 1,
                    )
                }
                Spacer(Modifier.height(30.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    PillButton("Continue watching", Icons.Filled.PlayArrow, primary = true, Modifier.focusRequester(focus).onFocusChanged { held = it.isFocused }, onContinue)
                    PillButton("Back to browsing", null, primary = false, Modifier, onDone)
                }
            }
        }
    }
}

private val Arrows = setOf(Key.DirectionUp, Key.DirectionDown, Key.DirectionLeft, Key.DirectionRight)
private val Selects = setOf(Key.DirectionCenter, Key.Enter, Key.NumPadEnter)

/**
 * The chrome along the foot of the picture, over a dark band that fades up into it: the
 * title, the seek bar and times, and the transport. In peek only the seek bar shows.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Chrome(
    model: AppModel, p: Screen.Play, current: Video?, clock: Clock, scrub: Scrub, up: Boolean,
    prev: Video?, next: Video?, playFocus: FocusRequester, panelFocus: FocusRequester,
    onToggle: () -> Unit, onPrev: () -> Unit, onNext: () -> Unit, onPanel: () -> Unit,
    onBarTop: (Float) -> Unit, modifier: Modifier,
) {
    val fx = LocalFx.current
    Box(modifier.fillMaxWidth()) {
        // A band, never the whole screen: Lite's GPU affords a gradient this size.
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to Color.Transparent, 0.35f to Color(0x99000000), 1f to Color(0xE6000000))))
        Column(Modifier.fillMaxWidth().padding(top = 96.dp, bottom = 52.dp)) {
            AnimatedVisibility(up, enter = fadeIn(tween(fx.fadeInMs + 80)), exit = fadeOut(tween(fx.fadeOutMs + 80))) {
                Identity(model, p, current, Modifier.padding(start = PlayerEdge, end = PlayerEdge, bottom = 18.dp))
            }
            SeekBar(clock, scrub, up, Modifier.padding(horizontal = PlayerEdge).onGloballyPositioned { onBarTop(it.positionInRoot().y) }, onToggle)
            AnimatedVisibility(up, enter = fadeIn(tween(fx.fadeInMs + 80)), exit = fadeOut(tween(fx.fadeOutMs + 80))) {
                Row(
                    Modifier.padding(start = PlayerEdge, end = PlayerEdge, top = 18.dp),
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    val series = prev != null || next != null
                    if (series) Round(Icons.Filled.SkipPrevious, "Previous episode", enabled = prev != null, onClick = onPrev)
                    Round(Icons.Filled.Replay10, "Back 10 seconds") { scrub.nudge(false) }
                    // What a press would do: still Pause while a running film waits on its buffer.
                    val running = clock.wanted && !clock.ended
                    Round(if (running) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (running) "Pause" else "Play", primary = true, modifier = Modifier.focusRequester(playFocus), onClick = onToggle)
                    Round(Icons.Filled.Forward10, "Forward 10 seconds") { scrub.nudge(true) }
                    if (series) Round(Icons.Filled.SkipNext, "Next episode", enabled = next != null, onClick = onNext)
                    Round(Icons.Filled.Subtitles, "Subtitles, audio and source", modifier = Modifier.focusRequester(panelFocus), onClick = onPanel)
                }
            }
        }
    }
}

/** Loud then quiet: the logo (or the name), then the episode in small dim type (bp-player-identity.tsx). */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Identity(model: AppModel, p: Screen.Play, current: Video?, modifier: Modifier) {
    // Read with the title's details, so a logo that arrives with them late still shows.
    val logo = model.meta.let { model.metaFor(p.id)?.logo } ?: logoOf(p.id)
    Column(modifier.widthIn(max = 720.dp)) {
        LogoOrName(p.name, logo, maxHeight = 64.dp, maxWidth = 340.dp, style = H.label.copy(fontSize = 34.sp_(), fontWeight = FontWeight.SemiBold))
        if (current != null) {
            Spacer(Modifier.height(12.dp))
            Eyebrow("Season ${current.season} · Episode ${current.episode}")
            // "Episode 8" says nothing the line above has not; only a real name is shown.
            current.label.takeIf { it.isNotBlank() && !Regex("""(?i)^episode\s*\d+$""").matches(it.trim()) }?.let {
                Spacer(Modifier.height(4.dp))
                Text(it, style = H.label.copy(fontSize = 20.sp_(), fontWeight = FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/**
 * The seek bar, after tvOS: with the focus (or a seek under way) the track thickens and the knob
 * comes up at the playhead; nothing is drawn round it. Left and Right gather into one seek
 * (`Scrub`); while they gather, the bar shows where the seek will land and a mark stays where
 * the film is. Under it the time travels with the playhead, and the time left with when it ends
 * stays at the far end.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SeekBar(clock: Clock, scrub: Scrub, up: Boolean, modifier: Modifier, onSelect: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val lit by animateFloatAsState(if (focused && up) 1f else 0f, tween(fx.liftMs + 40, easing = Settle), label = "seekFocus")
    val seeking by animateFloatAsState(if (scrub.pending != null) 1f else 0f, tween(fx.liftMs), label = "seeking")
    val density = LocalDensity.current
    Column(modifier.fillMaxWidth()) {
        Canvas(
            Modifier.fillMaxWidth().height(40.dp)
                .onFocusChanged { focused = it.isFocused }
                .onKeyEvent { e ->
                    if (e.key != Key.DirectionLeft && e.key != Key.DirectionRight) return@onKeyEvent false
                    if (e.type == KeyEventType.KeyDown) scrub.nudge(e.key == Key.DirectionRight)
                    true
                }
                .clickable(interactionSource = null, indication = null, onClick = onSelect),
        ) {
            val d = clock.duration.toFloat()
            val pos = (scrub.pending ?: clock.position).toFloat()
            fun x(t: Float) = if (d > 0f) (t / d).coerceIn(0f, 1f) * size.width else 0f
            val grown = maxOf(lit, seeking)
            val h = with(density) { (5.dp + 5.dp * grown).toPx() }
            val top = (size.height - h) / 2f
            val r = CornerRadius(h / 2f)
            drawRoundRect(Color.White.copy(alpha = 0.2f + 0.08f * grown), Offset(0f, top), Size(size.width, h), r)
            drawRoundRect(Color.White.copy(alpha = 0.34f), Offset(0f, top), Size(x(maxOf(clock.buffered.toFloat(), pos)), h), r)
            drawRoundRect(H.light, Offset(0f, top), Size(x(pos), h), r)
            if (scrub.pending != null) {
                val w = with(density) { 3.dp.toPx() }
                drawRoundRect(Color(0xFF60A5FA), Offset(x(clock.position.toFloat()) - w / 2f, top - 4f), Size(w, h + 8f), CornerRadius(w / 2f))
            }
            if (grown > 0f) {
                val knob = with(density) { (5.dp + 7.dp * grown).toPx() }
                val centre = Offset(x(pos), size.height / 2f)
                // Its own small shadow, so it reads over the lit track as something resting on it.
                drawCircle(Color.Black.copy(alpha = 0.3f * grown), radius = knob + with(density) { 2.5.dp.toPx() }, center = centre.copy(y = centre.y + with(density) { 1.5.dp.toPx() }))
                drawCircle(H.light.copy(alpha = grown), radius = knob, center = centre)
            }
        }
        Times(clock, scrub) { seeking }
    }
}

/**
 * The time, under the playhead and moving with it, and what is left at the far end. During a
 * seek the time shows where it will land, larger and brighter, with how far that is from here.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Times(clock: Clock, scrub: Scrub, seeking: () -> Float) {
    val pending = scrub.pending
    val pos = pending ?: clock.position
    val left = (clock.duration - pos).coerceAtLeast(0L)
    val style = H.label.copy(fontSize = 16.sp_(), fontWeight = FontWeight.SemiBold)
    var room by remember { mutableStateOf(0) }
    var mine by remember { mutableStateOf(0) }
    var whole by remember { mutableStateOf(0) }
    var theirs by remember { mutableStateOf(0) }
    val gap = with(LocalDensity.current) { 20.dp.toPx() }
    Box(Modifier.fillMaxWidth().onSizeChanged { room = it.width }) {
        Row(
            Modifier.onSizeChanged { whole = it.width }.graphicsLayer {
                val d = clock.duration
                val at = if (d > 0) ((scrub.pending ?: clock.position).toFloat() / d).coerceIn(0f, 1f) * room else 0f
                // Under the playhead, but never off the bar's start nor into the times at its end.
                // The time itself is what sits under the knob; how far the seek goes trails after it.
                translationX = (at - mine / 2f).coerceIn(0f, (room - theirs - gap - whole).coerceAtLeast(0f))
                val s = 1f + 0.14f * seeking()
                scaleX = s; scaleY = s
                transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0.5f, 0f)
            },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(clockText(pos), style = style.copy(color = if (pending != null) H.text else H.text.copy(alpha = 0.78f)), modifier = Modifier.onSizeChanged { mine = it.width })
            if (pending != null) {
                val by = pending - clock.position
                Spacer(Modifier.width(8.dp))
                Text((if (by < 0) "\u2212" else "+") + clockText(kotlin.math.abs(by)), style = style.copy(color = H.text.copy(alpha = 0.55f), fontSize = 14.sp_()))
            }
        }
        if (clock.duration > 0) Row(Modifier.align(Alignment.CenterEnd).onSizeChanged { theirs = it.width }, verticalAlignment = Alignment.CenterVertically) {
            Text("${clockText(left)} left", style = style.copy(color = H.text.copy(alpha = 0.7f)))
            Spacer(Modifier.width(16.dp))
            Text("Ends ${endsAt(left)}", style = style.copy(color = H.dim))
        }
    }
}

private fun clockText(ms: Long): String {
    val s = (ms / 1000).coerceAtLeast(0)
    return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}

private fun endsAt(leftMs: Long): String =
    java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT).format(java.util.Date(System.currentTimeMillis() + leftMs))

/**
 * A round transport button: dark glass, or light for play/pause; focus fills it light and lifts
 * it, and its name fades in beneath it, as tvOS names the focused control.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Round(icon: ImageVector, label: String, primary: Boolean = false, enabled: Boolean = true, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val named = animateFloatAsState(if (focused) 1f else 0f, tween(fx.fadeInMs), label = "roundName")
    val naming by remember { derivedStateOf { named.value > 0f } }
    val size = if (primary) 64.dp else 52.dp
    // Light only when focused, the primary one included: the lit button is the one that has focus.
    val fill = when {
        focused -> H.light
        primary -> Color.White.copy(alpha = 0.26f)
        else -> Color.White.copy(alpha = 0.14f)
    }
    val ink = if (focused) H.onLight else H.text
    Box(Modifier.size(size), contentAlignment = Alignment.Center) {
        Box(
            modifier.size(size)
                .graphicsLayer { alpha = if (enabled) 1f else 0.35f; compositingStrategy = CompositingStrategy.ModulateAlpha }
                .controlLift(focused, round = true, by = 1f)
                .background(fill, CircleShape)
                .onFocusChanged { focused = it.isFocused }
                .clickable(enabled = enabled, interactionSource = null, indication = null, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Image(icon, label, Modifier.size(if (primary) 32.dp else 26.dp), colorFilter = ColorFilter.tint(ink))
        }
        // Drawn outside the button's own box, so naming it moves none of its neighbours.
        if (naming) Text(
            label, maxLines = 1, softWrap = false,
            style = H.label.copy(fontSize = 14.sp_(), fontWeight = FontWeight.Medium, color = H.text.copy(alpha = 0.9f)),
            modifier = Modifier.wrapContentSize(unbounded = true).graphicsLayer {
                alpha = named.value
                translationY = 54.dp.toPx() - (1f - named.value) * 6.dp.toPx()
            },
        )
    }
}

/**
 * Up Next (bp-up-next.tsx): the next episode's still, its name, a ring counting down to it,
 * and Play now / Keep watching. Focus starts on Keep watching: a stray press then leaves the
 * end of this episode alone, and Play now is one press away. No ring when the [plan] doesn't
 * count; the clock is read here, so only the card redraws as it does.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun UpNext(
    ep: Video, meta: Meta?, clock: Clock, visible: Boolean, plan: UpNextPlan?, loading: Boolean, keepFocus: FocusRequester,
    onPlay: () -> Unit, onKeep: () -> Unit, modifier: Modifier,
) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val shown = animateFloatAsState(if (visible) 1f else 0f, tween(if (visible) fx.fadeInMs + 160 else fx.fadeOutMs + 120), label = "upNext")
    val gone by remember { derivedStateOf { shown.value == 0f } }
    if (!visible && gone) return
    val countdown = plan?.countdownMs
    val leftMs = plan?.let { upNextLeftMs(it, clock.position, clock.duration) }
    Row(
        modifier.width(560.dp)
            .graphicsLayer {
                alpha = shown.value; compositingStrategy = CompositingStrategy.ModulateAlpha
                translationY = (1f - shown.value) * with(density) { 12.dp.toPx() }
            }
            .focusShadow { shown.value }
            .background(Color(0xF216181B), RoundedCornerShape(18.dp))
            .focusProperties { canFocus = visible }
            .padding(18.dp),
    ) {
        val stillW = 176.dp
        Box(Modifier.width(stillW).height(stillW * 9f / 16f).background(H.surface, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
            val still = ep.thumbnail ?: meta?.background
            if (still != null) {
                val px = with(density) { stillW.toPx().toInt() }
                val request = remember(still) {
                    ImageRequest.Builder(context).data(still).size(px, px * 9 / 16)
                        .allowHardware(true).build()
                }
                AsyncImage(request, null, Modifier.fillMaxSize().clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
            }
        }
        Spacer(Modifier.width(18.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.Top) {
                Text("UP NEXT", style = H.label.copy(color = H.dim, fontSize = 13.sp_(), fontWeight = FontWeight.Bold, letterSpacing = 1.8.sp_f()), modifier = Modifier.padding(top = 2.dp))
                Spacer(Modifier.weight(1f))
                if (countdown != null && leftMs != null) Countdown(
                    ((leftMs + 999) / 1000).toInt(),
                    progress = if (countdown > 0) 1f - (leftMs.toFloat() / countdown).coerceIn(0f, 1f) else 0f,
                )
            }
            Text(ep.label, style = H.label.copy(fontSize = 20.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text("S${ep.season} · E${ep.episode}", style = H.body.copy(fontSize = 14.sp_()), maxLines = 1)
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CardButton(if (loading) "Finding a source…" else "Play now", Icons.Filled.PlayArrow, primary = true, enabled = visible, onClick = onPlay)
                CardButton("Keep watching", Icons.Filled.Close, primary = false, enabled = visible, modifier = Modifier.focusRequester(keepFocus), onClick = onKeep)
            }
        }
    }
}

/** "Skip intro" at the bottom right, as the Mac's skip pill, then "Undo skip" in its place: it rises in, and holds its label while it fades out. */
@Composable
private fun SkipPill(label: String?, icon: ImageVector, visible: Boolean, focus: FocusRequester, onFocused: (Boolean) -> Unit, onPress: () -> Unit, modifier: Modifier) {
    val fx = LocalFx.current
    val density = LocalDensity.current
    var held by remember { mutableStateOf(label.orEmpty() to icon) }
    if (visible && label != null) held = label to icon
    val shown = animateFloatAsState(if (visible) 1f else 0f, tween(if (visible) fx.fadeInMs + 160 else fx.fadeOutMs + 120), label = "skipPill")
    val gone by remember { derivedStateOf { shown.value == 0f } }
    if (!visible && gone) return
    Box(
        modifier.graphicsLayer {
            alpha = shown.value; compositingStrategy = CompositingStrategy.ModulateAlpha
            translationY = (1f - shown.value) * with(density) { 12.dp.toPx() }
        }
            .focusShadow { shown.value }
            .background(Color(0xF216181B), RoundedCornerShape(14.dp))
            .focusProperties { canFocus = visible }
            .padding(8.dp),
    ) {
        CardButton(held.first, held.second, primary = true, enabled = visible, modifier = Modifier.focusRequester(focus).onFocusChanged { onFocused(it.isFocused) }, onClick = onPress)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun CardButton(label: String, icon: ImageVector, primary: Boolean, enabled: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(10.dp)
    val fill = when {
        focused -> H.light
        primary -> Color.White.copy(alpha = 0.26f)
        else -> Color.White.copy(alpha = 0.12f)
    }
    // Glass until focused, as the transport's play button: a white primary hid where focus was.
    val ink = if (focused) H.onLight else H.text
    Row(
        modifier.controlLift(focused)
            .background(fill, shape)
            .onFocusChanged { focused = it.isFocused }
            .clickable(enabled = enabled, interactionSource = null, indication = null, onClick = onClick)
            // Outside the padding: it clips, and the words need the room to rise.
            .animateContentSize(tween(fx.fadeInMs + 60))
            .padding(start = 14.dp, end = 18.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // New words change softly in place, and the button grows or shrinks to them.
        SoftSwap(label to icon) { (words, picture) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Image(picture, null, Modifier.size(20.dp), colorFilter = ColorFilter.tint(ink))
                Spacer(Modifier.width(8.dp))
                Text(words, style = H.label.copy(color = ink, fontSize = 15.sp_()), maxLines = 1, softWrap = false)
            }
        }
    }
}

/** The seconds left, in a ring that closes as they run out. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Countdown(seconds: Int, progress: Float) {
    val sweep by animateFloatAsState(progress, tween(240), label = "countdown")
    Box(Modifier.size(46.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val w = 3.5.dp.toPx()
            drawCircle(Color.White.copy(alpha = 0.16f), radius = size.minDimension / 2f - w, style = Stroke(w))
            drawArc(
                Color(0xFF60A5FA), -90f, 360f * sweep, useCenter = false,
                topLeft = Offset(w, w), size = Size(size.width - 2 * w, size.height - 2 * w), style = Stroke(w, cap = StrokeCap.Round),
            )
        }
        Text("$seconds", style = H.label.copy(fontSize = 17.sp_(), fontWeight = FontWeight.Bold))
    }
}

/** Buffering: a turning arc, after a moment so a quick stall doesn't flash it. */
@Composable
private fun Spinner(visible: Boolean) {
    var late by remember { mutableStateOf(false) }
    LaunchedEffect(visible) { late = false; if (visible) { delay(350); late = true } }
    val fx = LocalFx.current
    val shown = animateFloatAsState(if (visible && late) 1f else 0f, tween(fx.fadeInMs), label = "spinner")
    val gone by remember { derivedStateOf { shown.value == 0f } }
    if (gone) return
    val turn = rememberInfiniteTransition(label = "spin")
    val angle by turn.animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "angle")
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(56.dp).graphicsLayer { rotationZ = angle; alpha = shown.value }) {
            val w = 4.dp.toPx()
            drawArc(Color.White.copy(alpha = 0.85f), 0f, 100f, useCenter = false, topLeft = Offset(w, w), size = Size(size.width - 2 * w, size.height - 2 * w), style = Stroke(w, cap = StrokeCap.Round))
        }
    }
}

/** A line of news over the picture: an error, or that a source is being found. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Notice(text: String?) {
    val fx = LocalFx.current
    var held by remember { mutableStateOf(text) }
    if (text != null) held = text
    val shown = animateFloatAsState(if (text != null) 1f else 0f, tween(if (text != null) fx.fadeInMs else fx.fadeOutMs), label = "notice")
    val gone by remember { derivedStateOf { shown.value == 0f } }
    if (gone) return
    Box(Modifier.fillMaxSize().padding(top = 56.dp), contentAlignment = Alignment.TopCenter) {
        Text(
            held.orEmpty(), style = H.label.copy(fontSize = 17.sp_()),
            modifier = Modifier.graphicsLayer { alpha = shown.value; compositingStrategy = CompositingStrategy.ModulateAlpha }
                .background(Color(0xE6141619), RoundedCornerShape(50)).padding(horizontal = 22.dp, vertical = 10.dp),
        )
    }
}

/** A picture small enough to be read, for the page the cat waits on. */
private suspend fun farPicture(context: android.content.Context, url: String): android.graphics.Bitmap? {
    val request = coil.request.ImageRequest.Builder(context).data(url).size(384, 216).allowHardware(false).memoryCachePolicy(coil.request.CachePolicy.DISABLED).build()
    return ((coil.Coil.imageLoader(context).execute(request) as? coil.request.SuccessResult)?.drawable as? android.graphics.drawable.BitmapDrawable)?.bitmap
}

private fun Double.sp_f() = androidx.compose.ui.unit.TextUnit(this.toFloat(), androidx.compose.ui.unit.TextUnitType.Sp)

/** White words on [background]; [edge] keeps them readable without one. */
private fun subtitleStyle(background: Int, edge: Int) = androidx.media3.ui.CaptionStyleCompat(
    android.graphics.Color.WHITE, background, android.graphics.Color.TRANSPARENT, edge, android.graphics.Color.BLACK, null,
)
