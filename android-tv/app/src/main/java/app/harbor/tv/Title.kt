package app.harbor.tv

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.transform.RoundedCornersTransformation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The title page's side margin: the Mac's `px-12`. */
private val TitleEdge = 56.dp

/**
 * A title's page, as the Mac draws it (views/detail.tsx on macOS): the backdrop across most of
 * the screen with the trailer over it, the logo, the facts as pills, Play (or Resume), Watchlist
 * and Trailer; under it the synopsis and, for a series, its episodes. Choosing a source slides
 * in from the right over the page, and the Trailer button plays the trailer full screen.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalComposeUiApi::class, ExperimentalFoundationApi::class)
@Composable
fun DetailScreen(model: AppModel, d: Screen.Detail) {
    val meta = model.meta
    val fx = LocalFx.current
    val playFocus = remember { FocusRequester() }
    val trailerFocus = remember { FocusRequester() }
    // What opened the sources, so closing them puts focus back on it.
    var opener by remember { mutableStateOf<FocusRequester?>(null) }
    var trailerOpen by remember { mutableStateOf(false) }
    // Focus in the rows under the episodes, where the hero is scrolled away.
    var below by remember { mutableStateOf(false) }
    val picking = model.streamsFor != null

    LaunchedEffect(meta?.id) {
        if (meta == null || picking) return@LaunchedEffect
        // Coming back from a More Like This title, its card takes focus itself (below).
        if (model.relatedReturn[d.id] != null) return@LaunchedEffect
        runCatching { playFocus.requestFocus() }
    }
    // Closing the sources or the trailer puts focus back on what opened them.
    var overlaid by remember { mutableStateOf(false) }
    LaunchedEffect(picking, trailerOpen) {
        if (picking || trailerOpen) overlaid = true
        else if (overlaid && meta != null) { overlaid = false; runCatching { (opener ?: playFocus).requestFocus() } }
    }

    val lib = model.libraryItem(d.id) ?: meta?.imdb_id?.let(model::libraryItem)
    val episodes = meta?.videos.orEmpty().filter { it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
    val series = meta != null && meta.type != "movie" && episodes.isNotEmpty()
    // Where Play goes: the episode last played; else the first one not yet watched.
    val lastPlayed = (d.resumeVideo ?: lib?.state?.video_id)?.let { v -> episodes.firstOrNull { it.id == v } }
    val next = lastPlayed ?: episodes.firstOrNull { "${it.season}:${it.episode}" !in model.watchedEpisodes } ?: episodes.firstOrNull()

    Box(Modifier.fillMaxSize().background(H.bg)) {
        CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides PageScroll) {
            Column(
                // A scrolling container is a focus target of its own, which a press could land
                // on and leave nothing lit: only what is on the page takes focus.
                Modifier.fillMaxSize().focusProperties { canFocus = false }.verticalScroll(rememberScrollState()),
            ) {
                TitleHero(d, meta, paused = picking || trailerOpen || below || Previews.playing) {
                    Pills(meta, watched = meta?.type == "movie" && model.movieWatched, model)
                    Spacer(Modifier.height(32.dp))
                    if (meta != null) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        // A new episode opened from Home is played from its start, not resumed.
                        val resuming = lastPlayed != null && (d.resumeVideo == null || d.resumeVideo == lib?.state?.video_id)
                        val label = when {
                            series && lastPlayed != null -> "${if (resuming) "Resume" else "Play"} S${lastPlayed.season}:E${lastPlayed.episode}"
                            else -> "Play"
                        }
                        TitleButton(label, Icons.Filled.PlayArrow, primary = true, Modifier.focusRequester(playFocus)) {
                            opener = playFocus
                            if (series && next != null) model.loadStreams(meta.type, next.id)
                            else model.loadStreams(meta.type, meta.imdb_id ?: meta.id)
                        }
                        TitleButton(
                            if (model.inLibrary) "In Watchlist" else "Add to Watchlist",
                            if (model.inLibrary) Icons.Filled.Check else Icons.Outlined.Add,
                            primary = false, Modifier,
                        ) { model.toggleLibrary() }
                        // A trailer is played only where the tier plays them, as the owner chose.
                        if (fx.trailerHeight > 0 && meta.trailerStreams.isNotEmpty()) {
                            TitleButton("Trailer", Icons.Outlined.Movie, primary = false, Modifier.focusRequester(trailerFocus)) {
                                opener = trailerFocus
                                trailerOpen = true
                            }
                        }
                    }
                }
                Column(Modifier.padding(start = TitleEdge, end = TitleEdge, top = 8.dp)) {
                    meta?.description?.takeIf { it.isNotBlank() }?.let { Synopsis(it) }
                    if (series && meta != null) {
                        Spacer(Modifier.height(40.dp))
                        Episodes(model, meta, episodes, start = next, lib = lib) { v, from ->
                            opener = from
                            model.loadStreams(meta.type, v.id)
                        }
                    }
                }
                // Below the episodes, as the Mac orders its rails: the cast, then More Like This.
                // With focus down here the hero is out of sight, so its trailer rests.
                Column(Modifier.onFocusChanged { below = it.hasFocus }.padding(bottom = 56.dp)) {
                    val extras = model.extras?.takeIf { meta != null }
                    val cast = extras?.cast?.takeIf { it.isNotEmpty() }
                        ?: meta?.cast.orEmpty().map { CastMember(it, "", null) }
                    if (cast.isNotEmpty()) {
                        Spacer(Modifier.height(36.dp))
                        TitleRow("Cast · ${cast.size.coerceAtMost(MaxCast)}") {
                            items(cast.size.coerceAtMost(MaxCast)) { i ->
                                val c = cast[i]
                                CastCard(c) { c.id?.let { model.openPerson(Screen.Person(it, c.name, c.photo)) } }
                            }
                        }
                    }
                    val related = extras?.related.orEmpty()
                    if (related.isNotEmpty()) {
                        Spacer(Modifier.height(28.dp))
                        val width = cardWidth()
                        val start = related.indexOfFirst { it.id == model.relatedReturn[d.id] }
                        TitleRow("More Like This", startIndex = start) {
                            items(related, key = { it.id }) { m ->
                                val me = remember { FocusRequester() }
                                // Back from this card's title: focus lands on it again, as on the Mac.
                                if (m.id == model.relatedReturn[d.id] && model.stack.lastOrNull() == d) LaunchedEffect(Unit) {
                                    model.relatedReturn.remove(d.id)
                                    runCatching { me.requestFocus() }.onFailure { runCatching { playFocus.requestFocus() } }
                                }
                                PreviewCard(m, width, Modifier.focusRequester(me).holdMenu(model) { posterMenu(model, m, it) }, onFocus = {}) {
                                    model.relatedReturn[d.id] = m.id
                                    model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                                }
                            }
                        }
                    }
                }
            }
        }

        SourcesPanel(model, d, visible = picking)
        if (trailerOpen && meta != null) TrailerScreen(meta) { trailerOpen = false }
    }
}

/**
 * The top of the page: 78% of the screen, as the Mac's `78vh`. Until the backdrop arrives the
 * poster stands in as a soft wash of colour (`TitleHeroWash`), so the page never opens onto an
 * empty dark box. Coming back up to the buttons brings the whole of it back into view.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TitleHero(d: Screen.Detail, meta: Meta?, paused: Boolean, below: @Composable () -> Unit) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val height = (LocalConfiguration.current.screenHeightDp * 0.78f).dp
    val whole = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    val backdrop = meta?.background ?: imdbOf(d.id)?.let { "https://images.metahub.space/background/medium/$it/img" }
    var drawn by remember { mutableStateOf(false) }
    var washGone by remember { mutableStateOf(false) }
    LaunchedEffect(drawn) { if (drawn) { delay(fx.crossfadeMs + 120L); washGone = true } }

    Box(
        Modifier.fillMaxWidth().height(height).bringIntoViewRequester(whole)
            .onFocusChanged { if (it.hasFocus) scope.launch { whole.bringIntoView() } },
    ) {
        // A poster a few pixels across, stretched: blurred for free, which Lite's GPU can afford.
        if (!washGone && d.poster != null) {
            val wash = remember(d.poster) { ImageRequest.Builder(context).data(d.poster).size(12, 18).allowHardware(true).build() }
            AsyncImage(wash, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.55f)
        }
        if (backdrop != null) {
            val request = remember(backdrop) { ImageRequest.Builder(context).data(backdrop).allowHardware(true).crossfade(fx.crossfadeMs).build() }
            AsyncImage(
                request, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop,
                alpha = if (fx.backdropGradients) 1f else 0.5f,
                onSuccess = { drawn = true },
            )
        }
        var trailerOn by remember { mutableStateOf(false) }
        if (meta != null) key(meta.id) { TrailerLayer(meta, waitMs = 1_500, paused = paused) { trailerOn = it } }
        // A trailer's burnt-in captions sit in its lowest third, right behind the pills and buttons,
        // and read through the backdrop's shade. While one plays, its foot fades fully into the page;
        // the shade comes and goes with the trailer, so the backdrop keeps the Mac's look.
        val captionShade by animateFloatAsState(if (trailerOn) 1f else 0f, tween(fx.crossfadeMs * 2), label = "captionShade")
        if (captionShade > 0f) Box(
            Modifier.fillMaxSize()
                .graphicsLayer { alpha = captionShade; compositingStrategy = CompositingStrategy.ModulateAlpha }
                .background(Brush.verticalGradient(0.48f to Color.Transparent, 0.64f to H.bg.copy(alpha = 0.85f), 0.72f to H.bg)),
        )
        if (fx.backdropGradients) {
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Transparent, 0.55f to H.bg.copy(alpha = 0.55f), 1f to H.bg)))
            Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to H.bg.copy(alpha = 0.85f), 0.5f to H.bg.copy(alpha = 0.35f), 1f to Color.Transparent)))
        }
        // Lite's GPU can't afford gradients over the whole picture, but its foot still fades into
        // the page: a band a fifth of the height, not a hard edge under the buttons.
        else Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(height * 0.2f).background(Brush.verticalGradient(0f to Color.Transparent, 1f to H.bg)))
        Column(Modifier.align(Alignment.BottomStart).padding(start = TitleEdge, end = TitleEdge, bottom = 40.dp)) {
            TitlePlate(d.name, meta?.logo ?: imdbOf(d.id)?.let { "https://images.metahub.space/logo/medium/$it/img" })
            Spacer(Modifier.height(24.dp))
            below()
        }
    }
}

/**
 * The logo, or the name in large type where there is none (the Mac's `TitlePlate`). The name
 * waits a moment before showing, so a logo that is on its way doesn't flash the name first.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TitlePlate(name: String, logo: String?) {
    val fx = LocalFx.current
    val context = LocalContext.current
    var ready by remember(logo) { mutableStateOf(false) }
    var failed by remember(logo) { mutableStateOf(false) }
    var settled by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(700); settled = true }
    val words = (logo == null || failed) && settled
    val logoAlpha = animateFloatAsState(if (ready && !failed) 1f else 0f, tween(fx.fadeInMs * 2), label = "logo")
    val nameAlpha = animateFloatAsState(if (words) 1f else 0f, tween(fx.fadeInMs * 2), label = "name")
    Box(Modifier.heightIn(min = 112.dp).widthIn(max = 640.dp), contentAlignment = Alignment.BottomStart) {
        if (words || nameAlpha.value > 0f) {
            Text(
                name, style = H.title.copy(fontSize = 56.sp_(), lineHeight = 58.sp_(), fontWeight = FontWeight.Medium),
                maxLines = 2, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.graphicsLayer { alpha = nameAlpha.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
            )
        }
        if (logo != null && !failed) {
            val request = remember(logo) { ImageRequest.Builder(context).data(logo).size(880, 248).allowHardware(true).build() }
            AsyncImage(
                request, name,
                Modifier.heightIn(max = 112.dp).widthIn(max = 420.dp)
                    .graphicsLayer { alpha = logoAlpha.value; compositingStrategy = CompositingStrategy.ModulateAlpha },
                contentScale = ContentScale.Fit, alignment = Alignment.BottomStart,
                onSuccess = { ready = true }, onError = { failed = true },
            )
        }
    }
}

/** The facts as the Mac's pills: year, IMDb rating, runtime, genres, and Watched for a film. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Pills(meta: Meta?, watched: Boolean, model: AppModel) {
    Row(Modifier.height(32.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        if (meta == null) return@Row
        meta.releaseInfo?.takeIf { it.isNotBlank() }?.let { Pill { PillText(it) } }
        meta.imdbRating?.takeIf { it.isNotBlank() }?.let { r -> Pill { ImdbBadge(); Spacer(Modifier.width(6.dp)); PillText(r) } }
        // The Mac's order after IMDb: Rotten Tomatoes, its audience, Letterboxd, Metacritic, Trakt.
        model.ratings[(meta.imdb_id ?: meta.id).substringBefore(':')]?.let { r ->
            if (model.ratingShown("showRtDetail")) r.rtCritics?.let { Pill { PillText("Rotten Tomatoes $it%") } }
            if (model.ratingShown("showRtAudienceDetail")) r.rtAudience?.let { Pill { PillText("Audience $it%") } }
            if (model.ratingShown("showLetterboxdDetail")) r.letterboxd?.let { Pill { PillText("Letterboxd %.1f".format(java.util.Locale.US, it)) } }
            if (model.ratingShown("showMetacriticDetail")) r.metacritic?.let { m ->
                val tint = when { m >= 61 -> Color(0xFF66CC33); m >= 40 -> Color(0xFFFFCC33); else -> Color(0xFFFF0000) }
                Pill { Box(Modifier.size(8.dp).background(tint, RoundedCornerShape(2.dp))); Spacer(Modifier.width(6.dp)); PillText("Metacritic $m") }
            }
            if (model.ratingShown("showTraktDetail")) r.trakt?.let { Pill { PillText("Trakt $it%") } }
        }
        meta.runtime?.takeIf { it.isNotBlank() }?.let { Pill { PillText(it) } }
        meta.genres.take(3).forEach { Pill { PillText(it) } }
        if (watched) Pill { PillText("✓ Watched") }
    }
}

@Composable
private fun Pill(content: @Composable () -> Unit) {
    Row(
        Modifier.background(H.bg.copy(alpha = 0.85f), RoundedCornerShape(50)).padding(horizontal = 13.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) { content() }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PillText(s: String) {
    Text(s, style = H.label.copy(color = H.text.copy(alpha = 0.78f), fontSize = 14.sp_(), fontWeight = FontWeight.Medium), maxLines = 1)
}

/**
 * The Mac's buttons on artwork: Play white, the others glass. Focus fills a button light and
 * lifts it. A button whose words change ("Add to Watchlist" to "In Watchlist") fades from one
 * face to the next and reaches its new width over the same time, as `MacTitleButton` does.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TitleButton(label: String, icon: ImageVector, primary: Boolean, modifier: Modifier, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.6f else 1f, tween(fx.liftMs), label = "titleBtn")
    val shape = RoundedCornerShape(10.dp)
    val fill = when {
        focused -> H.light
        primary -> Color.White.copy(alpha = 0.9f)
        else -> Color.White.copy(alpha = 0.16f)
    }
    val ink = if (focused || primary) H.onLight else H.text
    Row(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .background(fill, shape)
            .then(if (!primary && !focused) Modifier.border(0.5.dp, Color.White.copy(alpha = 0.2f), shape) else Modifier)
            .onFocusChanged { focused = it.isFocused}
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .animateContentSize(tween(fx.liftMs + 40))
            .padding(start = 18.dp, end = 22.dp, top = 11.dp, bottom = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        FadeThrough(label to icon) { (l, i) ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Image(i, null, Modifier.size(22.dp), colorFilter = ColorFilter.tint(ink))
                Spacer(Modifier.width(8.dp))
                Text(l, style = H.label.copy(color = ink, fontSize = 16.sp_()))
            }
        }
    }
}

/**
 * The synopsis: four lines at most, in a measure that reads easily from the sofa. Where it runs
 * longer, "Show more" under it opens the rest, as the Mac's `Synopsis` does; the text grows to
 * its new height rather than jumping to it.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun Synopsis(text: String) {
    val fx = LocalFx.current
    var expanded by remember(text) { mutableStateOf(false) }
    var overflows by remember(text) { mutableStateOf(false) }
    Text(
        text, style = H.body.copy(color = H.text.copy(alpha = 0.72f), fontSize = 17.sp_(), lineHeight = 27.sp_()),
        maxLines = if (expanded) Int.MAX_VALUE else 4, overflow = TextOverflow.Ellipsis,
        onTextLayout = { if (it.hasVisualOverflow) overflows = true },
        modifier = Modifier.widthIn(max = 820.dp).animateContentSize(tween(fx.fadeInMs + 120)),
    )
    if (overflows) {
        Spacer(Modifier.height(10.dp))
        val turn by animateFloatAsState(if (expanded) 180f else 0f, tween(fx.liftMs + 80), label = "showMore")
        var focused by remember { mutableStateOf(false) }
        val seen = remember { BringIntoViewRequester() }
        // The text grows over the chip's own place: once it has, the page follows the chip.
        LaunchedEffect(expanded) { delay(fx.fadeInMs + 160L); if (focused) seen.bringIntoView() }
        Row(
            Modifier.bringIntoViewRequester(seen)
                .background(if (focused) H.light else Color.Transparent, RoundedCornerShape(50))
                .onFocusChanged { focused = it.isFocused }
                .clickable(interactionSource = null, indication = null) { expanded = !expanded }
                .padding(start = 14.dp, end = 10.dp, top = 6.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val ink = if (focused) H.onLight else H.text.copy(alpha = 0.72f)
            FadeThrough(if (expanded) "Show less" else "Show more") { Text(it, style = H.label.copy(color = ink, fontSize = 14.sp_())) }
            Spacer(Modifier.width(4.dp))
            Image(Icons.Filled.KeyboardArrowDown, null, Modifier.size(18.dp).graphicsLayer { rotationZ = turn }, colorFilter = ColorFilter.tint(ink))
        }
    }
}

/** How many of the cast the row holds: a series' cast across every season runs to hundreds. */
private const val MaxCast = 24

/** A row under the episodes, its cards running to the screen's edges as the Mac's rails do. */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun TitleRow(title: String, startIndex: Int = -1, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    Text(title, style = H.label.copy(fontSize = 24.sp_(), fontWeight = FontWeight.Medium), modifier = Modifier.padding(start = TitleEdge))
    Spacer(Modifier.height(6.dp))
    CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
        LazyRow(
            state = rememberLazyListState((startIndex - 1).coerceAtLeast(0)),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            contentPadding = PaddingValues(horizontal = TitleEdge, vertical = 14.dp),
            // Only the cards take focus, never the row itself.
            modifier = Modifier.fillMaxWidth().focusProperties { canFocus = false },
            content = content,
        )
    }
}

/**
 * One of the cast, as the Mac's `CastCard`: the photo, the name, the part they play. Without a
 * photo (or with only Cinemeta's names) their initials stand in. OK opens their page.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun CastCard(c: CastMember, onOpen: () -> Unit) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    var focused by remember { mutableStateOf(false) }
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "cast")
    val width = 104.dp
    val widthPx = with(density) { (width.toPx() * fx.imageScale).toInt() }
    val radius = with(density) { 10.dp.toPx() }
    Column(Modifier.width(width)) {
        Box(
            Modifier.fillMaxWidth().height(width * 1.5f)
                .graphicsLayer { scaleX = lift; scaleY = lift }
                .background(H.surface, RoundedCornerShape(10.dp))
                .onFocusChanged { focused = it.isFocused }
                // Opens their page when TMDB knows them; Cinemeta's bare names only take focus.
                .then(if (c.id != null) Modifier.clickable(onClick = onOpen) else Modifier.focusable()),
            contentAlignment = Alignment.Center,
        ) {
            Text(initials(c.name), style = H.label.copy(color = H.dim, fontSize = 28.sp_()))
            if (c.photo != null) {
                val request = remember(c.photo, widthPx) {
                    ImageRequest.Builder(context).data(c.photo).size(widthPx, widthPx * 3 / 2)
                        .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
                }
                AsyncImage(request, c.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            }
        }
        Spacer(Modifier.height(10.dp))
        Text(c.name, style = H.label.copy(color = if (focused) H.text else H.text.copy(alpha = 0.85f), fontSize = 14.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (c.character.isNotBlank()) Text(c.character, style = H.body.copy(fontSize = 12.sp_(), lineHeight = 16.sp_()), maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

private fun initials(name: String) = name.split(' ').filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1).uppercase() }

/**
 * The series' episodes: the heading with the seasons beside it, as the Mac puts its season
 * menu, then the season's episodes in a row. Changing season fades the row through.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun Episodes(model: AppModel, meta: Meta, all: List<Video>, start: Video?, lib: LibItem?, onPlay: (Video, FocusRequester) -> Unit) {
    val seasons = all.map { it.season }.distinct()
    var season by remember(meta.id) { mutableStateOf(start?.season ?: seasons.first()) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Episodes", style = H.label.copy(fontSize = 24.sp_(), fontWeight = FontWeight.Medium))
        Spacer(Modifier.width(28.dp))
        if (seasons.size > 1) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            seasons.forEach { s -> SeasonChip("Season $s", selected = s == season) { season = s } }
        }
    }
    Spacer(Modifier.height(18.dp))
    FadeThrough(season) { s ->
        val list = all.filter { it.season == s }
        val startIndex = list.indexOfFirst { it.id == start?.id }.coerceAtLeast(0)
        val state = rememberLazyListState(initialFirstVisibleItemIndex = (startIndex - 1).coerceAtLeast(0))
        CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
            LazyRow(
                state = state,
                horizontalArrangement = Arrangement.spacedBy(20.dp),
                contentPadding = PaddingValues(vertical = 12.dp),
                modifier = Modifier.fillMaxWidth().focusProperties { canFocus = false },
            ) {
                items(list.size, key = { list[it].id }) { i ->
                    val v = list[i]
                    val progress = lib?.state?.takeIf { it.video_id == v.id && it.duration > 0 }?.let { it.timeOffset.toFloat() / it.duration } ?: 0f
                    val watched = "${v.season}:${v.episode}" in model.watchedEpisodes
                    EpisodeTile(v, watched, progress, Modifier.holdMenu(model) { episodeMenu(model, meta, v, watched, it) }, onPlay)
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SeasonChip(label: String, selected: Boolean, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val scale by animateFloatAsState(if (focused) 1f + (fx.lift - 1f) * 0.6f else 1f, tween(fx.liftMs), label = "season")
    val fill = when {
        focused -> H.light
        selected -> H.surfaceHi
        else -> Color.Transparent
    }
    Box(
        Modifier.graphicsLayer { scaleX = scale; scaleY = scale }
            .background(fill, RoundedCornerShape(50))
            .onFocusChanged { focused = it.isFocused}
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
    ) {
        Text(label, style = H.label.copy(color = if (focused) H.onLight else if (selected) H.text else H.dim, fontSize = 15.sp_()))
    }
}

/**
 * One episode, as the Mac's episode card: the still with its number, a tick and dimming once
 * watched, the bar of how far it got; then the title, the air date and two lines of overview.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun EpisodeTile(v: Video, watched: Boolean, progress: Float, hold: Modifier, onPlay: (Video, FocusRequester) -> Unit) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val me = remember { FocusRequester() }
    var focused by remember { mutableStateOf(false) }
    val lift by animateFloatAsState(if (focused) fx.lift else 1f, tween(fx.liftMs), label = "episode")
    val width = 248.dp
    val stillHeight = width * 9f / 16f
    val widthPx = with(density) { (width.toPx() * fx.imageScale).toInt() }
    val radius = with(density) { 10.dp.toPx() }
    val still = remember(v.thumbnail, widthPx) {
        ImageRequest.Builder(context).data(v.thumbnail).size(widthPx, widthPx * 9 / 16)
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    Column(Modifier.width(width)) {
        Box(
            Modifier.fillMaxWidth().height(stillHeight)
                .focusRequester(me)
                .graphicsLayer {
                    scaleX = lift; scaleY = lift
                    shadowElevation = if (fx.shadows && focused) 24f else 0f
                    ambientShadowColor = Color.Black; spotShadowColor = Color.Black
                }
                .background(H.surface, RoundedCornerShape(10.dp))
                .onFocusChanged { focused = it.isFocused}
                .then(hold)
                .clickable(interactionSource = null, indication = null) { onPlay(v, me) },
        ) {
            if (v.thumbnail != null) AsyncImage(still, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = if (watched) 0.55f else 1f)
            Text(
                "E${v.episode}", style = H.label.copy(fontSize = 12.sp_()),
                modifier = Modifier.align(Alignment.TopStart).padding(8.dp)
                    .background(H.bg.copy(alpha = 0.95f), RoundedCornerShape(5.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
            )
            if (watched) Text(
                "✓ Watched", style = H.label.copy(color = Color(0xFF4ADE80), fontSize = 11.sp_()),
                modifier = Modifier.align(Alignment.BottomEnd).padding(8.dp)
                    .background(H.bg.copy(alpha = 0.9f), RoundedCornerShape(5.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
            )
            if (progress > 0f && !watched) {
                Box(Modifier.align(Alignment.BottomStart).padding(horizontal = 6.dp).fillMaxWidth().height(3.dp).background(Color(0x8C000000))) {
                    Box(Modifier.fillMaxWidth(progress.coerceIn(0f, 1f)).fillMaxHeight().background(H.light))
                }
            }
        }
        Spacer(Modifier.height(10.dp))
        Text(v.label, style = H.label.copy(color = if (focused) H.text else H.text.copy(alpha = 0.85f), fontSize = 15.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
        airDate(v.released)?.let { Text(it, style = H.body.copy(fontSize = 13.sp_()), maxLines = 1) }
        v.overview?.takeIf { it.isNotBlank() }?.let {
            Spacer(Modifier.height(2.dp))
            Text(it, style = H.body.copy(fontSize = 13.sp_(), lineHeight = 19.sp_(), color = H.dim.copy(alpha = if (focused) 1f else 0.8f)), maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}

private val AirDate = java.time.format.DateTimeFormatter.ofPattern("d MMM yyyy")

private fun airDate(iso: String?): String? = iso?.let {
    runCatching { java.time.OffsetDateTime.parse(it).toLocalDate().format(AirDate) }
        .recoverCatching { _ -> java.time.LocalDate.parse(it.take(10)).format(AirDate) }.getOrNull()
}

/**
 * The sources for what Play or an episode asked for, sliding in over the right of the page.
 * Sliding moves the panel and draws nothing twice, which Lite affords. Back closes it; focus
 * stays in it while it is open.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalComposeUiApi::class)
@Composable
private fun SourcesPanel(model: AppModel, d: Screen.Detail, visible: Boolean) {
    val fx = LocalFx.current
    androidx.activity.compose.BackHandler(enabled = visible) { model.streamsFor = null; model.streams = null }
    // Held while it slides away, so the list doesn't turn into "Finding streams…" on its way out.
    var held by remember { mutableStateOf(model.streams) }
    val open = androidx.compose.runtime.rememberUpdatedState(visible)
    if (visible) held = model.streams
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        AnimatedVisibility(
            visible,
            enter = slideInHorizontally(tween(fx.fadeInMs + 120)) { it },
            exit = slideOutHorizontally(tween(fx.fadeOutMs + 120)) { it },
        ) {
            Column(
                // Opaque: at 97% the page's words read faintly through the list.
                Modifier.fillMaxHeight().fillMaxWidth(0.46f).background(Color(0xFF101214))
                    .focusGroup()
                    // Held only while open: on its way out, focus goes back to what opened it.
                    .focusProperties { exit = { if (open.value) FocusRequester.Cancel else FocusRequester.Default } }
                    .onPreviewKeyEvent { open.value && it.key == Key.DirectionLeft }
                    .padding(horizontal = 36.dp, vertical = 40.dp),
            ) {
                Text("Choose a source", style = H.label.copy(fontSize = 22.sp_(), fontWeight = FontWeight.Medium))
                Spacer(Modifier.height(4.dp))
                Text(sourceSubtitle(model, d), style = H.body, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(20.dp))
                StreamList(model, held, d.name, Modifier.fillMaxWidth())
            }
        }
    }
}

private fun sourceSubtitle(model: AppModel, d: Screen.Detail): String {
    val v = model.meta?.videos?.firstOrNull { it.id == model.streamsFor }
    return if (v != null) "${d.name} · S${v.season}:E${v.episode} ${v.label}" else d.name
}
