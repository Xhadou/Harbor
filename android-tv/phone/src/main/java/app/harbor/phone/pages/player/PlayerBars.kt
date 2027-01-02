package app.harbor.phone.pages.player

import android.content.Context
import android.graphics.Bitmap
import android.media.AudioManager
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.streams.QualityMark
import app.harbor.phone.look.LogoCut
import app.harbor.phone.look.Pictures
import app.harbor.phone.look.QualityMarks
import app.harbor.phone.look.Text
import app.harbor.phone.look.logoArt
import app.harbor.phone.player.FilmModel
import app.harbor.phone.player.Panel
import app.harbor.phone.player.clockText
import app.harbor.tv.Meta
import app.harbor.tv.SkipKind
import app.harbor.tv.SkipSegment
import app.harbor.tv.Video
import coil.compose.AsyncImage
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

internal fun numbered(v: Video) = tr("S{s} E{e}", "s" to v.season, "e" to v.episode)

/** All that stands over the running film. While the line is held only the line is there. */
@Composable
internal fun Bars(film: FilmModel, edges: Edges, foot: BarsFoot, small: () -> Unit) = Box(Modifier.fillMaxSize()) {
    var whole by remember { mutableFloatStateOf(0f) }
    var slides by remember { mutableStateOf(false) }
    val rest by animateFloatAsState(if (slides) 0f else 1f, move(QUICK), label = "rest")
    val panel by animateFloatAsState(if (film.panel != null) 0f else 1f, move(QUICK), label = "panel")
    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.55f), 0.32f to Color.Black.copy(alpha = 0.12f), 0.52f to Color.Black.copy(alpha = 0.12f), 1f to Color.Black.copy(alpha = 0.78f))))

    Box(Modifier.fillMaxSize().graphicsLayer { alpha = rest }) {
        Row(Modifier.align(Alignment.TopStart).padding(start = edges.side, top = edges.top), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Tool(Icons.Rounded.Close, tr("Close"), glass = true, drawn = 26.dp) { film.close() }
            Glass(shape = RoundedCornerShape(25.dp)) {
                Row {
                    Tool(Icons.Rounded.PictureInPictureAlt, tr("Picture-in-picture"), Modifier.width(50.dp), enabled = film.cameUp) { small() }
                    Tool(if (film.fills) Icons.Rounded.FullscreenExit else Icons.Rounded.Fullscreen, if (film.fills) tr("Fit") else tr("Fill"), Modifier.width(50.dp), drawn = 28.dp) { film.fill(!film.fills); film.touch() }
                }
            }
        }
        if (!film.host.kid && panel > 0f) VolumePill(film, if (edges.upright) 88.dp else 118.dp, Modifier.align(Alignment.TopEnd).padding(end = edges.side, top = edges.top).graphicsLayer { alpha = panel })
        Middle(film, Modifier.align(Alignment.Center))
    }

    Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = edges.side).padding(bottom = edges.bottom), Arrangement.spacedBy(2.dp)) {
        Row(Modifier.fillMaxWidth().onGloballyPositioned { whole = it.findRootCoordinates().size.height.toFloat(); foot.height = whole - it.positionInRoot().y }.graphicsLayer { alpha = rest }, Arrangement.spacedBy(16.dp), Alignment.Bottom) {
            NowPlaying(film, foot, Modifier.weight(1f).padding(end = with(LocalDensity.current) { foot.skip.toDp() }, bottom = 4.dp))
            Glass(Modifier.onGloballyPositioned { foot.tools = it.boundsInRoot(); foot.low = it.findRootCoordinates().size.height - foot.tools.bottom }.graphicsLayer { alpha = panel }, RoundedCornerShape(25.dp)) {
                Row {
                    Tool(Icons.Rounded.ClosedCaption, tr("Subtitles")) { film.open(Panel.Subtitles) }
                    Tool(Icons.Rounded.GraphicEq, tr("Audio")) { film.open(Panel.Audio) }
                    if (film.request.episodes.size > 1 && !film.host.kid) Tool(Icons.Rounded.VideoLibrary, tr("Episodes")) { film.open(Panel.Episodes) }
                    if (!film.host.kid) Tool(Icons.Rounded.MoreHoriz, tr("More")) { film.open(Panel.More) }
                    else if (film.request.hasOthers) Tool(Icons.Rounded.SwapHoriz, tr("Switch stream")) { film.open(Panel.Sources) }
                }
            }
        }
        Timeline(film) { slides = it }
    }
}

/** "S2 E4 · Woe's Hollow", and under it the film's own lettering or its name; beside that, where there is room, what the picture and the sound are. */
@Composable
internal fun NowPlaying(film: FilmModel, foot: BarsFoot, modifier: Modifier, marked: Boolean = true) {
    val r = film.request
    val context = LocalContext.current
    val address = if (film.settings.showsLogo) r.title.logoArt else null
    val px = Pictures.bucket(with(LocalDensity.current) { LOGO.width.toPx() })
    val logo by produceState<Pair<Bitmap, Boolean>?>(null, address) {
        value = address?.let { a -> Pictures.get(context, a, px)?.let { withContext(Dispatchers.Default) { LogoCut.cut(it) to Pictures.isBlack(it, a) } } }
    }
    val marks = if (marked) QualityMark.brief(film.badges) else emptyList()
    val quick = move<Float>(QUICK)
    var from by remember { mutableFloatStateOf(0f) }
    var line by remember { mutableIntStateOf(0) }
    var under by remember { mutableIntStateOf(0) }
    LaunchedEffect(from, line, under) { foot.name = from + maxOf(line, under) }
    Column(modifier.onGloballyPositioned { from = it.positionInRoot().x }, Arrangement.spacedBy(if (logo == null) 3.dp else 8.dp)) {
        r.episode?.let { Text(numbered(it) + " · " + it.label, Modifier.onSizeChanged { s -> line = s.width }, style = words(15, FontWeight.Medium), color = Color.White.copy(alpha = 0.8f), maxLines = 1, overflow = TextOverflow.Ellipsis) }
        Layout({
            AnimatedContent(logo, transitionSpec = { fadeIn(quick) togetherWith fadeOut(quick) }, contentAlignment = Alignment.BottomStart, label = "name") { l ->
                if (l == null) Text(r.title.name, style = words(22, FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
                else Image(
                    l.first.asImageBitmap(), r.title.name, Modifier.size(LogoCut.size(l.first.width, l.first.height, 7_400f, LOGO)),
                    contentScale = ContentScale.Fit, colorFilter = if (l.second) ColorFilter.tint(Color.White) else null, filterQuality = FilterQuality.High,
                )
            }
            Box(Modifier.alpha(0.8f).padding(bottom = if (logo == null) 5.dp else 0.dp)) { QualityMarks(marks, 14.dp) }
        }) { all, c ->
            val free = c.copy(minWidth = 0, minHeight = 0)
            val name = all[0].measure(free)
            val beside = all[1].measure(Constraints())
            val gap = 18.dp.roundToPx()
            val fits = beside.width > 0 && name.width + gap + beside.width <= c.maxWidth
            val high = maxOf(name.height, if (fits) beside.height else 0)
            under = name.width + if (fits) gap + beside.width else 0
            layout(c.maxWidth, high) {
                name.placeRelative(0, high - name.height)
                if (fits) beside.placeRelative(name.width + gap, high - beside.height)
            }
        }
    }
}

/** The room its lettering has at most. */
private val LOGO = DpSize(220.dp, 58.dp)

@Composable
private fun Middle(film: FilmModel, modifier: Modifier) = Row(modifier, Arrangement.spacedBy(54.dp), Alignment.CenterVertically) {
    val quick = move<Float>(QUICK)
    val b = film.settings.seekBackMs; val f = film.settings.seekForwardMs
    Tool(when (b) { 5_000L -> Icons.Rounded.Replay5; 10_000L -> Icons.Rounded.Replay10; 30_000L -> Icons.Rounded.Replay30; else -> Icons.Rounded.Replay }, tr("Back {n}s", "n" to b / 1_000), size = 62.dp, drawn = 40.dp) { film.go(-b) }
    Box(Modifier.size(84.dp), Alignment.Center) {
        // The pages' spinner has its own place while nothing has come yet.
        if (film.buffering && film.cameUp && !film.resting) Turning(46.dp)
        else AnimatedContent(film.resting, transitionSpec = { fadeIn(quick) + scaleIn(quick, 0.7f) togetherWith fadeOut(quick) + scaleOut(quick, 0.7f) }, label = "play") { rests ->
            Tool(if (rests) Icons.Rounded.PlayArrow else Icons.Rounded.Pause, if (rests) tr("Play") else tr("Pause"), size = 84.dp, drawn = 68.dp) { if (film.resting) film.run() else film.rest(); film.touch() }
        }
    }
    Tool(when (f) { 5_000L -> Icons.Rounded.Forward5; 10_000L -> Icons.Rounded.Forward10; 30_000L -> Icons.Rounded.Forward30; else -> Icons.Rounded.Refresh }, tr("Forward {n}s", "n" to f / 1_000), size = 62.dp, drawn = 40.dp) { film.go(f) }
}

/** The film's line. A finger anywhere on it moves the place along, from where the film is. */
@Composable
private fun Timeline(film: FilmModel, sliding: (Boolean) -> Unit) {
    val length = film.duration
    var width by remember { mutableFloatStateOf(1f) }
    var held by remember { mutableStateOf(false) }
    val tall by animateDpAsState(if (held) 12.dp else 7.dp, move(QUICK), label = "line")
    val at = (film.scrubbing ?: film.position).coerceIn(0, maxOf(length, 0))
    val share = if (length > 0) at.toFloat() / length else 0f
    val quick = move<Float>(QUICK)
    Column {
        Box(Modifier.fillMaxWidth().height(0.dp)) {
            val shown = held && length > 0
            val density = LocalDensity.current
            var bubble by remember { mutableStateOf(IntOffset.Zero) }
            androidx.compose.animation.AnimatedVisibility(
                shown,
                Modifier.align(Alignment.BottomStart).wrapped().onSizeChanged { bubble = IntOffset(it.width, it.height) }
                    .offset { IntOffset((share * width - bubble.x / 2f).coerceIn(0f, maxOf(0f, width - bubble.x)).roundToInt(), with(density) { -6.dp.roundToPx() }) },
                fadeIn(quick) + scaleIn(quick, 0.9f), fadeOut(quick),
            ) { Bubble(film, at) }
        }
        Box(
            Modifier.fillMaxWidth().height(48.dp).onSizeChanged { width = it.width.toFloat().coerceAtLeast(1f) }
                .semantics {
                    contentDescription = tr("Timeline")
                    stateDescription = clockText(at)
                    progressBarRangeInfo = ProgressBarRangeInfo(share, 0f..1f)
                    setProgress { film.settle((it * length).toLong()); true }
                }
                .pointerInput(film) {
                    var place = 0f
                    fun done(goes: Boolean) { held = false; sliding(false); film.hold(false); film.pictures.rest(goes); if (goes) film.scrubbing?.let(film::settle) else film.scrubbing = null }
                    detectHorizontalDragGestures(
                        onDragStart = { if (film.duration > 0) { place = (film.scrubbing ?: film.position).toFloat(); film.scrubbing = place.toLong(); held = true; sliding(true); film.hold(true); film.pictures.look(place.toLong()) } },
                        onDragEnd = { if (held) done(true) }, onDragCancel = { if (held) done(false) },
                    ) { c, by ->
                        if (!held) return@detectHorizontalDragGestures
                        c.consume()
                        place = (place + by / width * film.duration).coerceIn(0f, film.duration.toFloat())
                        film.scrubbing = place.toLong(); film.pictures.look(place.toLong())
                    }
                },
            Alignment.Center,
        ) {
            val ahead = if (length > 0) (film.buffered.toFloat() / length).coerceIn(0f, 1f) else 0f
            Canvas(Modifier.fillMaxWidth().height(tall)) {
                val round = CornerRadius(size.height / 2)
                drawRoundRect(Color.White.copy(alpha = 0.24f), cornerRadius = round)
                if (ahead > 0) drawRoundRect(Color.White.copy(alpha = 0.22f), Offset.Zero, Size(size.width * ahead, size.height), round)
                if (share > 0) drawRoundRect(Color.White, Offset.Zero, Size((size.width * share).coerceAtLeast(size.height), size.height), round)
            }
        }
        Row(Modifier.fillMaxWidth().offset(y = (-10).dp), Arrangement.SpaceBetween) {
            val style = words(13, FontWeight.Medium).copy(fontFeatureSettings = "tnum")
            Text(clockText(at), style = style, color = Muted)
            if (length > 0) Text("−" + clockText(length - at), style = style, color = Muted)
        }
    }
}

/** Over the line without taking room from what is there. */
private fun Modifier.wrapped() = layout { m, _ -> val p = m.measure(Constraints()); layout(0, 0) { p.place(0, -p.height) } }

@Composable
private fun Bubble(film: FilmModel, at: Long) = Column(Modifier.padding(bottom = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
    if (film.pictures.shows) LinePicture(film, at)
    val chapter = film.chapters.lastOrNull { it.startMs <= at }?.title
    Glass {
        Row(Modifier.padding(horizontal = 14.dp, vertical = 7.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(clockText(at), style = words(16, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"))
            if (!chapter.isNullOrBlank()) Text(chapter, Modifier.widthIn(max = 220.dp), style = words(14), color = Muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** The phone's own volume for films. */
@Composable
private fun VolumePill(film: FilmModel, long: Dp, modifier: Modifier) {
    val sound = LocalContext.current.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val most = remember { sound.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1) }
    var level by remember { mutableFloatStateOf(sound.getStreamVolume(AudioManager.STREAM_MUSIC).toFloat() / most) }
    var slides by remember { mutableStateOf(false) }
    var before by remember { mutableFloatStateOf(0.5f) }
    fun set(v: Float) { level = v.coerceIn(0f, 1f); sound.setStreamVolume(AudioManager.STREAM_MUSIC, (level * most).roundToInt(), 0) }
    // The buttons on the phone's side move it too.
    LaunchedEffect(Unit) { while (true) { delay(400); if (!slides) level = sound.getStreamVolume(AudioManager.STREAM_MUSIC).toFloat() / most } }
    Glass(modifier, RoundedCornerShape(25.dp)) {
        Row(Modifier.padding(end = 18.dp), verticalAlignment = Alignment.CenterVertically) {
            Tool(if (level > 0) Icons.AutoMirrored.Rounded.VolumeUp else Icons.AutoMirrored.Rounded.VolumeOff, if (level > 0) tr("Mute") else tr("Unmute")) { film.touch(); if (level > 0) { before = level; set(0f) } else set(before) }
            var width by remember { mutableFloatStateOf(1f) }
            Box(
                Modifier.size(long, 48.dp).onSizeChanged { width = it.width.toFloat().coerceAtLeast(1f) }
                    .semantics { contentDescription = tr("Volume"); progressBarRangeInfo = ProgressBarRangeInfo(level, 0f..1f); setProgress { set(it); true } }
                    .pointerInput(Unit) {
                        fun end() { slides = false; film.hold(false) }
                        detectHorizontalDragGestures({ slides = true; film.hold(true) }, ::end, ::end) { c, by -> c.consume(); set(level + by / width) }
                    },
                Alignment.Center,
            ) {
                Canvas(Modifier.fillMaxWidth().height(6.dp)) {
                    val round = CornerRadius(size.height / 2)
                    drawRoundRect(Color.White.copy(alpha = 0.24f), cornerRadius = round)
                    if (level > 0) drawRoundRect(Color.White, Offset.Zero, Size((size.width * level).coerceAtLeast(size.height), size.height), round)
                }
            }
        }
    }
}

/** What the film offers by itself, at the lower end: a skip, taking it back, the next episode. */
@Composable
internal fun BoxScope.Pills(film: FilmModel, edges: Edges, bars: Boolean, foot: BarsFoot) {
    val quick = move<Float>(QUICK); val slide = move<IntOffset>(FILM)
    val low by animateDpAsState((if (bars) 128.dp else 30.dp) + edges.bottom - 14.dp, move(QUICK), label = "low")
    val free = film.panel == null && film.prompt == null && film.failure == null && film.scrubbing == null && !film.atEnd && !film.closed
    val place = Modifier.align(Alignment.BottomEnd).padding(end = edges.side).graphicsLayer { translationY = -low.toPx() }

    val next = film.next
    AnimatedVisibility(free && film.upNextLeft != null && next != null, place, fadeIn(quick) + slideInHorizontally(slide) { it / 3 }, fadeOut(quick) + slideOutHorizontally(slide) { it / 3 }) {
        if (next != null) UpNextCard(film, next)
    }
    // Beside the buttons while the controls are up: over them the words of the film stand. An upright screen has no room there.
    val room = LocalDensity.current
    val beside = bars && !edges.upright
    val left by animateDpAsState(if (beside) with(room) { foot.tools.width.toDp() } + 12.dp else 0.dp, move(QUICK), label = "left")
    val up by animateDpAsState(if (beside) with(room) { foot.low.toDp() } else if (bars) low else 30.dp, move(QUICK), label = "up")
    val skips = free && film.upNextLeft == null && (film.undo != null || film.activeSkip != null)
    if (!skips || edges.upright) LaunchedEffect(Unit) { foot.skip = 0 }
    val aside = if (LocalLayoutDirection.current == LayoutDirection.Rtl) 1 else -1
    val inRow = Modifier.align(Alignment.BottomEnd).padding(end = edges.side).graphicsLayer { translationX = left.toPx() * aside; translationY = -up.toPx() }
    val undo = film.undo != null; val skip = remember { mutableStateOf<SkipSegment?>(null) }.apply { film.activeSkip?.let { value = it } }.value
    AnimatedVisibility(skips, inRow.onSizeChanged { foot.skip = if (edges.upright) 0 else it.width }, fadeIn(quick) + scaleIn(quick, 0.9f), fadeOut(quick) + scaleOut(quick, 0.9f)) {
        Glass {
            Row(Modifier.pressed { if (undo) film.undoSkip() else film.skipNow() }.height(50.dp).padding(horizontal = 22.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                val kind = skip?.kind
                Text(
                    if (undo) tr("Undo skip") else when (kind) { SkipKind.Recap -> tr("Skip Recap"); SkipKind.Outro -> tr("Skip Credits"); else -> tr("Skip Intro") },
                    style = words(16, FontWeight.SemiBold),
                )
                Icon(if (undo) Icons.Rounded.Replay else Icons.Rounded.SkipNext, null, Modifier.size(20.dp), Color.White)
            }
        }
    }
}

@Composable
private fun UpNextCard(film: FilmModel, v: Video) = Glass(shape = RoundedCornerShape(22.dp)) {
    Row(Modifier.padding(10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Row(Modifier.pressed(tr("Play"), to = 0.97f) { film.playNext() }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Box(Modifier.size(124.dp, 70.dp).clip(RoundedCornerShape(12.dp)).background(Color(0.16f, 0.16f, 0.16f)), Alignment.Center) {
                AsyncImage(v.thumbnail ?: film.request.title.background, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                if (film.starting != null) Turning()
            }
            Column(Modifier.widthIn(min = 120.dp, max = 200.dp), Arrangement.spacedBy(2.dp)) {
                val left = film.upNextLeft ?: -1
                Text(if (left >= 0) tr("Up next in {s}s", "s" to (left + 999) / 1_000) else tr("Up Next"), style = words(13, FontWeight.Medium), color = Muted)
                Text(v.label, style = words(16, FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(numbered(v), style = words(13), color = Muted)
            }
        }
        Tool(Icons.Rounded.Close, tr("Cancel autoplay"), size = 48.dp, drawn = 20.dp) { if (film.starting != null) film.cancelStart() else film.dismissUpNext() }
    }
}

internal fun pictureOf(m: Meta) = m.background ?: m.poster
