package app.harbor.tv

import app.harbor.core.home.longOut
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import kotlinx.coroutines.launch
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.Alignment
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.outlined.SearchOff
import androidx.compose.animation.core.tween
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text


/**
 * Home and the other rail places in one screen. Back from a page goes to the rail;
 * Back on the rail goes Home; Back on Home's rail leaves the app.
 */
@OptIn(ExperimentalComposeUiApi::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun BrowseScreen(model: AppModel) {
    val railEntry = remember { FocusRequester() }
    val pageFirst = remember { FocusRequester() }
    var railOpen by remember { mutableStateOf(false) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var asked by remember { mutableIntStateOf(0) }
    // The page takes focus once it has something to focus: at launch, and after each pick on the rail.
    var focusPage by remember { mutableIntStateOf(1) }
    var pageFocused by remember { mutableStateOf(false) }
    val spots = remember { HashMap<Place, HashMap<String, FocusRequester>>() }
    // The page on screen, by place and profile: another profile's page of the same place is another page.
    var shownPage by remember { mutableStateOf<Pair<Place, String?>?>(null) }
    // The sidebar opens when it is asked for, by Left or Back, and never by itself: when the card in
    // focus goes away (a row refreshed, a search's results changed), Android hands the focus to the
    // first thing on screen, which is the sidebar.
    var railAsked by remember { mutableStateOf(false) }
    val openRail = { railAsked = true; runCatching { railEntry.requestFocus() }; railAsked = false }
    val ready = when (model.place) {
        Place.Home -> !model.homeBare
        Place.Movies, Place.Shows, Place.Discover, Place.Anime -> !model.placeRows[model.place].isNullOrEmpty() ||
            (model.placeNote[model.place] != null && model.canTryAgain(model.place)) ||
            (model.place == Place.Anime && model.continueWatching(ContinueKind.Anime).isNotEmpty())
        Place.Library -> model.saved.isNotEmpty() || model.continueWatching.isNotEmpty()
        Place.Settings -> true
        Place.Search -> true
    }
    // Kept composed under another page (a title opened straight from the TV's home screen), this
    // one asks for nothing: focus taken here sits on a card nobody sees, and the remote is dead.
    val offstage = LocalOffstage.current
    val page = model.place to model.active?.syncId
    LaunchedEffect(focusPage, page, ready, offstage) {
        if (offstage || focusPage == 0 || !ready) return@LaunchedEffect
        // The first card is composed a few frames after its data; ask until it exists.
        // A request can be taken before the card is placed and do nothing, so check where focus went.
        repeat(40) { turn ->
            if (focusPage == 0) return@LaunchedEffect
            // Not until the new place's page is on screen: during the fade the old one still is,
            // and focus given to it is lost again when it goes.
            if (shownPage == page) {
                // The card left last, asked for at this moment: the page does not recompose as focus
                // moves, so the first card it was composed with can be an old one.
                val own = spots[model.place].orEmpty()
                val took = listOfNotNull(own[model.returnTo[model.place]], pageFirst).any { runCatching { it.requestFocus() }.isSuccess }
                // Neither is on screen, and won't be: any card that is does, rather than leave the remote on the sidebar.
                if (!took && turn >= 8) own.values.any { runCatching { it.requestFocus() }.isSuccess }
                asked++
            }
            kotlinx.coroutines.delay(60)
        }
        // Nothing here to land on: the sidebar, so the remote is never nowhere.
        if (!pageFocused && !railOpen) openRail()
    }

    // What had the focus went away: the page takes it again, on the card left or its first.
    LaunchedEffect(pageFocused, railOpen, offstage, model.menu == null) {
        if (pageFocused || railOpen || offstage || model.menu != null) return@LaunchedEffect
        repeat(2) { androidx.compose.runtime.withFrameNanos { } }
        focusPage++
    }

    // A profile picked from the rail's menu: its page takes focus, as at launch.
    val profile = model.active?.syncId
    var lastProfile by remember { mutableStateOf(profile) }
    LaunchedEffect(profile) {
        if (profile != lastProfile) { lastProfile = profile; focusPage++ }
    }

    // Back on show after being kept underneath: the page takes focus again, on the card left.
    var wasOffstage by remember { mutableStateOf(false) }
    LaunchedEffect(offstage) {
        if (!offstage && wasOffstage) focusPage++
        wasOffstage = offstage
    }

    BackHandler(enabled = !offstage && (!railOpen || model.place != Place.Home)) {
        // Asked for the sidebar, a page still waiting to take the focus gives up on it.
        if (!railOpen) openRail()
        else {
            model.go(Place.Home)
            // The rail's entry moves to Home on the next frame; focus follows it there.
            scope.launch { androidx.compose.runtime.withFrameNanos { }; openRail() }
        }
    }

    TellFocus { asked }
    Box(Modifier.fillMaxSize().onPreviewKeyEvent {
        // Asked for only while Left is down: a card that goes away later must not count as asking.
        railAsked = it.type == KeyEventType.KeyDown && it.key == Key.DirectionLeft
        if (it.type == KeyEventType.KeyDown) {
            // Somebody moves on: a page still asking for the focus must not pull it back.
            focusPage = 0
        }
        false
    }) {
        // No focusRestorer: on coming back into a page it restored the lazy row itself, which drew
        // no focus at all. The page's card is chosen by `spots` and `returnTo` instead.
        // Keyed by the profile too: switching from the rail fades the page through to the new one's.
        FadeThrough(model.place to model.active?.syncId) { (place, profile) ->
            key(place, profile) {
                val own = remember { HashMap<String, FocusRequester>() }
                spots[place] = own
                androidx.compose.runtime.SideEffect { shownPage = place to profile }
                androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides PageScroll, LocalSpotRequesters provides own) { Box(Modifier.fillMaxSize().onFocusChanged {
                    pageFocused = it.hasFocus
                    // It has it: asking on, even once more, would take the focus back from a quick Left.
                    if (it.hasFocus && shownPage == page) focusPage = 0
                }) {
                when (place) {
                    Place.Home -> HomePage(model, pageFirst)
                    Place.Movies, Place.Shows, Place.Discover, Place.Anime -> ShelfPage(model, place, model.placeRows[place].orEmpty(), pageFirst)
                    Place.Library -> LibraryPage(model, pageFirst)
                    Place.Search -> SearchPage(model, pageFirst)
                    Place.Settings -> SettingsPage(model, pageFirst)
                }
            } }
            }
        }
        Rail(model, railEntry, onOpen = { railOpen = it }, onLeave = { focusPage++ }, mayEnter = {
            // Not asked for: the page's own card went away. The page takes the focus again.
            (railAsked || !ready).also { if (!it) focusPage++ }
        }) { p ->
            model.go(p)
            focusPage++
        }
    }
}

/**
 * Compose tells of a focus that moved only as it next changes something on screen. After a card in
 * focus went away nothing may change for a while: this is that change, and draws nothing.
 */
@Composable
private fun TellFocus(asked: () -> Int) {
    val n = asked()
    androidx.compose.runtime.SideEffect { n.hashCode() }
}

internal val Gutter = 40.dp
/**
 * How far down the screen a feature page holds its focused row's cards. Scrolling to a focused
 * card measures it as drawn, lifted: it is the lifted card's top that comes to this line.
 */
internal const val FocusLine = 0.5f
/** From the top of a row's heading to the top of its focused, lifted card. */
internal val RowHeadRoom = 45.dp
/**
 * Where a page's words and rows start: the side of tvOS's safe area (80 pt at 1080p). The rail
 * is hidden until it is wanted, so pages run full width under it.
 */
internal val PageEdge = 48.dp

/** A row's poster: about six and a half across, as the Apple TV app's rows hold. */
@Composable
internal fun cardWidth() = ((LocalConfiguration.current.screenWidthDp - PageEdge.value) / 6.8f).dp

/** The wide cards (Continue watching, episodes): about three and a half across. */
@Composable
private fun wideWidth() = ((LocalConfiguration.current.screenWidthDp - PageEdge.value) / 3.45f).dp

@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
internal fun Section(
    title: String, edge: androidx.compose.ui.unit.Dp = PageEdge, startIndex: Int = 0,
    /** The cards' ids and stage pictures, on a page that makes the next pictures ahead. */
    ahead: AheadCards? = null,
    /** The addon the row comes from, said quietly after its name. */
    from: String? = null,
    content: LazyListScope.() -> Unit,
) {
    // The row the focus is in says so: its heading brightens and a chevron comes after it, as the
    // Apple TV app marks the row in play; the others step back.
    var inRow by remember { mutableStateOf(false) }
    val fx = LocalFx.current
    val lit by androidx.compose.animation.core.animateFloatAsState(if (inRow) 1f else 0f, tween(fx.liftMs + 80), label = "rowLit")
    val state = rememberLazyListState((startIndex - 1).coerceAtLeast(0))
    val rows = LocalAheadRows.current
    val entry = if (rows != null && ahead != null) remember(ahead, state) { AheadRows.Row(ahead, state) } else null
    if (entry != null) DisposableEffect(entry) {
        rows!!.rows[title] = entry
        onDispose { if (rows.rows[title] === entry) rows.rows.remove(title) }
    }
    Column(Modifier.onFocusChanged { inRow = it.hasFocus }.then(if (entry != null) Modifier.onPlaced { entry.y = it.positionInRoot().y } else Modifier)) {
        Row(Modifier.padding(start = edge, bottom = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = H.headline, modifier = Modifier.litBy { 0.66f + 0.34f * lit })
            Text(
                "›", style = H.headline.copy(fontSize = 24.sp_()),
                modifier = Modifier.padding(start = 8.dp, bottom = 2.dp).graphicsLayer { alpha = lit; translationX = (1f - lit) * -6.dp.toPx() },
            )
            SoftSwap(from) { name ->
                if (name != null) Text(name, style = H.body.copy(fontSize = 14.sp_(), color = H.dim), maxLines = 1, modifier = Modifier.padding(start = 12.dp, top = 3.dp))
            }
        }
        androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) { LazyRow(
            state = state,
            // Room above and below for a card's lift and shadow.
            contentPadding = PaddingValues(start = edge, end = edge, top = 16.dp, bottom = 18.dp),
            horizontalArrangement = Arrangement.spacedBy(CardGap),
            content = content,
        ) }
    }
}

/**
 * A feature page's rows as the stage needs them: the picture behind each card and where the
 * cards are. While the focus rests, the pictures it can move to next are made ahead (the cards
 * either side, and the card it would land on in the rows above and below), so the picture
 * behind the page changes on the same frame as the words over it.
 */
internal class AheadRows {
    class Row(val cards: AheadCards, val state: androidx.compose.foundation.lazy.LazyListState) { var y = 0f }
    /** By the row's title, which starts its cards' keys. */
    val rows = HashMap<String, Row>()
    /** The carousel's picture: what is above the top row. */
    var top: String? = null

    /** The pictures around the card `key` ("row/id"): right then left, and down then up. */
    fun around(key: String?): Ahead {
        val sorted = rows.entries.sortedBy { it.value.y }
        val at = if (key == null) -1 else sorted.indexOfFirst { (title, r) -> key.startsWith("$title/") && key.substring(title.length + 1) in r.cards.ids }
        // The carousel (or anything above the rows): down goes to the top row's first card.
        if (at < 0) return Ahead(across = listOfNotNull(sorted.firstOrNull()?.value?.let { landing(it, 0) }))
        val (title, r) = sorted[at]
        val i = r.cards.ids.indexOf(key!!.substring(title.length + 1))
        // Up and down land on the card nearest the focused one's middle, as focus search does.
        val x = r.state.layoutInfo.visibleItemsInfo.firstOrNull { it.index == i }?.let { it.offset + it.size / 2 }
        return Ahead(
            beside = listOfNotNull(r.cards.at(i + 1), r.cards.at(i - 1)),
            across = listOfNotNull(
                x?.let { sorted.getOrNull(at + 1)?.value?.let { below -> landing(below, x) } },
                if (at == 0) top else x?.let { sorted.getOrNull(at - 1)?.value?.let { above -> landing(above, x) } },
            ),
        )
    }

    private fun landing(r: Row, x: Int): String? = r.state.layoutInfo.visibleItemsInfo
        .minByOrNull { if (x >= it.offset && x < it.offset + it.size) 0 else minOf(kotlin.math.abs(it.offset - x), kotlin.math.abs(it.offset + it.size - x)) }
        ?.let { r.cards.at(it.index) }
}

/** A row's cards for [AheadRows]: their ids, and the stage's picture for each, worked out only when asked. */
internal class AheadCards(val ids: List<String>, private val picture: (Int) -> String?) {
    fun at(i: Int): String? = if (i in ids.indices) picture(i) else null
}

internal val LocalAheadRows = androidx.compose.runtime.staticCompositionLocalOf<AheadRows?> { null }

/**
 * A row that has gone up past the line the focused row sits on fades away, so the rows never
 * run under the words at the top. Read while drawing only: moving composes nothing.
 * `gone` and `whole`: how far down the screen its top is when it has faded out, and when it is
 * all there (a feature page's rows by default; a grid's lines pass much nearer the top).
 */
@Composable
internal fun Modifier.fadeAbove(gone: Float = 0.12f, whole: Float = 0.36f): Modifier {
    val y = remember { androidx.compose.runtime.mutableFloatStateOf(0f) }
    val screen = with(androidx.compose.ui.platform.LocalDensity.current) { LocalConfiguration.current.screenHeightDp.dp.toPx() }
    return this
        .onPlaced { y.floatValue = it.positionInParent().y }
        .graphicsLayer {
            alpha = ((y.floatValue - screen * gone) / (screen * (whole - gone))).coerceIn(0f, 1f)
            compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.ModulateAlpha
        }
}

/**
 * Which card a page hands focus to when it opens: the one left last time if it is still there,
 * else the first. Back from a title lands on the card that opened it, as on the Mac.
 */
internal class Spot(model: AppModel, val place: Place, keys: List<String>, private val requesters: HashMap<String, FocusRequester>) {
    var previewId by mutableStateOf<String?>(null)
    private val returns = model.returnTo
    val target: String? = returns[place]?.takeIf { it in keys } ?: keys.firstOrNull()
    /** Every card can be asked for by its key; the page's first card also answers to `first`. */
    fun modifier(key: String, first: FocusRequester): Modifier {
        val own = Modifier.focusRequester(requesters.getOrPut(key) { FocusRequester() })
        return if (key == target) own.focusRequester(first) else own
    }
    fun left(key: String) { returns[place] = key }
    /** The target's place in `row`, so the row opens scrolled to it. */
    fun indexIn(row: String, ids: List<String>): Int = target?.takeIf { it.startsWith("$row/") }?.let { ids.indexOf(it.removePrefix("$row/")) }?.coerceAtLeast(0) ?: 0
}

/**
 * The page's [Spot], the same one until its cards change. A new one at every composition made
 * every row and card on screen compose again for any change to the page.
 */
@Composable
private fun rememberSpot(model: AppModel, place: Place, keys: List<String>): Spot {
    val requesters = LocalSpotRequesters.current
    return remember(place, keys, requesters) { Spot(model, place, keys, requesters) }
}

/** Continue Watching of a kind, the same list while its titles are: a filtered one is new every time asked. */
@Composable
private fun rememberGoing(model: AppModel, kind: ContinueKind): List<LibItem> {
    val now = model.continueWatching(kind)
    return remember(now) { now }
}

/** The focus requesters of the page's cards, by key, so the page can return to any of them. */
internal val LocalSpotRequesters = androidx.compose.runtime.staticCompositionLocalOf { HashMap<String, FocusRequester>() }

/** The page's vertical scroll, kept in the model while the page is away. */
@Composable
private fun rememberPageList(model: AppModel, place: Place): androidx.compose.foundation.lazy.LazyListState {
    val saved = model.scrollOf[place]
    val state = rememberLazyListState(saved?.first ?: 0, saved?.second ?: 0)
    DisposableEffect(state) { onDispose { model.scrollOf[place] = state.firstVisibleItemIndex to state.firstVisibleItemScrollOffset } }
    return state
}

/** What each page's top last said, so coming back to a page doesn't open on an empty top. */
private val spotlights = HashMap<Place, Spotlight>()

private const val CONTINUE = "Continue watching"
private const val NEW = "New episodes"
private const val SOON = "Coming soon"
private const val HERO = "hero/play"

private fun keysOf(hero: Boolean, continueWatching: List<LibItem>, rows: List<Row>, fresh: List<NewEpisode> = emptyList(), soon: List<NewEpisode> = emptyList()): List<String> =
    listOfNotNull(HERO.takeIf { hero }) + continueWatching.map { "$CONTINUE/${it._id}" } + fresh.map { "$NEW/${it.key}" } + soon.map { "$SOON/${it.key}" } +
        rows.flatMap { r -> r.items.map { "${r.title}/${it.id}" } }

/**
 * A page after the Apple TV app's Home. Opened, the featured carousel fills the screen with
 * only the first row's top under it. Going down, the carousel's words leave, the rows rise to
 * the lower half and the top tells of the focused card, whose picture (and, after a rest, its
 * trailer) the stage shows behind. The focused row always sits on the same line.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun FeaturePage(
    model: AppModel, place: Place, slides: List<Meta>, spot: Spot, first: FocusRequester,
    top: (@Composable () -> Unit)? = null, rankRows: List<Row> = emptyList(), rows: LazyListScope.((Spotlight) -> Unit) -> Unit,
) {
    val back = model.returnTo[place]
    val offstage = LocalOffstage.current
    var heroMode by remember { mutableStateOf(slides.isNotEmpty() && (back == null || back == HERO || back.startsWith("$FILTER/"))) }
    var slide by remember { mutableStateOf(slides.firstOrNull()) }
    var spotlight by remember { mutableStateOf(spotlights[place]) }
    val aheadRows = remember { AheadRows() }
    var card by remember { mutableStateOf(back) }
    val onSpot: (Spotlight) -> Unit = remember {
        { s ->
            heroMode = false
            spotlight = s
            spotlights[place] = s
            card = model.returnTo[place]
        }
    }
    val hero = heroMode && slides.isNotEmpty()
    // Each slide's place in its catalog, for the small capitals over its logo.
    val ranks = remember(slides, rankRows) { slides.associate { m -> m.id to rankRows.sortedByDescending { it.title.startsWith("Popular", true) }.firstNotNullOfOrNull { r -> r.items.indexOfFirst { it.id == m.id }.takeIf { it >= 0 }?.let { rankLabel(r.title, it) } } } }
    val heroPicture = if (slides.isNotEmpty()) slide?.let { it.background ?: backdropOf(it.id) } else null
    val list = rememberPageList(model, place)
    // Back up to the carousel: the whole of it comes back, from the top.
    LaunchedEffect(hero) { if (hero && (list.firstVisibleItemIndex > 0 || list.firstVisibleItemScrollOffset > 0)) list.animateScrollToItem(0) }
    val screen = LocalConfiguration.current.screenHeightDp
    val scroll = remember { FeatureScroll { heroMode } }
    Box(Modifier.fillMaxSize()) {
        FeatureHeader(hero, slide, heroPicture, aheadRows, spot, brief = slides.isEmpty() && top != null, card = { card }, spotlight = { spotlight })
        androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides scroll, LocalAheadRows provides aheadRows) {
            LazyColumn(
                Modifier.fillMaxSize(), state = list, verticalArrangement = Arrangement.spacedBy(6.dp),
                // Room under the last row, so it too can rise to the focus line.
                contentPadding = PaddingValues(bottom = (screen * 0.5f).dp),
            ) {
                if (slides.isNotEmpty()) item(key = "hero") {
                    Box(Modifier.onFocusChanged { if (it.hasFocus) { heroMode = true } }) {
                        HeroCarousel(
                            slides, PageEdge, spot.modifier(HERO, first), compact = place == Place.Home, shown = hero && !offstage, onFocus = { spot.left(HERO) }, onSlide = { slide = it },
                            resumes = { m -> model.partWay(m) != null },
                            onPlay = { m ->
                                val left = model.partWay(m)
                                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                                // A film goes straight to its sources; a series opens on its episodes,
                                // unless one was left part-way: that one carries on.
                                if (m.type == "movie") model.play(m.type, m.imdb_id ?: m.id, carryOn = left != null)
                                else left?.state?.video_id?.let { model.play(m.type, it, carryOn = true) }
                            },
                            onInfo = { m -> model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster)) },
                            top = top,
                            eyebrow = { ranks[it.id] },
                        )
                    }
                } else {
                    // No carousel (Anime): the top is the focused card's from the start. The
                    // filters sit at the head of the room the words take, so the first row
                    // starts on the focus line like every row after it.
                    item(key = "top") { Box(Modifier.fillMaxWidth().height((screen * FocusLine).dp - RowHeadRoom - 4.dp)) { top?.invoke() } }
                }
                rows(onSpot)
            }
        }
    }
}

/** A move within a row changes the header without recomposing the list underneath. */
@Composable
private fun FeatureHeader(
    hero: Boolean, slide: Meta?, heroPicture: String?, rows: AheadRows, shelf: Spot, brief: Boolean,
    card: () -> String?, spotlight: () -> Spotlight?,
) {
    val spot = spotlight()
    androidx.compose.runtime.SideEffect { rows.top = heroPicture }
    if (!LocalOffstage.current) PrefetchStage(rows, if (hero) null else card())
    StageOf(
        image = if (hero) heroPicture else spot?.picture,
        trailer = if (hero) slide else spot?.trailer?.takeIf { it.id == shelf.previewId },
        trailerWaitMs = if (hero) 1_000L else 450L,
        trailerHeight = if (hero) Trailers.bigHeight else LocalFx.current.trailerHeight,
        dim = if (hero) 0f else 0.3f,
        drift = hero,
    )
    InfoPane(spot, visible = !hero, edge = PageEdge, brief = brief)
}

/**
 * How a feature page scrolls: in the rows, the focused card's row is put on one line a little
 * under the middle, every time, as the Apple TV app holds its focused row still while the rows
 * move. On the carousel nothing scrolls here; the page goes back to its top instead.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
private class FeatureScroll(private val heroMode: () -> Boolean) : androidx.compose.foundation.gestures.BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float =
        if (heroMode()) 0f else offset - containerSize * FocusLine
}

/** Popular films and series in turn, as the Mac's Home hero mixes them; before they are sorted out, only what is surely at home. */
private fun homeSlides(featured: List<Meta>?, rows: List<Row>): List<Meta> {
    val films = rows.firstOrNull { it.title == POPULAR_FILMS }?.items.orEmpty()
    val series = rows.firstOrNull { it.title == POPULAR_SHOWS }?.items.orEmpty()
    return heroSlides(featured ?: popularSlides(films, series).filter { longOut(it) })
}

@Composable
private fun HomePage(model: AppModel, first: FocusRequester) {
    val width = cardWidth()
    // A kid profile's page is the Mac's Kids page: its own hero and shelves, nothing of the grown-ups'.
    val kid = model.kid
    val slides = remember(model.rows, model.kidHero, model.homeHero) { if (kid) heroSlides(model.kidHero) else homeSlides(model.homeHero, model.rows) }
    val going = rememberGoing(model, ContinueKind.Titles)
    val spot = rememberSpot(model, Place.Home, if (kid) keysOf(slides.isNotEmpty(), going, model.rows) else keysOf(slides.isNotEmpty(), going, model.rows, model.newEpisodes, model.comingSoon))
    FeaturePage(model, Place.Home, slides, spot, first, rankRows = model.rows) { onSpot ->
        if (!kid && model.update != null) item(key = "update") { UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(horizontal = PageEdge)) }
        if (going.isNotEmpty()) item(key = "continue") { Box(Modifier.fadeAbove()) { ContinueSection(model, going, spot, first, PageEdge, onSpot) } }
        if (!kid) {
            if (model.newEpisodes.isNotEmpty()) item(key = "new") { Box(Modifier.fadeAbove()) { NewEpisodesSection(model, spot, first, onSpot) } }
            if (model.comingSoon.isNotEmpty()) item(key = "soon") { Box(Modifier.fadeAbove()) { ComingSoonSection(model, spot, first, onSpot) } }
        }
        if (model.homeShort && model.homeBare) item(key = "short") {
            EmptyNote(androidx.compose.material.icons.Icons.Outlined.SearchOff, "Nothing to show", "Check that this TV is online. Loaf keeps trying.")
        }
        metaRows(model, model.rows, spot, first, width, onSpot)
    }
}

@Composable
private fun ContinueSection(model: AppModel, going: List<LibItem>, spot: Spot, first: FocusRequester, edge: androidx.compose.ui.unit.Dp, onSpot: (Spotlight) -> Unit = {}) {
    val width = wideWidth()
    val now = remember(going) { System.currentTimeMillis() }
    val ahead = remember(going) { AheadCards(going.map { it._id }) { going[it].stagePicture() } }
    Section(CONTINUE, edge, spot.indexIn(CONTINUE, ahead.ids), ahead) {
        items(going, key = { it._id }) { c ->
            val key = "$CONTINUE/${c._id}"
            // A press opens the title's page on its Resume, so another episode can be picked first.
            WideCard(c, width, spot.modifier(key, first).holdMenu(model) { continueMenu(model, c, it) }, { spot.left(key); onSpot(c.spotlight()) }, model.newCount(c._id), model.continuePicture(c), countdown(c, now)) {
                model.openDetail(Screen.Detail(c.type, c._id, c.name, c.poster, c.state?.video_id))
            }
        }
    }
}

/** Episodes out since their show was last watched; a card opens the show on that episode. */
@Composable
private fun NewEpisodesSection(model: AppModel, spot: Spot, first: FocusRequester, onSpot: (Spotlight) -> Unit) {
    val width = wideWidth()
    val ahead = remember(model.newEpisodes) { val l = model.newEpisodes; AheadCards(l.map { it.key }) { l[it].stagePicture() } }
    Section(NEW, PageEdge, spot.indexIn(NEW, ahead.ids), ahead) {
        items(model.newEpisodes, key = { it.key }) { ep ->
            val key = "$NEW/${ep.key}"
            NewEpisodeCard(ep, width, spot.modifier(key, first).holdMenu(model) { newEpisodeMenu(model, ep, it) }, { spot.left(key); onSpot(ep.spotlight("New")) }) {
                model.openDetail(Screen.Detail("series", ep.seriesId, ep.seriesName, ep.poster, ep.videoId))
            }
        }
    }
}

/** The next episode of each show the profile follows, due in the coming month; the corner says when. */
@Composable
private fun ComingSoonSection(model: AppModel, spot: Spot, first: FocusRequester, onSpot: (Spotlight) -> Unit) {
    val width = wideWidth()
    val now = remember(model.comingSoon) { System.currentTimeMillis() }
    val ahead = remember(model.comingSoon) { val l = model.comingSoon; AheadCards(l.map { it.key }) { l[it].stagePicture() } }
    Section(SOON, PageEdge, spot.indexIn(SOON, ahead.ids), ahead) {
        items(model.comingSoon, key = { it.key }) { ep ->
            val key = "$SOON/${ep.key}"
            val due = NewEpisodes.whenDue(ep.released, now)
            NewEpisodeCard(ep, width, spot.modifier(key, first), { spot.left(key); onSpot(ep.spotlight(due)) }, badge = due, still = false) {
                model.openDetail(Screen.Detail("series", ep.seriesId, ep.seriesName, ep.poster))
            }
        }
    }
}

private const val FILTER = "filter"
private const val ALL = "All"

/** The genres over Movies and Shows, as Prime Video and Fire TV put filters at the top. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun FilterRow(model: AppModel, place: Place, genres: List<String>, genre: String?, spot: Spot, first: FocusRequester) {
    val chipStart = genres.indexOf(genre ?: ALL).coerceAtLeast(0)
    // Picking a genre swaps the page under the chip, which takes the focus with it; the new
    // page's row hands it straight back to the chip that was pressed.
    val requesters = LocalSpotRequesters.current
    LaunchedEffect(Unit) {
        val key = pickedChip ?: return@LaunchedEffect
        pickedChip = null
        repeat(20) { if (requesters[key] != null && runCatching { requesters[key]?.requestFocus() }.isSuccess) return@LaunchedEffect; kotlinx.coroutines.delay(32) }
    }
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
        LazyRow(
            state = rememberLazyListState((chipStart - 2).coerceAtLeast(0)),
            // The filters start after the sidebar's pill, on its line, and fade out under it as
            // they scroll; the padding is room for a chip's lift and shadow inside that fade.
            modifier = Modifier.padding(start = RailHint.end + 4.dp).fadeEdges(start = 22.dp, end = 40.dp),
            contentPadding = PaddingValues(start = 14.dp, end = Gutter, top = 16.dp, bottom = 22.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            items(genres, key = { it }) { g ->
                val key = "$FILTER/$g"
                FilterChip(g, chosen = g == (genre ?: ALL), modifier = spot.modifier(key, first).onFocusChanged { if (it.isFocused) spot.left(key) }) {
                    if (g != (genre ?: ALL)) pickedChip = key
                    model.pickGenre(place, g.takeIf { it != ALL })
                }
            }
        }
    }
}

/** The chip just pressed, for the page it brings to give focus back to. */
private var pickedChip: String? = null

/**
 * Movies, Shows, Discover and Anime: a feature page like Home, with the genres over its
 * carousel. A genre shows its titles in a grid that loads more on the way down.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun ShelfPage(model: AppModel, place: Place, rows: List<Row>, first: FocusRequester) {
    val width = cardWidth()
    val note = model.placeNote[place].takeIf { rows.isEmpty() }
    // What was left part-way of anime, where the profile keeps it off Home. It doesn't wait for the page's own rows.
    val going = if (place == Place.Anime) rememberGoing(model, ContinueKind.Anime) else emptyList()
    if (rows.isEmpty() && going.isEmpty()) {
        StageOf(null)
        if (note != null) PlaceNote(model, place, note, first)
        else Column(Modifier.padding(top = 120.dp), verticalArrangement = Arrangement.spacedBy(40.dp)) { repeat(2) { ShimmerRow(width) } }
        return
    }
    val genre = model.pickedGenre[place]
    // Discover has no genres to filter by, so no filter row.
    val genres = remember(place, model.genresFor(place)) { model.genresFor(place).takeIf { it.isNotEmpty() }?.let { listOf(ALL) + it }.orEmpty() }
    val picked = genre?.let { model.genreTitles["${place.name}/$it"] }
    if (genre != null) return GenreGrid(model, place, genres, genre, picked, first)
    // Anime has no carousel: MyAnimeList has posters only, and its ids open through Kitsu.
    val slides = remember(rows) { if (place == Place.Anime) emptyList() else heroSlides(rows.first().items) }
    val keys = listOfNotNull(HERO.takeIf { slides.isNotEmpty() }) + genres.map { "$FILTER/$it" } +
        going.map { "$CONTINUE/${it._id}" } + rows.flatMap { r -> r.items.map { "${r.title}/${it.id}" } } + (if (place == Place.Discover) collectionRowKeys else emptyList())
    val spot = rememberSpot(model, place, keys)
    val filters: (@Composable () -> Unit)? = if (genres.isEmpty()) null else ({ FilterRow(model, place, genres, null, spot, first) })
    val again = remember { FocusRequester() }
    FeaturePage(model, place, slides, spot, first, top = filters, rankRows = remember(rows) { rows.take(1) }) { onSpot ->
        if (going.isNotEmpty()) item(key = "continue") { Box(Modifier.fadeAbove()) { ContinueSection(model, going, spot, first, PageEdge, onSpot) } }
        if (rows.isEmpty()) item(key = "rest") {
            if (note != null) Box(Modifier.padding(top = 24.dp)) { PlaceNote(model, place, note, again) } else ShimmerRow(width, Modifier.padding(top = 12.dp))
        }
        if (place == Place.Discover) {
            // Discover has the curated collections after its first rows, as the Mac's has.
            metaRows(model, rows.take(3), spot, first, width, onSpot)
            item(key = "collections") { Box(Modifier.fadeAbove()) { CollectionsRow(model, spot, first, width, onSpot) } }
            metaRows(model, rows.drop(3), spot, first, width, onSpot)
        } else metaRows(model, rows, spot, first, width, onSpot)
    }
}

/** A genre's titles, a grid under the filters; the stage shows the focused title faintly behind. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun GenreGrid(model: AppModel, place: Place, genres: List<String>, genre: String, picked: List<Meta>?, first: FocusRequester) {
    val perLine = gridColumns(cardWidth())
    // The posters share the line out evenly, so the grid ends at the same edge as the rows do.
    val room = LocalConfiguration.current.screenWidthDp - PageEdge.value - Gutter.value
    val width = ((room - CardGap.value * (perLine - 1)) / perLine).dp
    val lines = remember(picked, perLine) { picked.orEmpty().chunked(perLine) }
    val keys = remember(genres, genre, picked) {
        genres.map { "$FILTER/$it" } + picked.orEmpty().map { "$genre/${it.id}" }
    }
    val spot = rememberSpot(model, place, keys)
    var focusedMeta by remember { mutableStateOf<Meta?>(null) }
    // Before a title has focus, the genre's first title stands behind, drifting in.
    val behind = focusedMeta ?: picked?.firstOrNull()
    StageOf(behind?.let { it.background ?: backdropOf(it.id) }, dim = 0.62f, drift = focusedMeta == null)
    val screen = LocalConfiguration.current.screenHeightDp
    // The pill names the place and the lit filter the genre, so the grid needs no title of its
    // own: its first line sits on the line every focused line comes to.
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides GridScroll) {
    LazyColumn(Modifier.fillMaxSize(), state = rememberPageList(model, place), contentPadding = PaddingValues(bottom = (screen * 0.42f).dp)) {
        // The filters leave with the first line: gone by the time they are a little off the top.
        item(key = "filters") { Box(Modifier.height((screen * GridLine).dp - 2.dp).fadeAbove(gone = -0.08f, whole = 0f)) { FilterRow(model, place, genres, genre, spot, first) } }
        when {
            "${place.name}/$genre" in model.genreFailed -> item(key = "failed") {
                Column(Modifier.fillMaxWidth().padding(top = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    EmptyNote(androidx.compose.material.icons.Icons.Outlined.SearchOff, "Couldn't load $genre", "Check that this TV is online, then try again.")
                    val chips = LocalSpotRequesters.current
                    FocusButton("Try again", Modifier.padding(top = 22.dp).arrive(genre, 1), primary = true) {
                        // The button goes with its note: the genre's own filter takes the focus.
                        runCatching { chips["$FILTER/$genre"]?.requestFocus() }
                        model.moreOfGenre(place)
                    }
                }
            }
            picked == null -> item(key = "loading") { ShimmerRow(width, Modifier.padding(top = 12.dp)) }
            picked.isEmpty() -> item(key = "none") { EmptyNote(androidx.compose.material.icons.Icons.Outlined.SearchOff, "Nothing in $genre right now", "Try another genre, or come back later.", Modifier.padding(start = PageEdge, top = 24.dp)) }
            else -> items(lines.size, key = { "line$genre/$it" }) { i ->
                androidx.compose.foundation.layout.Row(Modifier.gridFade().padding(start = PageEdge, end = Gutter, top = 12.dp, bottom = 18.dp), horizontalArrangement = Arrangement.spacedBy(CardGap)) {
                    lines[i].forEach { m ->
                        val key = "$genre/${m.id}"
                        PreviewCard(m, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, label = true, onFocus = {
                            spot.left(key)
                            focusedMeta = m
                            // Two lines from the end, the next page is asked for.
                            if (i >= lines.size - 2) model.moreOfGenre(place)
                        }) {
                            model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                        }
                    }
                }
            }
        }
    }
    }
}

/** How many posters fit across a grid line. */
@Composable
private fun gridColumns(width: androidx.compose.ui.unit.Dp): Int {
    val room = LocalConfiguration.current.screenWidthDp - PageEdge.value - Gutter.value
    // The nearest count: the grid then sizes its posters to fill the line.
    return kotlin.math.round((room + CardGap.value) / (width.value + CardGap.value)).toInt().coerceAtLeast(1)
}

/** "No. 3 · Popular movies" where a row is ranked; elsewhere only the row's name. */
private fun rankLabel(row: String, i: Int): String =
    if (Regex("(?i)^(popular|top|trending|featured)").containsMatchIn(row)) "No. ${i + 1} · $row" else row

private fun LazyListScope.metaRows(model: AppModel, rows: List<Row>, spot: Spot, first: FocusRequester, width: androidx.compose.ui.unit.Dp, onSpot: (Spotlight) -> Unit) {
    items(rows, key = { it.title }) { row ->
        Box(Modifier.fadeAbove()) {
            val ahead = remember(row.items) { val l = row.items; AheadCards(l.map { it.id }) { l[it].stagePicture() } }
            Section(row.title, startIndex = spot.indexIn(row.title, ahead.ids), ahead = ahead, from = addonLabel(row.title, row.addon).takeIf { model.addonNames }) {
                items(row.items, key = { m -> m.id }) { m ->
                    val key = "${row.title}/${m.id}"
                    PreviewCard(m, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, label = false, shelf = spot, onFocus = { spot.left(key); model.cardFocused(m.id); onSpot(m.spotlight()) }) {
                        model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                    }
                }
            }
        }
    }
}

private const val SAVED = "Saved"

@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun LibraryPage(model: AppModel, first: FocusRequester) {
    val width = cardWidth()
    var focusedPicture by remember { mutableStateOf<String?>(null) }
    GridStage(dim = 0.62f) { focusedPicture }
    val spot = rememberSpot(model, Place.Library, keysOf(false, model.continueWatching, listOf(Row(SAVED, model.saved))))
    val saved = model.scrollOf[Place.Library]
    val list = androidx.compose.foundation.lazy.rememberLazyListState(saved?.first ?: 0, saved?.second ?: 0)
    DisposableEffect(list) { onDispose { model.scrollOf[Place.Library] = list.firstVisibleItemIndex to list.firstVisibleItemScrollOffset } }
    // As many posters to a line as fit at the size every other row uses.
    val room = LocalConfiguration.current.screenWidthDp - PageEdge.value - Gutter.value
    val perLine = kotlin.math.round((room + CardGap.value) / (width.value + CardGap.value)).toInt().coerceAtLeast(1)
    val screen = LocalConfiguration.current.screenHeightDp
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides GridScroll) {
    // The sidebar's pill names the page; the rows start under it, the first on the line every
    // focused line comes to. Room under the last line lets it rise there too.
    LazyColumn(Modifier.fillMaxSize(), state = list, contentPadding = PaddingValues(top = (screen * GridLine).dp - RowHeadRoom, bottom = (screen * 0.42f).dp)) {
        // The row runs to the screen's edges, as on Home, so a lifted card is never cut.
        if (model.continueWatching.isNotEmpty()) item(key = "continue") {
            Box(Modifier.gridFade()) { ContinueSection(model, model.continueWatching, spot, first, edge = PageEdge) { focusedPicture = it.picture } }
        }
        item(key = "savedHead") {
            if (model.saved.isEmpty()) when (model.libraryState) {
                AppModel.LibraryState.Reading -> ShimmerRow(width)
                AppModel.LibraryState.Unread -> EmptyNote(
                    NavigationIcons.watchlist, "Couldn't load your library",
                    "Check that this TV is online. Loaf keeps trying.", Modifier.padding(top = 40.dp),
                )
                AppModel.LibraryState.Read -> EmptyNote(
                    NavigationIcons.watchlist, "Nothing saved yet",
                    "Titles you add to your library on any device show up here.", Modifier.padding(top = 40.dp),
                )
            } else Row(Modifier.gridFade().padding(start = PageEdge, top = 18.dp, bottom = 14.dp), verticalAlignment = Alignment.Bottom) {
                Text(SAVED, style = H.headline)
                Text("  ${model.saved.size}", style = H.headline.copy(color = H.faint))
            }
        }
        items(model.saved.chunked(perLine), key = { line -> "s" + line.first().id }) { line ->
            Row(Modifier.gridFade().padding(start = PageEdge, bottom = 26.dp), horizontalArrangement = Arrangement.spacedBy(CardGap)) {
                line.forEach { m ->
                    val key = "$SAVED/${m.id}"
                    PosterCard(m.name, m.poster, 0f, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, { spot.left(key); focusedPicture = m.background ?: backdropOf(m.id) }) {
                        model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                    }
                }
            }
        }
    }
    }
}

/** Why a place has nothing to show, with a way to ask again where that can help. */
@Composable
private fun PlaceNote(model: AppModel, place: Place, note: String, first: FocusRequester) {
    val again = model.canTryAgain(place)
    Column(Modifier.fillMaxSize().padding(horizontal = PageEdge), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        EmptyNote(androidx.compose.material.icons.Icons.Outlined.SearchOff, "Nothing to show", note)
        if (again) {
            FocusButton(
                if (place in model.placeTrying) "Trying again" else "Try again",
                Modifier.padding(top = 22.dp).arrive(place, 1).focusRequester(first), primary = true,
            ) { model.tryAgain(place) }
        }
    }
}

/** An empty place: a faint large icon, what is missing, and where it would come from. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun EmptyNote(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, hint: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().arrive(title, 0), horizontalAlignment = Alignment.CenterHorizontally) {
        androidx.compose.foundation.Image(icon, null, Modifier.size(72.dp), colorFilter = androidx.compose.ui.graphics.ColorFilter.tint(H.faint))
        Spacer(Modifier.height(16.dp))
        Text(title, style = H.title.copy(fontSize = 22.sp_()))
        Spacer(Modifier.height(6.dp))
        Text(hint, style = H.body.copy(color = H.dim), textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.widthIn(max = 420.dp))
    }
}


/**
 * How the page scrolls to the focused card. Android TV's own rule pulls every focused item to
 * 30% down the screen, which cut the hero's logo off while its Play button was already in view.
 * Here nothing moves while the item is wholly in view, with room under it for the line beneath a
 * card (the title, and an opened preview's facts); otherwise it comes up near the top, with room
 * for its row's title above it.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
internal object PageScroll : androidx.compose.foundation.gestures.BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float =
        if (offset >= 0f && offset + size <= containerSize * 0.91f) 0f else offset - containerSize * 0.14f
}

/** How far down the screen a grid page holds the line of cards the focus is in. */
internal const val GridLine = 0.2f

/**
 * How a grid page (the Library, a genre) scrolls: a whole line at a time. The line the focus is
 * in always comes to rest on the same line under the sidebar's pill, and what has gone above it
 * fades out ([gridFade]), so nothing is ever left half cut at the top of the screen.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
internal object GridScroll : androidx.compose.foundation.gestures.BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float = offset - containerSize * GridLine
}

/** A grid page's line or heading fading out as it passes up under the sidebar's pill. */
@Composable
internal fun Modifier.gridFade(): Modifier = fadeAbove(gone = 0.03f, whole = 0.1f)

/** Rows move only as far as the card needs, keeping the next card peeking in at the edge. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
internal object RowScroll : androidx.compose.foundation.gestures.BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float {
        val margin = containerSize * 0.12f
        return when {
            offset + size > containerSize - margin -> offset + size - (containerSize - margin)
            offset < margin -> offset - margin
            else -> 0f
        }
    }
}
