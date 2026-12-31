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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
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

/** Stremio's sign-in, which nobody needs: its email, then its password. */
@Composable
fun LoginScreen(model: AppModel) {
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var named by remember { mutableStateOf(false) }
    val forProfile = model.ownLoginFor?.let { id -> model.profiles.firstOrNull { it.syncId == id }?.name }
    val up = model.screen == Screen.Login
    androidx.activity.compose.BackHandler(up && named) { if (!model.busy) { named = false; model.error = null } }
    StepFrame(model, kept(up, named), if (named) 1 else 0) { second ->
        val here = up && second == named
        val trouble = model.error.takeIf { here }
        val busy = kept(here, model.busy)
        StepColumn {
            if (!second) {
                StepHead(if (forProfile != null) "$forProfile's Stremio account" else "Import from Stremio") {
                    StepText(if (forProfile != null) "Its library and addons stay with $forProfile." else "Optional. Brings in your library, watchlist and addons, and keeps them in step with Stremio.", if (forProfile == null) TwoLines else Modifier)
                }
                val ok = email.isNotBlank()
                StepField(email, "Email", here, ok, Modifier.padding(top = 6.dp).stepPart(2), mail = true, go = { if (ok) { model.error = null; named = true } }) { if (here) { email = it; model.error = null } }
            } else {
                StepHead("What's your Stremio password?") { StepName(email.trim()) { if (here && !busy) { named = false; model.error = null } } }
                StepField(
                    password, "Password", here, password.isNotEmpty(), Modifier.padding(top = 6.dp).stepPart(2), busy, secret = true, last = true,
                    go = { if (password.isNotEmpty()) model.signIn(email, password) },
                ) { if (here) { password = it; model.error = null } }
            }
            StepWord(null, trouble, Modifier.stepPart(3))
        }
    }
}

/** Signs this TV out of Harbor, on a second press as in Settings: one stray press shouldn't undo the sign-in. */
@Composable
internal fun SignOutButton(model: AppModel, modifier: Modifier = Modifier) {
    val twice = rememberTwice()
    FocusButton(twice.label("harbor", "Sign out of Harbor"), modifier) { twice.press("harbor") { model.signOutHarbor() } }
}

/** What went wrong, under what was pressed; nothing at all when nothing did. */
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
internal fun StreamList(model: AppModel, streams: List<Stream>?, title: String, modifier: Modifier = Modifier, coming: Boolean = false) {
    val fx = LocalFx.current
    val first = remember { FocusRequester() }
    val list = rememberLazyListState()
    val keys = remember(streams) { streamKeys(streams.orEmpty()) }
    // Better ones come in while the list is up. Until the remote is used the focus is on the first, the best
    // so far; after that it stays with its source, and the list grows around it.
    val hand = remember { Hand() }
    remember(keys) { hand.took(keys) }
    HoldRow(list, keys) { hand.on.takeIf { hand.moved } }
    LaunchedEffect(keys) {
        if (keys.isEmpty() || hand.moved && hand.on in keys) return@LaunchedEffect
        hand.moved = false
        list.scrollToItem(0)
        repeat(3) { if (runCatching { first.requestFocus() }.isSuccess) return@LaunchedEffect; androidx.compose.runtime.withFrameNanos { } }
    }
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
        streams.isEmpty() && model.nobodyToAsk -> EmptyNote(
            androidx.compose.material.icons.Icons.Outlined.Info, "No sources",
            if (model.kid) "Nothing here can play this title yet." else "Harbor has no streaming source to ask yet. This profile's addons are set up from the primary one.", Modifier.padding(top = 40.dp),
        )
        streams.isEmpty() -> EmptyNote(androidx.compose.material.icons.Icons.Outlined.Info, "No sources", "None of your addons has a stream for this title.", Modifier.padding(top = 40.dp))
        // Room round the rows for the focused one's lift and shadow, inside the list's own edges.
        else -> LazyColumn(
            // A press, too, is meant for the row it went down on.
            modifier.onPreviewKeyEvent { if (it.type == KeyEventType.KeyDown) hand.moved = true; false },
            state = list, verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = androidx.compose.foundation.layout.PaddingValues(start = 6.dp, end = 6.dp, top = 8.dp, bottom = 24.dp),
        ) {
            // Moved only: the list's own fade draws a row on a sheet of its size, which cuts its lift, shadow and corners.
            fun LazyItemScope.settling() = Modifier.animateItem(null, tween(fx.fadeInMs + 120, easing = Settle), null)
            items(streams.size, key = { keys[it] }) { i ->
                val s = streams[i]
                val mods = settling().then(fadesIn(remember { hand.isNew(keys[i]) })).onFocusChanged { if (it.isFocused) hand.on = keys[i] }.then(if (i == 0) Modifier.focusRequester(first) else Modifier)
                StreamRow(s, listOfNotNull("BEST FOR THIS TV".takeIf { i == 0 && s.playable }, lastPlayedMark(s, streams, last, lastFor)), mods) {
                    s.url?.let { url ->
                        // Progress is saved under the library's own id, even when the meta came from another id.
                        val d = model.stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
                        val video = model.streamsFor ?: d?.id ?: ""
                        model.push(Screen.Play(url, title, d?.type ?: "movie", d?.let { model.playIdOf(it, video) } ?: "", d?.name ?: title, d?.poster, video, s.addon, s.bingeGroup))
                    }
                }
            }
            // An addon hasn't answered yet: there may be more.
            if (coming) item(key = "coming") { Box(settling().then(fadesIn(true)).fillMaxWidth().height(68.dp).shimmer()) }
        }
    }
}

/** Where the remote is in a list that still grows, and whether somebody has used it there. Read as things happen: it draws nothing. */
private class Hand {
    var on: String? = null
    var moved = false
    private var known = emptySet<String>()
    private var fresh = emptySet<String>()
    private var at = 0L

    fun took(keys: List<String>) {
        fresh = if (known.isEmpty()) emptySet() else keys.toSet() - known
        known = keys.toSet()
        at = android.os.SystemClock.uptimeMillis()
    }

    /** Came in just now, among others that were there: one scrolled to later is no news. */
    fun isNew(key: String): Boolean = key in fresh && android.os.SystemClock.uptimeMillis() - at < 500
}

/** Comes up from nothing where it is `new`; drawn in place, so nothing round it is cut. */
@Composable
private fun fadesIn(new: Boolean): Modifier {
    if (!new) return Modifier
    val fx = LocalFx.current
    val shown = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(Unit) { shown.animateTo(1f, tween(fx.fadeInMs + 120)) }
    return Modifier.graphicsLayer { alpha = shown.value; compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha }
}

/** The row `held` names stays where it is on the screen while others come in above and below it. */
@Composable
internal fun HoldRow(list: LazyListState, keys: List<String>, held: () -> String?) {
    val had = remember { arrayOf(keys) }
    // Between the new rows and their layout, so the list never shows the row anywhere else.
    androidx.compose.runtime.SideEffect {
        if (had[0] == keys) return@SideEffect
        had[0] = keys
        val key = held() ?: return@SideEffect
        val at = keys.indexOf(key)
        val row = list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == key }
        if (at >= 0 && row != null) list.requestScrollToItem(at, -row.offset)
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
 * Continue Watching's card as the Mac draws it: the wide picture with the title's logo on it and
 * the progress line along its foot, the episode under it. It lifts on focus like the posters.
 * `newCount`: episodes out since the show was last watched, counted in the corner as on the Mac.
 */
@Composable
internal fun WideCard(item: LibItem, width: androidx.compose.ui.unit.Dp, modifier: Modifier, onFocus: () -> Unit, newCount: Int = 0, still: String? = null, due: String? = null, onClick: () -> Unit) {
    val tt = imdbOf(item._id)
    WideTile(
        picture = still ?: tt?.let { "https://images.metahub.space/background/medium/$it/img" } ?: Arts[item._id]?.background ?: item.poster,
        logo = logoOf(item._id),
        name = item.name, label = episodeLabel(item) ?: timeLeft(item), progress = item.progress,
        badge = due ?: newCount.takeIf { it > 0 }?.let { "+$it" },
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
