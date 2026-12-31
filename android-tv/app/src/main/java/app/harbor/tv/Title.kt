package app.harbor.tv

import androidx.compose.ui.draw.drawBehind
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
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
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
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.onPlaced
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

/** About as long as a page takes to open (see [ScreenSwitch]). */
private const val PAGE_OPEN_MS = 600L
/** The groups under the hero (episodes, cast, related, clips and facts), and the pause between them. */
private const val ALL_PARTS = 4
private const val PART_GAP_MS = 120L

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
    // A clip of Trailers & More playing full screen.
    var clip by remember { mutableStateOf<Clip?>(null) }
    // Focus in the rows under the episodes, where the hero is scrolled away.
    var below by remember { mutableStateOf(false) }
    val picking = model.streamsFor != null
    // The episodes and rows under the hero are composed once the page has opened: all of it in the
    // first frame held that frame for a quarter of a second. Coming back to a card down there,
    // they are needed at once, for the card to take the focus.
    var parts by remember { mutableIntStateOf(if (model.relatedReturn[d.id] != null) ALL_PARTS else 0) }
    // A list of sources asked for as the page opens (a Continue Watching card) waits for the page:
    // sliding in over a page still arriving, both stuttered.
    var opened by remember { mutableStateOf(parts == ALL_PARTS) }
    LaunchedEffect(Unit) {
        if (opened) return@LaunchedEffect
        delay(PAGE_OPEN_MS)
        opened = true
        // And what is under the hero waits for the list, for the same reason.
        if (model.streamsFor != null) delay(fx.fadeInMs + 200L)
        while (parts < ALL_PARTS) { parts++; delay(PART_GAP_MS) }
    }

    LaunchedEffect(meta?.id) {
        if (meta == null || picking) return@LaunchedEffect
        // Coming back from a More Like This title, its card takes focus itself (below).
        if (model.relatedReturn[d.id] != null) return@LaunchedEffect
        runCatching { playFocus.requestFocus() }
    }
    // Closing the sources or the trailer puts focus back on what opened them.
    var overlaid by remember { mutableStateOf(false) }
    LaunchedEffect(picking, trailerOpen, clip) {
        if (picking || trailerOpen || clip != null) overlaid = true
        else if (overlaid && meta != null) { overlaid = false; runCatching { (opener ?: playFocus).requestFocus() } }
    }

    val lib = model.libraryItem(d.type, d.id, meta?.id, meta?.imdb_id)
    val episodes = meta?.videos.orEmpty().filter { it.season > 0 }.sortedWith(compareBy({ it.season }, { it.episode }))
    val series = meta != null && meta.type != "movie" && episodes.isNotEmpty()
    val partWay = lib?.inProgress(model.watchedPoint(lib._id)) == true
    // Where Play goes and the episodes open: the one left part-way, else the first not yet watched.
    val last = lib ?: model.lastPlace(d.type, d.id, meta?.id, meta?.imdb_id)
    val opening = if (series) openingEpisode(episodes, model.watchedEpisodes, d.resumeVideo, lib?.takeIf { partWay }, last, System.currentTimeMillis()) else null
    val next = opening?.episode

    // Scrolled down to the episodes and rows, the picture sinks behind them, step by step.
    val pageScroll = rememberScrollState()
    val sinkPx = with(LocalDensity.current) { (LocalConfiguration.current.screenHeightDp * 0.45f).dp.toPx() }
    val sunk by remember { androidx.compose.runtime.derivedStateOf { ((pageScroll.value / sinkPx).coerceIn(0f, 1f) * 8f).toInt() / 10f } }
    // The title's picture is the stage's, so it stays put as the page opens over it from a card.
    // Until the title's own picture is known, the one already on the stage stays (the card's,
    // where it opened from one), so the page never opens over a gap.
    val held = remember { Stage.image }
    // Down at the episodes the page is being read: the trailer's sound falls away and it holds.
    val scrolled by remember { androidx.compose.runtime.derivedStateOf { pageScroll.value > 8 } }
    StageOf(
        meta?.background ?: backdropOf(d.id) ?: held,
        dim = sunk,
        // Let go, not only paused, while a trailer plays full screen: one video decoder at a
        // time, which the oldest TVs may be limited to. It starts again on the way back.
        trailer = meta?.takeIf { (it.trailerStreams.isNotEmpty() || imdbOf(it.id) != null) && !trailerOpen && clip == null },
        trailerWaitMs = 1_500L,
        paused = picking || trailerOpen || clip != null || below || scrolled,
    )
    val page = remember(pageScroll) { StopPage(pageScroll) }
    val screenHeight = LocalConfiguration.current.screenHeightDp
    Box(Modifier.fillMaxSize()) {
        // The page moves only to its stops: the top, then each part under it in turn ([Stop]).
        CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides Still) {
            Column(
                // A scrolling container is a focus target of its own, which a press could land
                // on and leave nothing lit: only what is on the page takes focus.
                Modifier.fillMaxSize().focusProperties { canFocus = false }.verticalScroll(pageScroll).onPlaced { page.content = it },
            ) {
                val seasons = episodes.map { it.season }.distinct().size
                val eyebrow = when {
                    meta == null -> null
                    series -> if (seasons > 1) "Series · $seasons seasons" else "Series"
                    else -> "Film"
                }
                val trouble = model.titleTrouble?.takeIf { it.id == d.id && meta == null }
                TitleHero(d, meta, eyebrow, page, pending = meta == null && trouble == null) {
                    // Once the title has loaded, its parts come in turn: facts, words, buttons.
                    Box(Modifier.arrive(meta?.id, 1)) { TitleFacts(meta, watched = meta?.type == "movie" && model.movieWatched, model) }
                    meta?.description?.takeIf { it.isNotBlank() }?.let { Spacer(Modifier.height(14.dp)); Box(Modifier.arrive(meta.id, 2)) { Synopsis(it) } }
                    if (trouble != null) NoPage(model, trouble, quiet = picking)
                    Spacer(Modifier.height(24.dp))
                    if (meta != null) Row(Modifier.arrive(meta.id, 3), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        val resuming = opening?.resume ?: partWay
                        // Resuming says how much is left, as the Apple TV app's Play button does.
                        val left = lib?.takeIf { partWay }?.let { timeLeft(it) }
                        val label = when {
                            model.resuming == d.id -> if (resuming) "Resuming…" else "Starting…"
                            // A show nobody has started just says Play.
                            next != null && (resuming || last != null || next != episodes.first()) ->
                                "${if (resuming) "Resume" else "Play"} S${next.season} · E${next.episode}" + (if (resuming && left != null) "  ·  $left" else "")
                            !series && partWay -> listOfNotNull("Resume", left).joinToString("  ·  ")
                            else -> "Play"
                        }
                        TitleButton(label, Icons.Filled.PlayArrow, primary = true, Modifier.focusRequester(playFocus)) {
                            opener = playFocus
                            // Resume carries on with the source last played from; Play asks which.
                            if (next != null) model.play(meta.type, next.id, carryOn = resuming)
                            else model.play(meta.type, meta.imdb_id ?: meta.id, carryOn = partWay)
                        }
                        if (!model.kid) TitleButton(
                            if (model.inLibrary) "In Watchlist" else "Add to Watchlist",
                            if (model.inLibrary) Icons.Filled.Check else Icons.Outlined.Add,
                            primary = false, Modifier,
                        ) { model.toggleLibrary() }
                        if (meta.trailerStreams.isNotEmpty()) {
                            TitleButton("Trailer", Icons.Outlined.Movie, primary = false, Modifier.focusRequester(trailerFocus)) {
                                opener = trailerFocus
                                trailerOpen = true
                            }
                        }
                    }
                }
                if (parts > 0) Column(Modifier.arrive(d.id, 0)) {
                    // The episodes run to the screen's edges, as every row does; their heading keeps the margin.
                    if (series) Stop(page, rest = 28.dp) {
                        Episodes(model, meta, episodes, start = next, lib = lib) { v, from ->
                            opener = from
                            model.play(meta.type, v.id)
                        }
                    }
                    // Below the episodes, as the Mac orders its rails: the cast, then More Like This;
                    // then what the Apple TV app ends a title's page with, About.
                    // With focus down here the hero is out of sight, so its trailer rests.
                    Column(Modifier.onFocusChanged { below = it.hasFocus }) {
                        val extras = model.extras?.takeIf { meta != null }
                        val cast = extras?.cast?.takeIf { it.isNotEmpty() }
                            ?: meta?.cast.orEmpty().map { CastMember(it, "", null) }
                        // A kid profile's page ends with what to watch next, as the Mac's does: no people, clips or facts.
                        if (parts > 1 && cast.isNotEmpty() && !model.kid) {
                            Spacer(Modifier.height(26.dp))
                            Stop(page) {
                                // Back from a person's page lands on their card again, as More Like This does.
                                val back = model.relatedReturn[d.id]?.removePrefix(CAST_RETURN)
                                TitleRow("Cast", startIndex = cast.indexOfFirst { it.id?.toString() == back }) {
                                    items(cast.size.coerceAtMost(MaxCast)) { i ->
                                        val c = cast[i]
                                        val me = remember { FocusRequester() }
                                        if (c.id != null && model.relatedReturn[d.id] == "$CAST_RETURN${c.id}" && model.stack.lastOrNull() == d) LaunchedEffect(Unit) {
                                            model.relatedReturn.remove(d.id)
                                            runCatching { me.requestFocus() }.onFailure { runCatching { playFocus.requestFocus() } }
                                        }
                                        CastCard(c, Modifier.focusRequester(me)) {
                                            c.id?.let {
                                                model.relatedReturn[d.id] = "$CAST_RETURN$it"
                                                model.openPerson(Screen.Person(it, c.name, c.photo))
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        val related = extras?.related.orEmpty()
                        if (parts > 2 && related.isNotEmpty()) {
                            Spacer(Modifier.height(22.dp))
                            val width = cardWidth()
                            val start = related.indexOfFirst { it.id == model.relatedReturn[d.id] }
                            Stop(page) {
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
                        // Trailers & More, after More Like This as Netflix orders them: every trailer,
                        // teaser and clip TMDB lists, each played full screen with its sound.
                        // The title's own trailer (Cinemeta's, the one the Trailer button plays) leads.
                        val clips = extras?.clips.orEmpty().let { all ->
                            val own = meta?.trailerStreams.orEmpty().map { it.ytId }.toSet()
                            all.sortedBy { if (it.ytId in own) 0 else 1 }
                        }
                        if (parts > 3 && clips.isNotEmpty() && meta != null && !model.kid) {
                            Spacer(Modifier.height(22.dp))
                            Stop(page) {
                                TitleRow("Trailers & More") {
                                    items(clips, key = { it.ytId }) { c ->
                                        val me = remember { FocusRequester() }
                                        ClipCard(c, Modifier.focusRequester(me)) { opener = me; clip = c }
                                    }
                                }
                            }
                        }
                        if (parts > 3 && meta != null && !model.kid) {
                            Spacer(Modifier.height(22.dp))
                            Stop(page) { About(meta, episodes, model) }
                        }
                    }
                }
                // Room under the last part, so it too can rise to its line.
                Spacer(Modifier.height((screenHeight * 0.52f).dp))
            }
        }

        SourcesPanel(model, d, visible = picking && opened)
        if (trailerOpen && meta != null) TrailerScreen(meta) { trailerOpen = false }
        clip?.let { c -> if (meta != null) key(c.ytId) { TrailerScreen(meta, listOf(c.ytId)) { clip = null } } }
    }
}

/** Said where a title's facts would be when there are none, with a way to ask again and a way back. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun NoPage(model: AppModel, trouble: AppModel.TitleTrouble, quiet: Boolean) {
    val again = remember { FocusRequester() }
    LaunchedEffect(quiet) { if (!quiet) runCatching { again.requestFocus() } }
    Column(Modifier.arrive(trouble.id, 1)) {
        Text(if (trouble.unknown) "No details for this title" else "Couldn't load this title", style = H.headline)
        Spacer(Modifier.height(6.dp))
        Text(
            if (trouble.unknown) "None of your addons has details for it." else "Check that this TV is online, then try again.",
            style = H.body.copy(color = H.dim),
        )
        Spacer(Modifier.height(20.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            FocusButton(if (model.titleTrying) "Trying again" else "Try again", Modifier.focusRequester(again), primary = true) { model.openDetailAgain() }
            FocusButton("Back") { model.back() }
        }
    }
}

/**
 * The top of the page: nearly the whole screen, its words low on the left over the stage's
 * picture, as the Apple TV app's title pages are laid out; the episodes' heading shows under
 * it. Coming back up to the buttons brings the whole of it back, and going down from it its
 * words fade out as they leave.
 */
@Composable
private fun TitleHero(d: Screen.Detail, meta: Meta?, eyebrow: String?, page: StopPage, pending: Boolean, below: @Composable () -> Unit) {
    val fx = LocalFx.current
    val height = (LocalConfiguration.current.screenHeightDp * 0.9f).dp
    val fade = with(LocalDensity.current) { (height * 0.3f).toPx() }
    Box(Modifier.fillMaxWidth().height(height).stopTop(page)) {
        Column(
            Modifier.align(Alignment.BottomStart).padding(start = TitleEdge, end = TitleEdge, bottom = 34.dp)
                .graphicsLayer { alpha = (1f - page.scroll.value / fade).coerceIn(0f, 1f); compositingStrategy = CompositingStrategy.ModulateAlpha },
        ) {
            Box(Modifier.height(18.dp).arrive(eyebrow, 0, rise = 8.dp)) { eyebrow?.let { Eyebrow(it) } }
            Spacer(Modifier.height(12.dp))
            Box(Modifier.arrive(d.id, 0)) { LogoOrName(d.name, meta?.logo ?: logoOf(d.id), maxHeight = 110.dp, maxWidth = 400.dp, style = H.display, pending = pending) }
            Spacer(Modifier.height(20.dp))
            below()
        }
    }
}

/**
 * The title's facts, set as the Apple TV app sets them: plain words on a line with dots between
 * (year, runtime, genres), never boxes; the scores are the Mac's three, MyAnimeList's (anime),
 * IMDb's and Rotten Tomatoes', on a line of their own when there are several. The rest of the
 * profile's ratings are in About, at the foot of the page.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TitleFacts(meta: Meta?, watched: Boolean, model: AppModel) {
    if (meta == null) return Spacer(Modifier.height(22.dp))
    val words = listOfNotNull(
        meta.releaseInfo?.takeIf { it.isNotBlank() }, meta.runtime?.takeIf { it.isNotBlank() },
        meta.genres.take(3).joinToString(", ").ifBlank { null },
    ).joinToString("  ·  ")
    val head = headOf(meta, model)
    // A badge on its own sits on the facts' own line; anything more takes a line of its own.
    val alone = head.rt == null && (head.mal == null) != (head.imdb == null)
    val several = !alone && (head.mal != null || head.imdb != null || head.rt != null)
    val age = model.extras?.rating
    val ink = H.label.copy(color = H.text.copy(alpha = 0.86f), fontSize = 15.sp_(), fontWeight = FontWeight.Medium)
    Column {
        Row(Modifier.height(22.dp), verticalAlignment = Alignment.CenterVertically) {
            if (words.isNotBlank()) Text(words, style = ink, maxLines = 1)
            age?.let { if (words.isNotBlank()) Spacer(Modifier.width(14.dp)); AgeMark(it) }
            if (alone) {
                if (words.isNotBlank()) Spacer(Modifier.width(16.dp))
                head.mal?.let { Badged({ MalBadge() }, it) }
                head.imdb?.let { Badged({ ImdbBadge() }, it) }
            }
            if (watched) {
                Spacer(Modifier.width(16.dp))
                Image(Icons.Filled.Check, null, Modifier.size(16.dp), colorFilter = ColorFilter.tint(H.text))
                Spacer(Modifier.width(4.dp))
                Text("Watched", style = ink.copy(color = H.text))
            }
        }
        if (several) {
            Spacer(Modifier.height(6.dp))
            Row(Modifier.height(22.dp), verticalAlignment = Alignment.CenterVertically) {
                head.mal?.let { Badged({ MalBadge() }, it); Spacer(Modifier.width(18.dp)) }
                head.imdb?.let { Badged({ ImdbBadge() }, it); Spacer(Modifier.width(18.dp)) }
                head.rt?.let { Badged({ Text("Rotten Tomatoes", style = ink.copy(color = H.text.copy(alpha = 0.62f)), maxLines = 1) }, "$it%") }
            }
        }
    }
}

/** A score after whose it is. Some arrive after the page has, so each fades in. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Badged(whose: @Composable () -> Unit, value: String) {
    Row(Modifier.arrive(value, 0, rise = 0.dp), verticalAlignment = Alignment.CenterVertically) {
        whose()
        Spacer(Modifier.width(6.dp))
        Text(value, style = H.label, maxLines = 1)
    }
}

/** The first line's scores for this page, as the profile's ratings switches leave them. */
private fun headOf(meta: Meta, model: AppModel): HeadScores {
    val other = model.ratings[(meta.imdb_id ?: meta.id).substringBefore(':')]
    val got = headScores(
        meta.id, meta.imdbRating, model.animeScores[meta.id], other?.imdb,
        other?.rtCritics?.takeIf { model.ratingShown("showRtDetail") },
    )
    return if (model.ratingShown("showMalDetail")) got else got.copy(mal = null)
}

/** The age rating, as a TV app sets it: the letters in a thin outline, quiet beside the facts. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun AgeMark(rating: String) {
    Box(
        Modifier.border(1.dp, H.text.copy(alpha = 0.55f), RoundedCornerShape(4.dp)).padding(horizontal = 6.dp, vertical = 1.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(rating, style = H.label.copy(color = H.text.copy(alpha = 0.9f), fontSize = 12.sp_(), fontWeight = FontWeight.SemiBold), maxLines = 1)
    }
}

/**
 * One of Trailers & More: the video's own frame, its name on it as a wide card names a title
 * without a logo. YouTube's large thumbnail is 4:3 with the film's bars in it; cropped to the
 * card, the bars are what goes.
 */
@Composable
private fun ClipCard(c: Clip, modifier: Modifier, onOpen: () -> Unit) {
    val width = ((LocalConfiguration.current.screenWidthDp - PageEdge.value) / 3.45f).dp
    LandscapeTile(
        picture = "https://i.ytimg.com/vi/${c.ytId}/hqdefault.jpg", logo = null, name = c.name,
        // No line under it: the name says what it is, and a line under some cards only left the row ragged.
        caption = null, progress = 0f, badge = null,
        width = width, modifier = modifier, onFocus = {}, onClick = onOpen,
    )
}

/** One of the other ratings: whose it is, the score, and Metacritic's colour for it. */
private class Score(val name: String, val value: String, val tint: Color? = null)

/** The ratings the profile's Mac shows on a title's page, in its order. */
private fun scoresOf(meta: Meta, model: AppModel): List<Score> {
    val r = model.ratings[(meta.imdb_id ?: meta.id).substringBefore(':')] ?: return emptyList()
    return listOfNotNull(
        r.rtCritics?.takeIf { model.ratingShown("showRtDetail") }?.let { Score("Rotten Tomatoes", "$it%") },
        r.rtAudience?.takeIf { model.ratingShown("showRtAudienceDetail") }?.let { Score("Audience", "$it%") },
        r.letterboxd?.takeIf { model.ratingShown("showLetterboxdDetail") }?.let { Score("Letterboxd", "%.1f".format(java.util.Locale.US, it)) },
        r.metacritic?.takeIf { model.ratingShown("showMetacriticDetail") }?.let { m ->
            Score("Metacritic", "$m", when { m >= 61 -> Color(0xFF66CC33); m >= 40 -> Color(0xFFFFCC33); else -> Color(0xFFFF0000) })
        },
        r.trakt?.takeIf { model.ratingShown("showTraktDetail") }?.let { Score("Trakt", "$it%") },
    )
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
    val fill = androidx.compose.animation.animateColorAsState(
        when {
            focused -> H.light
            primary -> Color.White.copy(alpha = 0.3f)
            else -> H.glass
        }, tween(fx.liftMs), label = "titleFill",
    )
    val ink = if (focused) H.onLight else H.text
    Row(
        modifier
            .controlLift(focused)
            .roundFill(fill, 12.dp)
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
 * The synopsis under the facts: three lines in a measure that reads easily from the sofa. The
 * whole of it is in About, at the foot of the page.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun Synopsis(text: String) {
    Text(
        text, style = H.body.copy(color = H.text.copy(alpha = 0.82f), fontSize = 16.sp_(), lineHeight = 24.sp_()),
        maxLines = 3, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 600.dp),
    )
}

/** What the title page keeps for a cast card left for a person's page, beside a related title's id. */
private const val CAST_RETURN = "cast:"

/** How many of the cast the row holds: a series' cast across every season runs to hundreds. */
private const val MaxCast = 24

/**
 * A row under the episodes, its cards running to the screen's edges as the Mac's rails do. Its
 * heading brightens while the focus is in it, as a shelf's does on Home.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
internal fun TitleRow(title: String, startIndex: Int = -1, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    val fx = LocalFx.current
    var inRow by remember { mutableStateOf(false) }
    val lit by animateFloatAsState(if (inRow) 1f else 0f, tween(fx.liftMs + 80), label = "titleRowLit")
    Column(Modifier.onFocusChanged { inRow = it.hasFocus }) {
        Text(title, style = H.headline, modifier = Modifier.padding(start = TitleEdge).litBy { 0.66f + 0.34f * lit })
        Spacer(Modifier.height(4.dp))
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
}

/**
 * The page's last part, as the Apple TV app ends a title's page: what it is about, in full, and
 * its facts and ratings set out on panels. The panels take the focus so the page can be brought
 * down to them and read; a press does nothing.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun About(meta: Meta, episodes: List<Video>, model: AppModel) {
    val seasons = episodes.map { it.season }.distinct().size
    val facts = listOfNotNull(
        meta.releaseInfo?.takeIf { it.isNotBlank() }?.let { "Released" to it },
        meta.runtime?.takeIf { it.isNotBlank() }?.let { "Runtime" to it },
        episodes.size.takeIf { it > 0 }?.let { "Episodes" to if (seasons > 1) "$it in $seasons seasons" else "$it" },
        meta.genres.takeIf { it.isNotEmpty() }?.let { "Genres" to it.take(4).joinToString(", ") },
    )
    val head = headOf(meta, model)
    val scores = listOfNotNull(head.mal?.let { Score("MyAnimeList", it) }, head.imdb?.let { Score("IMDb", it) }) + scoresOf(meta, model)
    val about = meta.description?.takeIf { it.isNotBlank() }
    if (about == null && facts.isEmpty() && scores.isEmpty()) return
    TitleRow("About") {
        if (about != null) item(key = "about") {
            Panel(400.dp) {
                Text(meta.name, style = H.label.copy(fontSize = 17.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(8.dp))
                Text(about, style = H.body.copy(color = H.text.copy(alpha = 0.78f), fontSize = 14.sp_(), lineHeight = 20.sp_()), maxLines = 7, overflow = TextOverflow.Ellipsis)
            }
        }
        if (facts.isNotEmpty()) item(key = "facts") {
            Panel(222.dp) {
                Eyebrow("Information")
                Spacer(Modifier.height(8.dp))
                facts.forEach { (name, value) ->
                    Text(name, style = H.caption.copy(color = H.text.copy(alpha = 0.55f), fontSize = 12.sp_()), maxLines = 1)
                    Text(value, style = H.label.copy(fontSize = 14.sp_(), fontWeight = FontWeight.Medium), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(5.dp))
                }
            }
        }
        if (scores.isNotEmpty()) item(key = "scores") {
            Panel(206.dp) {
                Eyebrow("Ratings")
                Spacer(Modifier.height(10.dp))
                scores.forEach { sc ->
                    Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(sc.name, style = H.body.copy(color = H.text.copy(alpha = 0.7f), fontSize = 14.sp_()), maxLines = 1, modifier = Modifier.weight(1f))
                        sc.tint?.let { Box(Modifier.size(8.dp).background(it, RoundedCornerShape(2.dp))); Spacer(Modifier.width(6.dp)) }
                        Text(sc.value, style = H.label.copy(fontSize = 15.sp_()), maxLines = 1)
                    }
                }
            }
        }
    }
}

/** One of About's panels: glass at rest, lifted and a little brighter with the focus. */
@Composable
internal fun Panel(width: androidx.compose.ui.unit.Dp, height: androidx.compose.ui.unit.Dp = 212.dp, content: @Composable () -> Unit) {
    val fx = LocalFx.current
    var focused by remember { mutableStateOf(false) }
    val fill = androidx.compose.animation.animateColorAsState(Color.White.copy(alpha = if (focused) 0.2f else 0.1f), tween(fx.liftMs), label = "panelFill")
    Column(
        Modifier.width(width).height(height)
            .controlLift(focused, by = 0.5f)
            .roundFill(fill, CardRadius)
            .onFocusChanged { focused = it.isFocused }
            .focusable()
            .padding(horizontal = 18.dp, vertical = 16.dp),
    ) { content() }
}

/**
 * One of the cast, as the Mac's `CastCard`: the photo, the name, the part they play. Without a
 * photo (or with only Cinemeta's names) their initials stand in. OK opens their page.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun CastCard(c: CastMember, modifier: Modifier = Modifier, onOpen: () -> Unit) {
    val fx = LocalFx.current
    val context = LocalContext.current
    val density = LocalDensity.current
    var focused by remember { mutableStateOf(false) }
    val size = 96.dp
    val px = with(density) { (size.toPx() * fx.imageScale * fx.lift).toInt() }
    Column(Modifier.width(118.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            modifier.size(size)
                // A portrait has no edge to light, so it grows further than a card does.
                .controlLift(focused, round = true, by = 1.8f)
                .background(H.surface, androidx.compose.foundation.shape.CircleShape)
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
        Spacer(Modifier.height(16.dp))
        val lit by animateFloatAsState(if (focused) 1f else 0f, tween(fx.liftMs + 40), label = "castLit")
        Text(c.name, modifier = Modifier.litBy { 0.62f + 0.38f * lit }, style = H.label.copy(fontSize = 14.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (c.character.isNotBlank()) Text(c.character, modifier = Modifier.litBy { 0.42f + 0.3f * lit }, style = H.caption.copy(color = H.text), maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
}

private fun initials(name: String) = name.split(' ').filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1).uppercase() }

/**
 * The series' episodes: the heading with the seasons beside it, as the Mac puts its season
 * menu, then the season's episodes in a row. The seasons scroll, however many there are, and
 * fade out under the heading; changing season fades the row through.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalFoundationApi::class, ExperimentalComposeUiApi::class)
@Composable
private fun Episodes(model: AppModel, meta: Meta, all: List<Video>, start: Video?, lib: LibItem?, onPlay: (Video, FocusRequester) -> Unit) {
    val seasons = all.map { it.season }.distinct()
    // Follows the episode the page opens on until the viewer comes in here; from then on it is theirs.
    var picked by remember(meta.id) { mutableStateOf<Int?>(null) }
    val season = picked ?: start?.season ?: seasons.first()
    // The season the tile at a row's end leads to, while its row comes in to take the focus.
    var stepping by remember(meta.id) { mutableStateOf<Int?>(null) }
    // Coming into the seasons, the focus lands on the one on show, not whichever is nearest.
    val shown = remember { FocusRequester() }
    val chips = rememberLazyListState((seasons.indexOf(season) - 2).coerceAtLeast(0))
    // Up from any episode is to the seasons: the first ones stand under the heading, where Up found the page's buttons.
    val toSeasons = Modifier.focusProperties {
        if (chips.layoutInfo.visibleItemsInfo.any { it.key == season }) up = shown
    }
    Row(Modifier.padding(start = TitleEdge).height(60.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("Episodes", style = H.headline)
        if (seasons.size > 1) CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
            LazyRow(
                state = chips,
                modifier = Modifier.padding(start = 8.dp).weight(1f).fadeEdges(start = 18.dp, end = 40.dp)
                    .focusProperties { enter = { shown } }.focusGroup(),
                contentPadding = PaddingValues(start = 14.dp, end = TitleEdge, top = 12.dp, bottom = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items(seasons, key = { it }) { s -> FilterChip("Season $s", chosen = s == season, modifier = if (s == season) Modifier.focusRequester(shown) else Modifier) { picked = s } }
            }
        }
    }
    FadeThrough(season) { s -> key(s) {
        // Each season's row is its own: where it is scrolled to, and where the focus last was.
        val list = all.filter { it.season == s }
        val following = seasons.getOrNull(seasons.indexOf(s) + 1)
        val startIndex = landingIn(list, start, model.watchedEpisodes, System.currentTimeMillis())
        val state = rememberLazyListState(initialFirstVisibleItemIndex = (startIndex - 1).coerceAtLeast(0))
        // Coming into the row, the focus lands where the page opens, or where it last was.
        val landing = remember { FocusRequester() }
        var left by remember { mutableStateOf<Int?>(null) }
        val land = left ?: startIndex
        LaunchedEffect(startIndex) { if (picked == null) state.scrollToItem((startIndex - 1).coerceAtLeast(0)) }
        LaunchedEffect(Unit) {
            if (stepping != s) return@LaunchedEffect
            // The row takes a frame or two to lay its cards out.
            repeat(10) { withFrameNanos { }; if (runCatching { landing.requestFocus() }.isSuccess) { stepping = null; return@LaunchedEffect } }
            stepping = null
        }
        CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
            LazyRow(
                state = state,
                horizontalArrangement = Arrangement.spacedBy(CardGap),
                contentPadding = PaddingValues(start = TitleEdge, end = TitleEdge, top = 16.dp, bottom = 16.dp),
                modifier = Modifier.fillMaxWidth().onFocusChanged { if (it.hasFocus && picked == null) picked = s }
                    .focusProperties { canFocus = false; enter = { if (state.layoutInfo.visibleItemsInfo.any { it.index == land }) landing else FocusRequester.Default } }
                    .focusGroup(),
            ) {
                items(list.size, key = { list[it].id }) { i ->
                    val v = list[i]
                    val progress = lib?.takeIf { holdsPlaceIn(it, meta.id, v) }?.progress ?: 0f
                    val watched = v.key in model.watchedEpisodes
                    EpisodeTile(v, watched, progress, upNext = v.id == start?.id && !watched, toSeasons.then(if (i == land) Modifier.focusRequester(landing) else Modifier).onFocusChanged { if (it.isFocused) left = i }.holdMenu(model) { episodeMenu(model, meta, v, watched, it) }, onPlay, art = meta.background ?: backdropOf(meta.imdb_id ?: meta.id))
                }
                if (following != null) item(key = "season") {
                    val count = all.count { it.season == following }
                    NextSeason(following, count, toSeasons.then(if (land == list.size) Modifier.focusRequester(landing) else Modifier).onFocusChanged { if (it.isFocused) left = list.size }) {
                        stepping = following; picked = following
                    }
                }
            }
        }
    } }
}

/** The end of a season's episodes: on to the next one, without going back up to the seasons. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun NextSeason(season: Int, episodes: Int, modifier: Modifier, onOpen: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    Column(
        Modifier.width(170.dp).height(260.dp * 9f / 16f)
            .cardLift(focused)
            .background(H.surface, RoundedCornerShape(CardRadius))
            .onFocusChanged { focused = it.isFocused }
            .then(modifier)
            .clickable(interactionSource = null, indication = null, onClick = onOpen)
            .padding(horizontal = 18.dp),
        verticalArrangement = Arrangement.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Season $season", style = H.label.copy(fontSize = 17.sp_(), fontWeight = FontWeight.SemiBold, color = if (focused) H.text else H.text.copy(alpha = 0.85f)), maxLines = 1)
            Spacer(Modifier.width(4.dp))
            Image(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, Modifier.size(20.dp), colorFilter = ColorFilter.tint(if (focused) H.text else H.dim))
        }
        Spacer(Modifier.height(4.dp))
        Text(if (episodes == 1) "1 episode" else "$episodes episodes", style = H.body.copy(fontSize = 13.sp_()), maxLines = 1)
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
            if (progress > 0f && !watched) ProgressLine(progress, Modifier.align(Alignment.BottomStart).padding(horizontal = 10.dp, vertical = 10.dp))
        }
        Spacer(Modifier.height(14.dp))
        Text(if (Regex("(?i)episode \\d+").matches(v.label.trim())) v.label else "${v.episode}. ${v.label}", style = H.label.copy(color = if (focused) H.text else H.text.copy(alpha = 0.85f), fontSize = 15.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
        // Watched is said in the line under the title; the still, dimmed, stays clear.
        val aired = airDate(v.released)
        if (watched || aired != null) Row(verticalAlignment = Alignment.CenterVertically) {
            if (watched) {
                Image(Icons.Filled.Check, null, Modifier.size(14.dp), colorFilter = ColorFilter.tint(H.dim))
                Spacer(Modifier.width(4.dp))
            }
            Text(listOfNotNull("Watched".takeIf { watched }, aired).joinToString("  ·  "), style = H.body.copy(fontSize = 13.sp_()), maxLines = 1)
        }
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
 * The sources for what Play or an episode asked for: a sheet that slides in at the right while
 * the page steps back behind it, as tvOS brings a panel over a page. The dimming is one flat
 * translucent rectangle and the slide moves the sheet without drawing anything twice, which
 * every tier affords. Back closes it; focus stays in it while it is open.
 */
@OptIn(ExperimentalTvMaterial3Api::class, ExperimentalComposeUiApi::class)
@Composable
private fun SourcesPanel(model: AppModel, d: Screen.Detail, visible: Boolean) {
    val fx = LocalFx.current
    androidx.activity.compose.BackHandler(enabled = visible) { model.dropStreams() }
    // Held while it slides away, so the list doesn't turn into "Finding streams…" on its way out.
    var held by remember { mutableStateOf(model.streams) }
    val open = androidx.compose.runtime.rememberUpdatedState(visible)
    if (visible) held = model.streams
    var coming by remember { mutableStateOf(false) }
    if (visible) coming = model.streamsComing
    // Nobody to ask: the sheet offers addons that find sources instead.
    var offering by remember { mutableStateOf(false) }
    if (visible) offering = held?.isEmpty() == true && model.nobodyToAsk && model.mayAddSources
    val dim = animateFloatAsState(if (visible) 1f else 0f, tween(if (visible) fx.fadeInMs + 160 else fx.fadeOutMs + 120), label = "sourcesDim")
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        val dimmed by remember { androidx.compose.runtime.derivedStateOf { dim.value > 0f } }
        if (dimmed) Box(Modifier.fillMaxSize().drawBehind { drawRect(Color.Black, alpha = 0.62f * dim.value) })
        AnimatedVisibility(
            visible,
            enter = slideInHorizontally(tween(fx.fadeInMs + 200, easing = Settle)) { it },
            exit = slideOutHorizontally(tween(fx.fadeOutMs + 140, easing = Leave)) { it },
        ) {
            Column(
                Modifier.padding(top = 18.dp, end = 18.dp, bottom = 18.dp).fillMaxHeight().fillMaxWidth(0.49f)
                    .focusShadow { 1f }
                    // Opaque: at 97% the page's words read faintly through the list.
                    .background(Color(0xFF15171A), RoundedCornerShape(24.dp))
                    .focusGroup()
                    // Held only while open: on its way out, focus goes back to what opened it.
                    .focusProperties { exit = { if (open.value) FocusRequester.Cancel else FocusRequester.Default } }
                    .onPreviewKeyEvent { open.value && it.key == Key.DirectionLeft }
                    .padding(start = 26.dp, end = 26.dp, top = 28.dp, bottom = 12.dp),
            ) {
                SoftSwap(offering) { Eyebrow(if (it) "Add a source" else "Choose a source") }
                Spacer(Modifier.height(6.dp))
                Text(sourceSubtitle(model, d), style = H.label.copy(fontSize = 21.sp_(), fontWeight = FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(18.dp))
                SoftSwap(offering, Modifier.fillMaxWidth()) { offers ->
                    if (offers) SourceOffer(model) else StreamList(model, held.takeUnless { offering }, d.name, Modifier.fillMaxWidth(), coming)
                }
            }
        }
    }
}

private fun sourceSubtitle(model: AppModel, d: Screen.Detail): String {
    val v = model.meta?.videos?.firstOrNull { it.id == model.streamsFor }
    return if (v != null) "${d.name} · S${v.season}:E${v.episode} ${v.label}" else d.name
}
