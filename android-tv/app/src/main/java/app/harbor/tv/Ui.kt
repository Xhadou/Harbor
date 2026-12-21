package app.harbor.tv

import androidx.compose.ui.text.font.FontWeight
import androidx.compose.material.icons.outlined.Info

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
import androidx.compose.foundation.layout.widthIn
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
    val forProfile = model.ownLoginFor?.let { id -> model.profiles.firstOrNull { it.syncId == id }?.name }
    SignInPage(
        if (forProfile != null) "$forProfile's Stremio account" else "Sign in to Stremio",
        if (forProfile != null) "Its library and addons stay with $forProfile." else "Optional. It brings your library, addons and Continue Watching.",
        model, first,
    ) {
        Field("Email", email, false, ImeAction.Next, Modifier.focusRequester(first)) { email = it }
        Field("Password", password, true, ImeAction.Done, Modifier) { password = it }
        SignInError(model.error)
        FocusButton(if (model.busy) "Signing in…" else "Sign in", Modifier.fillMaxWidth(), primary = true) { model.signIn(email, password) }
        // Nothing is under this page for a profile without a Stremio login: these are the ways out.
        if (model.ownLoginFor == null && model.stack.size == 1) {
            FocusButton("Continue without Stremio", Modifier.fillMaxWidth()) { model.continueWithoutStremio() }
            // Who's watching also has signing out of Harbor.
            FocusButton("Switch profile", Modifier.fillMaxWidth()) { model.switchProfile() }
        }
    }
}

/** Signs this TV out of Harbor, on a second press as in Settings: one stray press shouldn't undo the sign-in. */
@Composable
internal fun SignOutButton(model: AppModel, modifier: Modifier = Modifier) {
    val twice = rememberTwice()
    FocusButton(twice.label("harbor", "Sign out of Harbor"), modifier) { twice.press("harbor") { model.signOutHarbor() } }
}

/** The light behind the sign-in pages: Who's watching's glow, before there is a profile to colour it. */
private val SignInGlow = Color(0xFF4A78C8)

/**
 * A sign-in page, laid out as Who's watching is: the room lit by a soft glow, Harbor's name at
 * the top left, and in the middle what it is for, then its fields and buttons in one narrow
 * column, so the remote goes straight down them.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun SignInPage(title: String, note: String, model: AppModel, first: FocusRequester, content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
    ProfileGlow(SignInGlow)
    Text(
        "Harbor", style = H.headline.copy(color = H.text.copy(alpha = 0.55f), fontWeight = androidx.compose.ui.text.font.FontWeight.Bold),
        modifier = Modifier.padding(start = PageEdge, top = 36.dp).arrive(Unit, 0),
    )
    Column(Modifier.fillMaxSize().padding(horizontal = 96.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(title, style = H.display.copy(fontSize = 40.sp_()), textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.arrive(Unit, 0))
        Spacer(Modifier.height(10.dp))
        Text(
            note, style = H.body.copy(color = H.text.copy(alpha = 0.68f)), textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            modifier = Modifier.widthIn(max = 560.dp).arrive(Unit, 1),
        )
        Spacer(Modifier.height(34.dp))
        Column(Modifier.width(420.dp).arrive(Unit, 2), verticalArrangement = Arrangement.spacedBy(14.dp), content = content)
        UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(top = 32.dp))
    }
}

/** What went wrong signing in, under the fields; nothing at all when nothing did. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun SignInError(error: String?) {
    if (error != null) Text(error, style = H.body.copy(color = Color(0xFFFF8A80)), textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.fillMaxWidth())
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
        // Focus lifts the field and lights it; editing turns it to a quiet well with the caret in it,
        // so "on it" and "typing in it" are told apart from the sofa without an outline.
        modifier.fillMaxWidth()
            .controlLift(focused && !editing, by = 0.35f)
            .background(if (editing) H.surface else if (focused) Color.White.copy(alpha = 0.26f) else H.glass, RoundedCornerShape(12.dp))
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

/** A poster with its name under it, for grids. */
@Composable
internal fun PosterCard(title: String, poster: String?, progress: Float, width: androidx.compose.ui.unit.Dp, modifier: Modifier = Modifier, onFocus: () -> Unit, onClick: () -> Unit) =
    PosterTile(title, poster, width, modifier, label = true, progress = progress, onFocus = onFocus, onClick = onClick)

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun StreamList(model: AppModel, streams: List<Stream>?, title: String, modifier: Modifier = Modifier) {
    val first = remember { FocusRequester() }
    LaunchedEffect(streams) { if (!streams.isNullOrEmpty()) runCatching { first.requestFocus() } }
    // Read as the list comes: what it is for is gone while the list slides away.
    val (last, lastFor) = remember(streams) {
        val d = model.stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
        val video = model.streamsFor
        (if (d != null && video != null) model.lastSource(d, video) else null) to video
    }
    when {
        streams == null -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            // Placeholders the shape of the rows to come, while the addons answer.
            repeat(5) { Box(Modifier.fillMaxWidth().height(68.dp).shimmer()) }
        }
        streams.isEmpty() -> EmptyNote(androidx.compose.material.icons.Icons.Outlined.Info, "No sources", "None of your addons has a stream for this title.", Modifier.padding(top = 40.dp))
        // Room round the rows for the focused one's lift and shadow, inside the list's own edges.
        else -> LazyColumn(modifier, verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = androidx.compose.foundation.layout.PaddingValues(start = 6.dp, end = 6.dp, top = 8.dp, bottom = 24.dp)) {
            items(streams.size) { i ->
                val s = streams[i]
                StreamRow(s, listOfNotNull("BEST FOR THIS TV".takeIf { i == 0 && s.playable }, lastPlayedMark(s, streams, last, lastFor)), if (i == 0) Modifier.focusRequester(first) else Modifier) {
                    s.url?.let { url ->
                        // Progress is saved under the library's own id, even when the meta came from another id.
                        val d = model.stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
                        val video = model.streamsFor ?: d?.id ?: ""
                        model.push(Screen.Play(url, title, d?.type ?: "movie", d?.let { model.playIdOf(it, video) } ?: "", d?.name ?: title, d?.poster, video, s.addon, s.bingeGroup))
                    }
                }
            }
        }
    }
}

/**
 * One source: its resolution in a block on the left; then where it comes from, what it carries
 * (HDR, Atmos, codec) as small badges, the file's own name quietly under them; on the right its
 * size and seeders, and "Instant" where a debrid service already holds it. [marks] stand over it:
 * the first, ranked best for this TV, says so, as does the one last played.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun StreamRow(s: Stream, marks: List<String>, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val tags = remember(s) { streamTags(s.name, s.detail) }
    val fill = androidx.compose.animation.animateColorAsState(if (focused) H.light else androidx.compose.ui.graphics.Color.White.copy(alpha = 0.06f), androidx.compose.animation.core.tween(fx.liftMs), label = "streamFill")
    val fg = if (focused) H.onLight else H.text
    val dim = if (focused) H.onLight.copy(alpha = 0.62f) else H.dim
    Row(
        modifier.fillMaxWidth()
            .controlLift(focused, by = 0.25f)
            .roundFill(fill, 14.dp)
            .onFocusChanged { focused = it.isFocused }
            .clickable(enabled = s.playable, interactionSource = null, indication = null, onClick = onClick)
            .padding(start = 12.dp, end = 16.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // The resolution, large: the first thing anyone choosing a source looks for.
        Box(
            Modifier.width(62.dp).height(44.dp)
                .background(if (focused) H.onLight.copy(alpha = 0.08f) else androidx.compose.ui.graphics.Color(0x14FFFFFF), RoundedCornerShape(9.dp)),
            contentAlignment = Alignment.Center,
        ) {
            Text(tags.resolution, style = H.label.copy(color = fg, fontSize = if (tags.resolution.length > 3) 14.sp_() else 17.sp_(), fontWeight = FontWeight.Bold), maxLines = 1)
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            if (marks.isNotEmpty()) Text(
                marks.joinToString("  ·  "), maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = H.caption.copy(color = fg, fontSize = 10.sp_(), fontWeight = FontWeight.Bold, letterSpacing = androidx.compose.ui.unit.TextUnit(1.2f, androidx.compose.ui.unit.TextUnitType.Sp)),
                modifier = Modifier.padding(bottom = 2.dp),
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(streamSource(s.name) + if (s.playable) "" else " · torrent, not supported yet", style = H.label.copy(color = fg, fontSize = 15.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
                tags.badges.forEach { b ->
                    Spacer(Modifier.width(6.dp))
                    Text(
                        b, maxLines = 1, softWrap = false,
                        style = H.caption.copy(color = fg.copy(alpha = 0.86f), fontSize = 11.sp_(), fontWeight = FontWeight.SemiBold),
                        modifier = Modifier.background(fg.copy(alpha = 0.13f), RoundedCornerShape(4.dp)).padding(horizontal = 5.dp, vertical = 1.dp),
                    )
                }
            }
            Spacer(Modifier.height(3.dp))
            Text(s.detail.lineSequence().firstOrNull().orEmpty(), style = H.body.copy(color = dim, fontSize = 13.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(12.dp))
        Column(horizontalAlignment = Alignment.End) {
            if (tags.instant) Text(
                "Instant", maxLines = 1,
                style = H.caption.copy(color = if (focused) H.onLight else androidx.compose.ui.graphics.Color(0xFF7EE2A8), fontSize = 12.sp_(), fontWeight = FontWeight.Bold),
            )
            val facts = listOfNotNull(tags.size, tags.seeders?.let { "$it seeders" }).joinToString("  ·  ")
            if (facts.isNotEmpty()) Text(facts, style = H.caption.copy(color = dim, fontSize = 12.sp_()), maxLines = 1)
        }
    }
}

/**
 * What was found for a title the library keeps by another catalog's id (`tmdb:…`, `kitsu:…`):
 * its IMDb id where it has one, else its own wide picture and logo. Without it such a title has
 * no backdrop behind the rows and no logo on its card.
 */
internal data class Art(val imdb: String?, val background: String?, val logo: String?)
internal val Arts = androidx.compose.runtime.mutableStateMapOf<String, Art>()

/** The id metahub draws backdrops and logos for (IMDb's): the id itself, or the one found for it. */
internal fun imdbOf(id: String): String? = id.substringBefore(':').takeIf { it.startsWith("tt") } ?: Arts[id]?.imdb

/** "1 h 12 min left" for a film part-way through. */
internal fun timeLeft(item: LibItem): String? {
    val st = item.state ?: return null
    if (st.duration <= 0 || st.timeOffset <= 0) return null
    val min = ((st.duration - st.timeOffset) / 60_000).toInt().coerceAtLeast(1)
    return if (min >= 60) "${min / 60} h ${min % 60} min left" else "$min min left"
}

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
        picture = tt?.let { "https://images.metahub.space/background/medium/$it/img" } ?: Arts[item._id]?.background ?: item.poster,
        logo = logoOf(item._id),
        name = item.name, label = episodeLabel(item) ?: timeLeft(item), progress = item.progress,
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
        picture = ep.still?.takeIf { still } ?: tt?.let { "https://images.metahub.space/background/medium/$it/img" } ?: Arts[ep.seriesId]?.background ?: ep.poster,
        logo = logoOf(ep.seriesId),
        name = ep.seriesName, label = "S${ep.season} · E${ep.episode}" + (ep.title.takeIf { it.isNotBlank() && !Regex("(?i)episode \\d+").matches(it.trim()) }?.let { "  $it" } ?: ""), progress = 0f, badge = badge,
        width = width, modifier = modifier, onFocus = onFocus, onClick = onClick,
    )
}

@Composable
private fun WideTile(
    picture: String?, logo: String?, name: String, label: String?, progress: Float, badge: String?,
    width: androidx.compose.ui.unit.Dp, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit,
) = LandscapeTile(picture, logo, name, label, progress, badge, width, modifier, onFocus, onClick)
