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
private val TitleEdge = PageEdge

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

    // Scrolled down to the episodes and rows, the picture sinks behind them, step by step.
    val pageScroll = rememberScrollState()
    val sinkPx = with(LocalDensity.current) { (LocalConfiguration.current.screenHeightDp * 0.45f).dp.toPx() }
    val sunk by remember { androidx.compose.runtime.derivedStateOf { ((pageScroll.value / sinkPx).coerceIn(0f, 1f) * 8f).toInt() / 10f } }
    // The title's picture is the stage's, so it stays put as the page opens over it from a card.
    StageOf(
        meta?.background ?: backdropOf(d.id),
        dim = sunk,
        trailer = meta?.takeIf { it.trailerStreams.isNotEmpty() || imdbOf(it.id) != null },
        trailerWaitMs = 1_500L,
        paused = picking || trailerOpen || below,
    )
    Box(Modifier.fillMaxSize()) {
        CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides PageScroll) {
            Column(
                // A scrolling container is a focus target of its own, which a press could land
                // on and leave nothing lit: only what is on the page takes focus.
                Modifier.fillMaxSize().focusProperties { canFocus = false }.verticalScroll(pageScroll),
            ) {
                val seasons = episodes.map { it.season }.distinct().size
                val eyebrow = when {
                    meta == null -> null
                    series -> if (seasons > 1) "Series · $seasons seasons" else "Series"
                    else -> listOfNotNull("Film", meta.genres.firstOrNull()).joinToString(" · ")
                }
                TitleHero(d, meta, eyebrow) {
                    // Once the title has loaded, its parts come in turn: facts, words, buttons.
                    Box(Modifier.arrive(meta?.id, 1)) { Pills(meta, watched = meta?.type == "movie" && model.movieWatched, model) }
                    meta?.description?.takeIf { it.isNotBlank() }?.let { Spacer(Modifier.height(16.dp)); Box(Modifier.arrive(meta.id, 2)) { Synopsis(it) } }
                    Spacer(Modifier.height(26.dp))
                    if (meta != null) Row(Modifier.arrive(meta.id, 3), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        // A new episode opened from Home is played from its start, not resumed.
                        val resuming = lastPlayed != null && (d.resumeVideo == null || d.resumeVideo == lib?.state?.video_id)
                        // Resuming says how much is left, as the Apple TV app's Play button does.
                        val left = lib?.takeIf { it.inProgress }?.let { timeLeft(it) }
                        val label = when {
                            series && lastPlayed != null -> "${if (resuming) "Resume" else "Play"} S${lastPlayed.season} · E${lastPlayed.episode}" +
                                (if (resuming && left != null && lib?.state?.video_id == lastPlayed.id) "  ·  $left" else "")
                            !series && left != null -> "Resume  ·  $left"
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
                // The episodes run to the screen's edges, as every row does; their heading keeps the margin.
                Column(Modifier.padding(top = 8.dp)) {
                    if (series && meta != null) {
                        Spacer(Modifier.height(12.dp))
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
 * The top of the page: nearly the whole screen, its words low on the left over the stage's
 * picture, as the Apple TV app's title pages are laid out; the episodes' heading shows under
 * it. Coming back up to the buttons brings the whole of it back into view.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TitleHero(d: Screen.Detail, meta: Meta?, eyebrow: String?, below: @Composable () -> Unit) {
    val height = (LocalConfiguration.current.screenHeightDp * 0.9f).dp
    val whole = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    Box(
        Modifier.fillMaxWidth().height(height).bringIntoViewRequester(whole)
            .onFocusChanged { if (it.hasFocus) scope.launch { whole.bringIntoView() } },
    ) {
        Column(Modifier.align(Alignment.BottomStart).padding(start = TitleEdge, end = TitleEdge, bottom = 36.dp)) {
            Box(Modifier.height(18.dp).arrive(eyebrow, 0, rise = 8.dp)) { eyebrow?.let { Eyebrow(it) } }
            Spacer(Modifier.height(12.dp))
            Box(Modifier.arrive(d.id, 0)) { LogoOrName(d.name, meta?.logo ?: logoOf(d.id), maxHeight = 128.dp, maxWidth = 460.dp, style = H.display) }
            Spacer(Modifier.height(22.dp))
            below()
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
        Modifier.background(Color(0x24FFFFFF), RoundedCornerShape(8.dp)).padding(horizontal = 10.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) { content() }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PillText(s: String) {
    Text(s, style = H.label.copy(color = H.text.copy(alpha = 0.86f), fontSize = 14.sp_(), fontWeight = FontWeight.Medium), maxLines = 1)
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
    val shape = RoundedCornerShape(12.dp)
    val fill by androidx.compose.animation.animateColorAsState(
        when {
            focused -> H.light
            primary -> H.light.copy(alpha = 0.88f)
            else -> H.glass
        }, tween(fx.liftMs), label = "titleFill",
    )
    val ink = if (focused || primary) H.onLight else H.text
    Row(
        modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .background(fill, shape)
            .onFocusChanged { focused = it.isFocused}
            .clickable(interactionSource = null, indication = null, onClick = onClick)
            .animateContentSize(tween(fx.liftMs + 40))
            .padding(start = 20.dp, end = 26.dp, top = 12.dp, bottom = 12.dp),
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
    // One column of its own: the caller may hold it in a Box, which would stack these.
    androidx.compose.foundation.layout.Column {
        Text(
            text, style = H.body.copy(color = H.text.copy(alpha = 0.8f), fontSize = 16.sp_(), lineHeight = 24.sp_()),
            maxLines = if (expanded) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis,
            onTextLayout = { if (it.hasVisualOverflow) overflows = true },
            modifier = Modifier.widthIn(max = 600.dp).animateContentSize(tween(fx.fadeInMs + 120)),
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
}

/** How many of the cast the row holds: a series' cast across every season runs to hundreds. */
private const val MaxCast = 24

/** A row under the episodes, its cards running to the screen's edges as the Mac's rails do. */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun TitleRow(title: String, startIndex: Int = -1, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    Text(title, style = H.headline, modifier = Modifier.padding(start = TitleEdge))
    Spacer(Modifier.height(6.dp))
    CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
        LazyRow(
            state = rememberLazyListState((startIndex - 1).coerceAtLeast(0)),
            horizontalArrangement = Arrangement.spacedBy(CardGap),
            contentPadding = PaddingValues(horizontal = TitleEdge, vertical = 16.dp),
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
    val size = 96.dp
    val px = with(density) { (size.toPx() * fx.imageScale * fx.lift).toInt() }
    Column(Modifier.width(118.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier.size(size)
                .graphicsLayer {
                    scaleX = lift; scaleY = lift
                    if (fx.shadows) { shadowElevation = if (focused) 18.dp.toPx() else 0f; shape = androidx.compose.foundation.shape.CircleShape; clip = false }
                }
                .background(H.surface, androidx.compose.foundation.shape.CircleShape)
                .then(if (!fx.shadows && focused) Modifier.border(2.dp, H.light, androidx.compose.foundation.shape.CircleShape) else Modifier)
                .onFocusChanged { focused = it.isFocused }
                // Opens their page when TMDB knows them; Cinemeta's bare names only take focus.
                .then(if (c.id != null) Modifier.clickable(interactionSource = null, indication = null, onClick = onOpen) else Modifier.focusable()),
            contentAlignment = Alignment.Center,
        ) {
            Text(initials(c.name), style = H.label.copy(color = H.dim, fontSize = 26.sp_()))
            if (c.photo != null) {
                val request = remember(c.photo, px) {
                    ImageRequest.Builder(context).data(c.photo).size(px, px)
                        .transformations(coil.transform.CircleCropTransformation()).allowHardware(true).crossfade(fx.crossfadeMs).build()
                }
                AsyncImage(request, c.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            }
        }
        Spacer(Modifier.height(12.dp))
        Text(c.name, style = H.label.copy(color = if (focused) H.text else H.text.copy(alpha = 0.85f), fontSize = 14.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (c.character.isNotBlank()) Text(c.character, style = H.caption, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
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
    Row(Modifier.padding(start = TitleEdge), verticalAlignment = Alignment.CenterVertically) {
        Text("Episodes", style = H.headline)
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
                horizontalArrangement = Arrangement.spacedBy(CardGap),
                contentPadding = PaddingValues(start = TitleEdge, end = TitleEdge, top = 16.dp, bottom = 16.dp),
                modifier = Modifier.fillMaxWidth().focusProperties { canFocus = false },
            ) {
                items(list.size, key = { list[it].id }) { i ->
                    val v = list[i]
                    val progress = lib?.state?.takeIf { it.video_id == v.id && it.duration > 0 }?.let { it.timeOffset.toFloat() / it.duration } ?: 0f
                    val watched = "${v.season}:${v.episode}" in model.watchedEpisodes
                    EpisodeTile(v, watched, progress, upNext = v.id == start?.id && !watched, Modifier.holdMenu(model) { episodeMenu(model, meta, v, watched, it) }, onPlay, art = meta.background ?: backdropOf(meta.imdb_id ?: meta.id))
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
private fun EpisodeTile(v: Video, watched: Boolean, progress: Float, upNext: Boolean, hold: Modifier, onPlay: (Video, FocusRequester) -> Unit, art: String? = null) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    val me = remember { FocusRequester() }
    var focused by remember { mutableStateOf(false) }
    val width = 260.dp
    val stillHeight = width * 9f / 16f
    val widthPx = with(density) { (width.toPx() * fx.imageScale).toInt() }
    val radius = with(density) { CardRadius.toPx() }
    // An episode without a still of its own shows the series' picture, darkened, with its number
    // over it, so a new season is never a row of empty boxes.
    var stillFailed by remember(v.thumbnail) { mutableStateOf(v.thumbnail == null) }
    var pictureIn by remember(v.thumbnail) { mutableStateOf(false) }
    val stand = stillFailed && art != null
    val still = remember(v.thumbnail, art, stand, widthPx) {
        ImageRequest.Builder(context).data(if (stand) art else v.thumbnail).size(widthPx, widthPx * 9 / 16)
            .transformations(RoundedCornersTransformation(radius)).allowHardware(true).crossfade(fx.crossfadeMs).build()
    }
    Column(Modifier.width(width)) {
        Box(
            Modifier.fillMaxWidth().height(stillHeight)
                .focusRequester(me)
                .cardLift(focused)
                .background(H.surface, RoundedCornerShape(CardRadius))
                .onFocusChanged { focused = it.isFocused}
                .then(hold)
                .clickable(interactionSource = null, indication = null) { onPlay(v, me) },
        ) {
            if (!pictureIn && (!stillFailed || stand)) Box(Modifier.matchParentSize().shimmer())
            if (!stillFailed || stand) AsyncImage(
                still, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop,
                alpha = if (watched) 0.55f else 1f,
                onSuccess = { pictureIn = true }, onError = { if (stand) pictureIn = true else stillFailed = true },
            )
            if (stand) Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = 0.5f), RoundedCornerShape(CardRadius)))
            if (stillFailed) Text(
                "${v.episode}", modifier = Modifier.align(Alignment.Center),
                style = H.title.copy(fontSize = 44.sp_(), color = H.text.copy(alpha = if (watched) 0.5f else 0.92f)),
            )
            // The episode to play next says so, in the corner the number sits in.
            Text(
                if (upNext) "UP NEXT" else "E${v.episode}",
                style = H.label.copy(fontSize = 11.sp_(), color = if (upNext) H.onLight else H.text, fontWeight = FontWeight.Bold,
                    letterSpacing = androidx.compose.ui.unit.TextUnit(if (upNext) 1f else 0f, androidx.compose.ui.unit.TextUnitType.Sp)),
                modifier = Modifier.align(Alignment.TopStart).padding(8.dp)
                    .background(if (upNext) H.light else H.bg.copy(alpha = 0.85f), RoundedCornerShape(5.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
            )
            // Watched: a round white tick in the corner, the still dimmed under it.
            if (watched) Box(
                Modifier.align(Alignment.BottomEnd).padding(8.dp).size(24.dp).background(H.light, androidx.compose.foundation.shape.CircleShape),
                contentAlignment = Alignment.Center,
            ) { Image(Icons.Filled.Check, "Watched", Modifier.size(16.dp), colorFilter = ColorFilter.tint(H.onLight)) }
            if (progress > 0f && !watched) ProgressLine(progress, Modifier.align(Alignment.BottomStart).padding(horizontal = 10.dp, vertical = 10.dp))
        }
        Spacer(Modifier.height(14.dp))
        Text(if (Regex("(?i)episode \\d+").matches(v.label.trim())) v.label else "${v.episode}. ${v.label}", style = H.label.copy(color = if (focused) H.text else H.text.copy(alpha = 0.85f), fontSize = 15.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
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
                Modifier.fillMaxHeight().fillMaxWidth(0.5f).background(Color(0xFF101214))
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
