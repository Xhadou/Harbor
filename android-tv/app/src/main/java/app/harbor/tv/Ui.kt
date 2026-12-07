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
            val forProfile = model.ownLoginFor?.let { id -> model.profiles.firstOrNull { it.syncId == id }?.name }
            Text(
                if (forProfile != null) "Sign in to $forProfile's own Stremio account. Its library and addons stay with this profile."
                else "Sign in with your Stremio account to bring your library and Continue Watching.",
                style = H.body,
            )
        }
        Column(Modifier.weight(1f).padding(start = 48.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Field("Email", email, false, ImeAction.Next, Modifier.focusRequester(first)) { email = it }
            Field("Password", password, true, ImeAction.Done, Modifier) { password = it }
            model.error?.let { Text(it, style = H.body.copy(color = Color(0xFFFF8A80))) }
            FocusButton(if (model.busy) "Signing in…" else "Sign in", Modifier.fillMaxWidth()) {
                model.signIn(email, password)
            }
            if (!model.harbor.signedIn && model.ownLoginFor == null) FocusButton("Use my Harbor profiles", Modifier.fillMaxWidth()) { model.push(Screen.HarborLogin) }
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
internal fun StreamList(model: AppModel, streams: List<Stream>?, title: String, modifier: Modifier = Modifier) {
    val first = remember { FocusRequester() }
    LaunchedEffect(streams) { if (!streams.isNullOrEmpty()) runCatching { first.requestFocus() } }
    when {
        streams == null -> Text("Finding streams…", style = H.body)
        streams.isEmpty() -> Text("No streams from your addons for this title.", style = H.body)
        else -> LazyColumn(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(streams.size) { i ->
                val s = streams[i]
                StreamRow(s, if (i == 0) Modifier.focusRequester(first) else Modifier) {
                    s.url?.let { url ->
                        // Progress is saved under the library's own id, even when the meta came from another id.
                        val d = model.stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
                        model.push(Screen.Play(url, title, d?.type ?: "movie", d?.id ?: "", d?.name ?: title, d?.poster, model.streamsFor ?: d?.id ?: "", s.addon, s.bingeGroup))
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
 * `newCount`: episodes out since the show was last watched, counted in the corner as on the Mac.
 */
@Composable
internal fun WideCard(item: LibItem, width: androidx.compose.ui.unit.Dp, modifier: Modifier, onFocus: () -> Unit, newCount: Int = 0, onClick: () -> Unit) {
    val tt = imdbOf(item._id)
    WideTile(
        picture = tt?.let { "https://images.metahub.space/background/medium/$it/img" } ?: item.poster,
        logo = tt?.let { "https://images.metahub.space/logo/medium/$it/img" },
        name = item.name, label = episodeLabel(item), progress = item.progress,
        badge = newCount.takeIf { it > 0 }?.let { "+$it" },
        width = width, modifier = modifier, onFocus = onFocus, onClick = onClick,
    )
}

/** An episode: its own still where it has one, the show's logo on it, `badge` ("New", a day) in the corner. */
@Composable
internal fun NewEpisodeCard(ep: NewEpisode, width: androidx.compose.ui.unit.Dp, modifier: Modifier, onFocus: () -> Unit, badge: String = "New", still: Boolean = true, onClick: () -> Unit) {
    val tt = imdbOf(ep.seriesId)
    WideTile(
        // An episode not out yet has a still listed that isn't there: the show's backdrop instead.
        picture = ep.still?.takeIf { still } ?: tt?.let { "https://images.metahub.space/background/medium/$it/img" } ?: ep.poster,
        logo = tt?.let { "https://images.metahub.space/logo/medium/$it/img" },
        name = ep.seriesName, label = "S${ep.season} · E${ep.episode}  ${ep.title}", progress = 0f, badge = badge,
        width = width, modifier = modifier, onFocus = onFocus, onClick = onClick,
    )
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun WideTile(
    picture: String?, logo: String?, name: String, label: String?, progress: Float, badge: String?,
    width: androidx.compose.ui.unit.Dp, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "wide")
    val context = LocalContext.current
    val density = androidx.compose.ui.platform.LocalDensity.current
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
            AsyncImage(model = request, contentDescription = name, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            if (!logoFailed) AsyncImage(
                model = logo, contentDescription = null, contentScale = ContentScale.Fit, alignment = Alignment.BottomStart,
                onError = { logoFailed = true },
                modifier = Modifier.align(Alignment.BottomStart).padding(start = 14.dp, bottom = 16.dp).fillMaxWidth(0.6f).height(width * 0.16f),
            )
            if (progress > 0f) {
                Box(Modifier.align(Alignment.BottomStart).padding(horizontal = 14.dp, vertical = 8.dp).fillMaxWidth().height(3.dp).clip(RoundedCornerShape(2.dp)).background(Color(0x66FFFFFF))) {
                    Box(Modifier.fillMaxWidth(progress).fillMaxHeight().background(H.light))
                }
            }
            badge?.let {
                Text(
                    it, style = H.label.copy(color = H.onLight, fontSize = 13.sp_()),
                    modifier = Modifier.align(Alignment.TopEnd).padding(10.dp).background(H.light, RoundedCornerShape(6.dp)).padding(horizontal = 8.dp, vertical = 2.dp),
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(
            listOfNotNull(name.takeIf { logoFailed }, label).joinToString("  ·  ").ifBlank { name },
            style = H.label.copy(color = if (focused) H.text else H.dim), maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}
