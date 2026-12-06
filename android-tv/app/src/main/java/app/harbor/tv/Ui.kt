package app.harbor.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage

private val Edge = 48.dp

@Composable
internal fun Backdrop(url: String?) {
    val fx = LocalFx.current
    Box(Modifier.fillMaxSize()) {
        if (url != null) {
            // Without gradients the picture is just dimmed: one layer, no overdraw on weak GPUs.
            AsyncImage(
                model = url, contentDescription = null, contentScale = ContentScale.Crop,
                alpha = if (fx.backdropGradients) 1f else 0.28f, modifier = Modifier.fillMaxSize(),
            )
        }
        if (fx.backdropGradients) {
            Box(
                Modifier.fillMaxSize().background(
                    Brush.verticalGradient(0f to Color(0x990A0B0C), 0.55f to Color(0xE60A0B0C), 1f to H.bg),
                ),
            )
            Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Color(0xCC0A0B0C), 0.6f to Color.Transparent)))
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun LoginScreen(model: AppModel) {
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), verticalArrangement = Arrangement.Center) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("Harbor", style = H.title.copy(fontSize = 56.sp_()))
            Spacer(Modifier.height(12.dp))
            Text("Sign in with your Stremio account to bring your library and Continue Watching.", style = H.body)
        }
        Column(Modifier.weight(1f).padding(start = 48.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Field("Email", email, false, ImeAction.Next, Modifier.focusRequester(first)) { email = it }
            Field("Password", password, true, ImeAction.Done, Modifier) { password = it }
            model.error?.let { Text(it, style = H.body.copy(color = Color(0xFFFF8A80))) }
            FocusButton(if (model.busy) "Signing in…" else "Sign in", Modifier.fillMaxWidth()) {
                model.signIn(email, password)
            }
            if (!model.harbor.signedIn) FocusButton("Use my Harbor profiles", Modifier.fillMaxWidth()) { model.push(Screen.HarborLogin) }
        }
    }
    UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 32.dp))
    }
}

internal fun Int.sp_() = androidx.compose.ui.unit.TextUnit(this.toFloat(), androidx.compose.ui.unit.TextUnitType.Sp)

/**
 * A text field for the remote. Focus lands on the box and only highlights it; OK starts editing, which is
 * when the keyboard opens. Next/Done, Back or moving focus away ends editing and hands focus back to the box.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun Field(label: String, value: String, secret: Boolean, ime: ImeAction, modifier: Modifier, onChange: (String) -> Unit) {
    var focused by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    val box = remember { FocusRequester() }
    val input = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    fun stop(next: Boolean) {
        editing = false
        keyboard?.hide()
        if (next) focusManager.moveFocus(FocusDirection.Down) else runCatching { box.requestFocus() }
    }
    LaunchedEffect(editing) { if (editing) runCatching { input.requestFocus() } }
    Box(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
            .background(if (focused || editing) H.surfaceHi else H.surface)
            // Focus without editing must be plainly visible from the sofa: the fill alone barely changes.
            .border(2.dp, if (focused) H.light.copy(alpha = if (editing) 0.45f else 0.9f) else Color.Transparent, RoundedCornerShape(12.dp))
            .focusRequester(box)
            .onFocusChanged { focused = it.hasFocus }
            .clickable { editing = true }
            .padding(horizontal = 20.dp, vertical = 14.dp),
    ) {
        if (value.isEmpty()) Text(label, style = H.body)
        BasicTextField(
            value = value,
            onValueChange = onChange,
            singleLine = true,
            textStyle = H.label,
            cursorBrush = SolidColor(if (editing) H.text else Color.Transparent),
            visualTransformation = if (secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
            keyboardOptions = KeyboardOptions(keyboardType = if (secret) KeyboardType.Password else KeyboardType.Email, imeAction = ime),
            keyboardActions = KeyboardActions(onNext = { stop(next = true) }, onDone = { stop(next = false) }),
            modifier = Modifier.fillMaxWidth()
                .focusRequester(input)
                .focusProperties { canFocus = editing }
                .onFocusChanged { if (!it.isFocused && editing) editing = false }
                // The keyboard takes the first Back itself and closes without telling the field, so the
                // remote must still be able to leave: Up/Down end editing and move on, OK brings the keyboard
                // back, and Back ends editing. Each key is swallowed whole so nothing else acts on it.
                .onPreviewKeyEvent {
                    if (!editing) return@onPreviewKeyEvent false
                    val up = it.type == KeyEventType.KeyUp
                    when (it.key) {
                        Key.Back -> { if (up) stop(next = false); true }
                        Key.DirectionDown, Key.DirectionUp -> {
                            if (!up) {
                                editing = false
                                keyboard?.hide()
                                focusManager.moveFocus(if (it.key == Key.DirectionDown) FocusDirection.Down else FocusDirection.Up)
                            }
                            true
                        }
                        Key.DirectionCenter, Key.Enter -> { if (up) keyboard?.show(); true }
                        else -> false
                    }
                },
        )
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun PosterCard(title: String, poster: String?, progress: Float, width: androidx.compose.ui.unit.Dp, modifier: Modifier = Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "lift")
    val context = LocalContext.current
    val density = androidx.compose.ui.platform.LocalDensity.current
    val widthPx = with(density) { (width.toPx() * fx.imageScale).toInt() }
    val request = remember(poster, widthPx, fx.crossfadeMs) {
        coil.request.ImageRequest.Builder(context).data(poster).size(widthPx, (widthPx * 1.5f).toInt())
            .transformations(coil.transform.RoundedCornersTransformation(with(density) { 10.dp.toPx() }))
            .allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    Column(Modifier.width(width)) {
        Box(
            Modifier.fillMaxWidth().height(width * 1.5f)
                .then(modifier)
                .graphicsLayer { scaleX = lift; scaleY = lift; shadowElevation = if (fx.shadows && focused) 28f else 0f; ambientShadowColor = Color.Black; spotShadowColor = Color.Black }
                .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
                .clickable(onClick = onClick),
        ) {
            if (poster != null) AsyncImage(model = request, contentDescription = title, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            if (progress > 0f) {
                Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(4.dp).background(Color(0x66000000))) {
                    Box(Modifier.fillMaxWidth(progress).fillMaxHeight().background(H.light))
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(title, style = H.label.copy(color = if (focused) H.text else H.dim), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun DetailScreen(model: AppModel, d: Screen.Detail) {
    val meta = model.meta
    val playFocus = remember { FocusRequester() }
    androidx.activity.compose.BackHandler(enabled = model.streamsFor != null) { model.streamsFor = null; model.streams = null }
    LaunchedEffect(meta) { if (meta != null && model.streamsFor == null) runCatching { playFocus.requestFocus() } }
    Box(Modifier.fillMaxSize()) {
        Backdrop(meta?.background ?: d.poster)
        Column(Modifier.fillMaxSize().padding(horizontal = Edge, vertical = 40.dp)) {
            Text(d.name, style = H.title.copy(fontSize = 44.sp_()), maxLines = 2)
            Spacer(Modifier.height(8.dp))
            val line = listOfNotNull(
                meta?.releaseInfo, meta?.runtime, meta?.imdbRating?.let { "★ $it" }, meta?.genres?.take(3)?.joinToString(", "),
                "✓ Watched".takeIf { meta?.type == "movie" && model.movieWatched },
            ).joinToString("   ·   ")
            Text(line, style = H.body)
            Spacer(Modifier.height(14.dp))
            Text(meta?.description.orEmpty(), style = H.body.copy(color = H.text.copy(alpha = 0.85f)), maxLines = 4, overflow = TextOverflow.Ellipsis, modifier = Modifier.fillMaxWidth(0.5f))
            Spacer(Modifier.height(22.dp))
            val streams = model.streams
            if (model.streamsFor != null) {
                StreamList(model, streams, d.name)
            } else if (meta != null && meta.type == "series" && meta.videos.isNotEmpty()) {
                Episodes(model, meta, d, playFocus)
            } else if (meta != null) {
                FocusButton("Play", Modifier.focusRequester(playFocus)) { model.loadStreams(meta.type, meta.imdb_id ?: meta.id) }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Episodes(model: AppModel, meta: Meta, d: Screen.Detail, focus: FocusRequester) {
    val seasons = meta.videos.map { it.season }.distinct().filter { it > 0 }.sorted()
    val startSeason = d.resumeVideo?.split(":")?.getOrNull(1)?.toIntOrNull() ?: seasons.firstOrNull() ?: 1
    var season by remember { mutableStateOf(startSeason) }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        seasons.forEach { s -> FocusButton("Season $s") { season = s } }
    }
    Spacer(Modifier.height(16.dp))
    val episodes = meta.videos.filter { it.season == season }.sortedBy { it.episode }
    val resumeIndex = episodes.indexOfFirst { it.id == d.resumeVideo }.coerceAtLeast(0)
    LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 16.dp, vertical = 12.dp)) {
        items(episodes.size, key = { episodes[it].id }) { i ->
            val v = episodes[i]
            EpisodeCard(v, "${v.season}:${v.episode}" in model.watchedEpisodes, Modifier.then(if (i == resumeIndex) Modifier.focusRequester(focus) else Modifier)) { model.loadStreams(meta.type, v.id) }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun EpisodeCard(v: Video, watched: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "ep")
    Column(modifier.width(230.dp).graphicsLayer { scaleX = lift; scaleY = lift }) {
        Box(
            Modifier.fillMaxWidth().height(130.dp).clip(RoundedCornerShape(10.dp)).background(H.surface)
                .onFocusChanged { focused = it.isFocused }.clickable(onClick = onClick),
        ) {
            if (v.thumbnail != null) AsyncImage(model = v.thumbnail, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            if (watched) Box(
                Modifier.align(Alignment.TopEnd).padding(8.dp).size(26.dp).clip(CircleShape).background(H.light),
                contentAlignment = Alignment.Center,
            ) { Text("✓", style = H.label.copy(color = H.onLight, fontSize = 15.sp_())) }
        }
        Spacer(Modifier.height(6.dp))
        Text("${v.episode}. ${v.label}", style = H.label.copy(color = if (focused) H.text else H.dim), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun StreamList(model: AppModel, streams: List<Stream>?, title: String) {
    val first = remember { FocusRequester() }
    LaunchedEffect(streams) { if (!streams.isNullOrEmpty()) runCatching { first.requestFocus() } }
    when {
        streams == null -> Text("Finding streams…", style = H.body)
        streams.isEmpty() -> Text("No streams from your addons for this title.", style = H.body)
        else -> LazyColumn(Modifier.fillMaxWidth(0.62f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(streams.size) { i ->
                val s = streams[i]
                StreamRow(s, if (i == 0) Modifier.focusRequester(first) else Modifier) {
                    s.url?.let { url ->
                        // Progress is saved under the library's own id, even when the meta came from another id.
                        val d = model.stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
                        model.push(Screen.Play(url, title, d?.type ?: "movie", d?.id ?: "", d?.name ?: title, d?.poster, model.streamsFor ?: d?.id ?: ""))
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun StreamRow(s: Stream, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    Column(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
            .background(if (focused) H.light else H.surface)
            .onFocusChanged { focused = it.isFocused }
            .clickable(enabled = s.playable, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 10.dp),
    ) {
        val fg = if (focused) H.onLight else H.text
        Text(s.name + if (s.playable) "" else "  (torrent, not supported yet)", style = H.label.copy(color = fg), maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(s.detail, style = H.body.copy(color = if (focused) H.onLight.copy(alpha = 0.7f) else H.dim), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/**
 * The player's controls, with the D-pad kept among them. Left to itself, Down from the
 * buttons hid the controls and focus fell out of the player into Compose (the screen has
 * nothing else to focus), so the remote could not bring them back (only Back worked) and the
 * seek bar was never reachable.
 */
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
private class RemotePlayerView(context: android.content.Context) : PlayerView(context) {
    init {
        // Holds focus itself while the controls are hidden, so the next key reaches it and shows them.
        isFocusable = true
        setControllerVisibilityListener(ControllerVisibilityListener { v -> if (v != VISIBLE) post { requestFocus() } })
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        post { requestFocus() }
    }

    // With the controls up, an arrow first goes to the focused control (the seek bar seeks on
    // left/right), then moves focus among the controls. PlayerView's own handling hides the
    // controls on any arrow a control doesn't use, so Down never reached the seek bar.
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        val direction = when (event.keyCode) {
            android.view.KeyEvent.KEYCODE_DPAD_UP -> FOCUS_UP
            android.view.KeyEvent.KEYCODE_DPAD_DOWN -> FOCUS_DOWN
            android.view.KeyEvent.KEYCODE_DPAD_LEFT -> FOCUS_LEFT
            android.view.KeyEvent.KEYCODE_DPAD_RIGHT -> FOCUS_RIGHT
            else -> return super.dispatchKeyEvent(event)
        }
        val from = findFocus()
        if (!isControllerFullyVisible || from == null || from === this) return super.dispatchKeyEvent(event)
        if (from.dispatchKeyEvent(event)) {
            showController()
            return true
        }
        if (event.action == android.view.KeyEvent.ACTION_DOWN) {
            android.view.FocusFinder.getInstance().findNextFocus(this, from, direction)?.requestFocus(direction)
            showController()
        }
        return true
    }
}

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
fun PlayerScreen(model: AppModel, p: Screen.Play) {
    val context = LocalContext.current
    val startMs = remember {
        val st = model.libraryItem(p.id)?.state
        if (st != null && st.video_id == p.videoId && st.timeOffset > 0) st.timeOffset else 0L
    }
    val player = remember {
        val http = OkHttpDataSource.Factory(Net.client)
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(15_000, 30_000, 1_500, 3_000)
            .setTargetBufferBytes(24 * 1024 * 1024)
            .build()
        ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
            .setLoadControl(load)
            .build().apply {
                setMediaItem(MediaItem.fromUri(p.url), startMs)
                prepare()
                playWhenReady = true
            }
    }
    DisposableEffect(Unit) {
        val save = { model.saveProgress(p, player.currentPosition, player.duration.coerceAtLeast(0)) }
        val listener = object : androidx.media3.common.Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) { if (!isPlaying) save() }
        }
        player.addListener(listener)
        onDispose { save(); player.removeListener(listener); player.release() }
    }
    // A killed app or a power cut keeps at most the last minute: pause and close save as well.
    LaunchedEffect(Unit) {
        while (true) {
            kotlinx.coroutines.delay(60_000)
            if (player.isPlaying) model.saveProgress(p, player.currentPosition, player.duration.coerceAtLeast(0))
        }
    }
    AndroidView(
        modifier = Modifier.fillMaxSize().background(Color.Black),
        factory = { ctx -> RemotePlayerView(ctx).apply { this.player = player; keepScreenOn = true; useController = true; controllerShowTimeoutMs = 3500 } },
    )
}

/** The id metahub draws backdrops and logos for (IMDb's), or null for other catalogs' ids. */
internal fun imdbOf(id: String): String? = id.substringBefore(':').takeIf { it.startsWith("tt") }

/** "S2 · E8" for an episode in progress, from its video id ("tt…:2:8"). */
internal fun episodeLabel(item: LibItem): String? {
    val parts = item.state?.video_id?.split(':') ?: return null
    val s = parts.getOrNull(parts.size - 2)?.toIntOrNull() ?: return null
    val e = parts.lastOrNull()?.toIntOrNull() ?: return null
    return if (item.type == "series") "S$s · E$e" else null
}

/**
 * Continue Watching's card as the Mac draws it: the wide picture with the title's logo on it and
 * the progress line along its foot, the episode under it. It lifts on focus like the posters.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun WideCard(item: LibItem, width: androidx.compose.ui.unit.Dp, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "wide")
    val context = LocalContext.current
    val density = androidx.compose.ui.platform.LocalDensity.current
    val tt = imdbOf(item._id)
    val picture = tt?.let { "https://images.metahub.space/background/medium/$it/img" } ?: item.poster
    val logo = tt?.let { "https://images.metahub.space/logo/medium/$it/img" }
    val widthPx = with(density) { (width.toPx() * fx.imageScale).toInt() }
    val request = remember(picture, widthPx, fx.crossfadeMs) {
        coil.request.ImageRequest.Builder(context).data(picture).size(widthPx, widthPx * 9 / 16)
            .transformations(coil.transform.RoundedCornersTransformation(with(density) { 10.dp.toPx() }))
            .allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    var logoFailed by remember(logo) { mutableStateOf(logo == null) }
    Column(Modifier.width(width)) {
        Box(
            Modifier.fillMaxWidth().height(width * 9f / 16f)
                .then(modifier)
                .graphicsLayer { scaleX = lift; scaleY = lift }
                .onFocusChanged { focused = it.isFocused; if (it.isFocused) onFocus() }
                .clickable(onClick = onClick),
        ) {
            AsyncImage(model = request, contentDescription = item.name, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            if (!logoFailed) AsyncImage(
                model = logo, contentDescription = null, contentScale = ContentScale.Fit, alignment = Alignment.BottomStart,
                onError = { logoFailed = true },
                modifier = Modifier.align(Alignment.BottomStart).padding(start = 14.dp, bottom = 16.dp).fillMaxWidth(0.6f).height(width * 0.16f),
            )
            if (item.progress > 0f) {
                Box(Modifier.align(Alignment.BottomStart).padding(horizontal = 14.dp, vertical = 8.dp).fillMaxWidth().height(3.dp).clip(RoundedCornerShape(2.dp)).background(Color(0x66FFFFFF))) {
                    Box(Modifier.fillMaxWidth(item.progress).fillMaxHeight().background(H.light))
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(
            listOfNotNull(item.name.takeIf { logoFailed }, episodeLabel(item)).joinToString("  ·  ").ifBlank { item.name },
            style = H.label.copy(color = if (focused) H.text else H.dim), maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}
