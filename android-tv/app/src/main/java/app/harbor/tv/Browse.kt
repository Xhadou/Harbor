package app.harbor.tv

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
    // The page takes focus once it has something to focus: at launch, and after each pick on the rail.
    var focusPage by remember { mutableIntStateOf(1) }
    var pageFocused by remember { mutableStateOf(false) }
    val spots = remember { HashMap<Place, HashMap<String, FocusRequester>>() }
    var shownPlace by remember { mutableStateOf<Place?>(null) }
    val ready = when (model.place) {
        Place.Home -> model.rows.isNotEmpty() || model.continueWatching.isNotEmpty()
        Place.Movies, Place.Shows -> !model.placeRows[model.place].isNullOrEmpty()
        Place.Discover, Place.Anime -> !model.placeRows[model.place].isNullOrEmpty() || model.placeNote[model.place] != null
        Place.Library -> model.saved.isNotEmpty() || model.continueWatching.isNotEmpty()
        Place.Settings -> true
        Place.Search -> true
    }
    LaunchedEffect(focusPage, model.place, ready) {
        if (focusPage == 0 || !ready) return@LaunchedEffect
        // The first card is composed a few frames after its data; ask until it exists.
        // A request can be taken before the card is placed and do nothing, so check where focus went.
        repeat(40) {
            // Not until the new place's page is on screen: during the fade the old one still is,
            // and focus given to it is lost again when it goes.
            if (shownPlace == model.place) {
                // The card left last, asked for at this moment: the page does not recompose as focus
                // moves, so the first card it was composed with can be an old one.
                val left = spots[model.place]?.get(model.returnTo[model.place])
                if (left == null || runCatching { left.requestFocus() }.isFailure) runCatching { pageFirst.requestFocus() }
            }
            kotlinx.coroutines.delay(60)
            if (shownPlace == model.place && pageFocused) { focusPage = 0; return@LaunchedEffect }
        }
    }

    // A profile picked from the rail's menu: its page takes focus, as at launch.
    val profile = model.active?.syncId
    var lastProfile by remember { mutableStateOf(profile) }
    LaunchedEffect(profile) {
        if (profile != lastProfile) { lastProfile = profile; focusPage++ }
    }

    BackHandler(enabled = !railOpen || model.place != Place.Home) {
        if (!railOpen) runCatching { railEntry.requestFocus() }
        else {
            model.go(Place.Home)
            // The rail's entry moves to Home on the next frame; focus follows it there.
            scope.launch { androidx.compose.runtime.withFrameNanos { }; runCatching { railEntry.requestFocus() } }
        }
    }

    Box(Modifier.fillMaxSize()) {
        // No focusRestorer: on coming back into a page it restored the lazy row itself, which drew
        // no focus at all. The page's card is chosen by `spots` and `returnTo` instead.
        // Keyed by the profile too: switching from the rail fades the page through to the new one's.
        FadeThrough(model.place to model.active?.syncId) { (place, profile) ->
            key(place, profile) {
                val own = remember { HashMap<String, FocusRequester>() }
                spots[place] = own
                androidx.compose.runtime.SideEffect { shownPlace = place }
                androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides PageScroll, LocalSpotRequesters provides own) { Box(Modifier.fillMaxSize().onFocusChanged { pageFocused = it.hasFocus }) {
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
        Rail(model, railEntry, onOpen = { railOpen = it }, onLeave = { focusPage++ }) { p ->
            model.go(p)
            focusPage++
        }
    }
}

internal val Gutter = 40.dp
/** Pages run under the closed rail, as the Mac's run under its sidebar; their words and rows start after it. */
internal val PageEdge = RailWidth + Gutter

@Composable
internal fun cardWidth() = (LocalConfiguration.current.screenWidthDp / 7.6f).dp

/** Continue Watching's wide cards: about three and a half across, as on the Mac. */
@Composable
private fun wideWidth() = ((LocalConfiguration.current.screenWidthDp - PageEdge.value) / 3.55f).dp

@OptIn(ExperimentalTvMaterial3Api::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
internal fun Section(title: String, edge: androidx.compose.ui.unit.Dp = PageEdge, startIndex: Int = 0, content: LazyListScope.() -> Unit) {
    Column {
        Text(title, style = H.label.copy(color = H.text, fontSize = 19.sp_()), modifier = Modifier.padding(start = edge, bottom = 6.dp))
        androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) { LazyRow(
            // A row that starts under the closed rail ends at its edge: cards scrolled past go out
            // of sight there instead of under its icons. A straight clip, cheap on every tier.
            modifier = if (edge >= RailWidth) Modifier.drawWithContent {
                clipRect(left = RailWidth.toPx(), top = -size.height, right = size.width * 2, bottom = size.height * 2) { this@drawWithContent.drawContent() }
            } else Modifier,
            state = rememberLazyListState((startIndex - 1).coerceAtLeast(0)),
            contentPadding = PaddingValues(horizontal = edge, vertical = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            content = content,
        ) }
    }
}

/**
 * Which card a page hands focus to when it opens: the one left last time if it is still there,
 * else the first. Back from a title lands on the card that opened it, as on the Mac.
 */
internal class Spot(model: AppModel, val place: Place, keys: List<String>, private val requesters: HashMap<String, FocusRequester>) {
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

private const val CONTINUE = "Continue watching"
private const val NEW = "New episodes"
private const val SOON = "Coming soon"
private const val HERO = "hero/play"

private fun keysOf(hero: Boolean, continueWatching: List<LibItem>, rows: List<Row>, fresh: List<NewEpisode> = emptyList(), soon: List<NewEpisode> = emptyList()): List<String> =
    listOfNotNull(HERO.takeIf { hero }) + continueWatching.map { "$CONTINUE/${it._id}" } + fresh.map { "$NEW/${it.key}" } + soon.map { "$SOON/${it.key}" } +
        rows.flatMap { r -> r.items.map { "${r.title}/${it.id}" } }

/** The hero first, then the page's rows. */
private fun LazyListScope.hero(model: AppModel, slides: List<Meta>, spot: Spot, first: FocusRequester) {
    if (slides.isEmpty()) return
    item(key = "hero") {
        HeroCarousel(
            slides, PageEdge, spot.modifier(HERO, first), onFocus = { spot.left(HERO) },
            onPlay = { m ->
                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                // A film goes straight to its sources; a series opens on its episodes.
                if (m.type == "movie") model.loadStreams(m.type, m.imdb_id ?: m.id)
            },
            onInfo = { m -> model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster)) },
        )
    }
}

/** Popular films and series in turn, as the Mac's Home hero mixes them. */
private fun homeSlides(rows: List<Row>): List<Meta> {
    val films = rows.firstOrNull { it.title == "Popular movies" }?.items.orEmpty()
    val series = rows.firstOrNull { it.title == "Popular series" }?.items.orEmpty()
    return heroSlides((0 until maxOf(films.size, series.size)).flatMap { listOfNotNull(films.getOrNull(it), series.getOrNull(it)) })
}

@Composable
private fun HomePage(model: AppModel, first: FocusRequester) {
    val width = cardWidth()
    val slides = remember(model.rows) { homeSlides(model.rows) }
    val spot = Spot(model, Place.Home, keysOf(slides.isNotEmpty(), model.continueWatching, model.rows, model.newEpisodes, model.comingSoon), LocalSpotRequesters.current)
    LazyColumn(Modifier.fillMaxSize(), state = rememberPageList(model, Place.Home), verticalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(bottom = 40.dp)) {
        hero(model, slides, spot, first)
        if (model.update != null) item(key = "update") { UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(horizontal = PageEdge)) }
        continueRow(model, spot, first, PageEdge)
        if (model.newEpisodes.isNotEmpty()) item(key = "new") { NewEpisodesSection(model, spot, first) }
        if (model.comingSoon.isNotEmpty()) item(key = "soon") { ComingSoonSection(model, spot, first) }
        metaRows(model, model.rows, spot, first, width)
    }
}

private fun LazyListScope.continueRow(model: AppModel, spot: Spot, first: FocusRequester, edge: androidx.compose.ui.unit.Dp) {
    if (model.continueWatching.isEmpty()) return
    item(key = "continue") { ContinueSection(model, spot, first, edge) }
}

@Composable
private fun ContinueSection(model: AppModel, spot: Spot, first: FocusRequester, edge: androidx.compose.ui.unit.Dp) {
    val width = wideWidth()
    Section(CONTINUE, edge, spot.indexIn(CONTINUE, model.continueWatching.map { it._id })) {
        items(model.continueWatching, key = { it._id }) { c ->
            val key = "$CONTINUE/${c._id}"
            WideCard(c, width, spot.modifier(key, first).holdMenu(model) { continueMenu(model, c, it) }, { spot.left(key) }, model.newCount(c._id)) {
                model.openDetail(Screen.Detail(c.type, c._id, c.name, c.poster, c.state?.video_id))
            }
        }
    }
}

/** Episodes out since their show was last watched; a card opens the show on that episode. */
@Composable
private fun NewEpisodesSection(model: AppModel, spot: Spot, first: FocusRequester) {
    val width = wideWidth()
    Section(NEW, PageEdge, spot.indexIn(NEW, model.newEpisodes.map { it.key })) {
        items(model.newEpisodes, key = { it.key }) { ep ->
            val key = "$NEW/${ep.key}"
            NewEpisodeCard(ep, width, spot.modifier(key, first).holdMenu(model) { newEpisodeMenu(model, ep, it) }, { spot.left(key) }) {
                model.openDetail(Screen.Detail("series", ep.seriesId, ep.seriesName, ep.poster, ep.videoId))
            }
        }
    }
}

private const val FILTER = "filter"
private const val ALL = "All"

/**
 * Movies and Shows: a row of genres over the page, as Prime Video and Fire TV put filters at
 * the top. "All" is the page's rows, the addons' catalogs among them; a genre shows its titles
 * in a grid that loads more on the way down.
 */
/** The next episode of each show the profile follows, due in the coming month; the corner says when. */
@Composable
private fun ComingSoonSection(model: AppModel, spot: Spot, first: FocusRequester) {
    val width = wideWidth()
    val now = remember(model.comingSoon) { System.currentTimeMillis() }
    Section(SOON, PageEdge, spot.indexIn(SOON, model.comingSoon.map { it.key })) {
        items(model.comingSoon, key = { it.key }) { ep ->
            val key = "$SOON/${ep.key}"
            NewEpisodeCard(ep, width, spot.modifier(key, first), { spot.left(key) }, badge = NewEpisodes.whenDue(ep.released, now), still = false) {
                model.openDetail(Screen.Detail("series", ep.seriesId, ep.seriesName, ep.poster))
            }
        }
    }
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun ShelfPage(model: AppModel, place: Place, rows: List<Row>, first: FocusRequester) {
    val width = cardWidth()
    if (rows.isEmpty()) {
        Text(model.placeNote[place] ?: "Loading ${place.label.lowercase()}…", style = H.body, modifier = Modifier.padding(start = PageEdge, top = Gutter))
        return
    }
    val genre = model.pickedGenre[place]
    // Discover has no genres to filter by, so no filter row.
    val genres = remember(place, model.genresFor(place)) { model.genresFor(place).takeIf { it.isNotEmpty() }?.let { listOf(ALL) + it }.orEmpty() }
    val picked = genre?.let { model.genreTitles["${place.name}/$it"] }
    // Anime has no hero: MyAnimeList has posters only, and its ids open through Kitsu.
    val slides = remember(rows, picked) { if (place == Place.Anime) emptyList() else heroSlides((picked ?: rows.first().items)) }
    val perLine = gridColumns(width)
    val lines = remember(picked, perLine) { picked.orEmpty().chunked(perLine) }
    val gridRow = genre ?: ""
    val keys = listOfNotNull(HERO.takeIf { slides.isNotEmpty() }) + genres.map { "$FILTER/$it" } +
        if (genre == null) rows.flatMap { r -> r.items.map { "${r.title}/${it.id}" } } + (if (place == Place.Discover) collectionRowKeys else emptyList()) else picked.orEmpty().map { "$gridRow/${it.id}" }
    val spot = Spot(model, place, keys, LocalSpotRequesters.current)
    // A page shown again keeps its filter row where it was.
    val chipStart = genres.indexOf(genre ?: ALL).coerceAtLeast(0)
    LazyColumn(Modifier.fillMaxSize(), state = rememberPageList(model, place), verticalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(bottom = 40.dp)) {
        if (genres.isNotEmpty()) item(key = "filters") {
            androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides RowScroll) {
                LazyRow(
                    state = rememberLazyListState((chipStart - 2).coerceAtLeast(0)),
                    contentPadding = PaddingValues(start = PageEdge, end = Gutter, top = 24.dp, bottom = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    items(genres, key = { it }) { g ->
                        val key = "$FILTER/$g"
                        FilterChip(g, chosen = g == (genre ?: ALL), modifier = spot.modifier(key, first).onFocusChanged { if (it.isFocused) spot.left(key) }) {
                            model.pickGenre(place, g.takeIf { it != ALL })
                        }
                    }
                }
            }
        }
        hero(model, slides, spot, first)
        when {
            // Discover has the curated collections after its first rows, as the Mac's has.
            genre == null && place == Place.Discover -> {
                metaRows(model, rows.take(3), spot, first, width)
                item(key = "collections") { CollectionsRow(model, spot, first, width) }
                metaRows(model, rows.drop(3), spot, first, width)
            }
            genre == null -> metaRows(model, rows, spot, first, width)
            picked == null -> item(key = "loading") { Text("Loading $genre…", style = H.body, modifier = Modifier.padding(start = PageEdge)) }
            picked.isEmpty() -> item(key = "none") { Text("Nothing in $genre right now.", style = H.body, modifier = Modifier.padding(start = PageEdge)) }
            else -> items(lines.size, key = { "line$genre/$it" }) { i ->
                androidx.compose.foundation.layout.Row(Modifier.padding(start = PageEdge, end = Gutter, top = if (i == 0) 8.dp else 0.dp, bottom = 10.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    lines[i].forEach { m ->
                        val key = "$gridRow/${m.id}"
                        PosterCard(m.name, m.poster, 0f, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, {
                            spot.left(key)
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

/** How many posters fit across a grid line beside the rail. */
@Composable
private fun gridColumns(width: androidx.compose.ui.unit.Dp): Int {
    val room = LocalConfiguration.current.screenWidthDp - PageEdge.value - Gutter.value
    return ((room + 16f) / (width.value + 16f)).toInt().coerceAtLeast(1)
}

private fun LazyListScope.metaRows(model: AppModel, rows: List<Row>, spot: Spot, first: FocusRequester, width: androidx.compose.ui.unit.Dp) {
    items(rows, key = { it.title }) { row ->
        Section(row.title, startIndex = spot.indexIn(row.title, row.items.map { it.id })) {
            items(row.items, key = { it.id }) { m ->
                val key = "${row.title}/${m.id}"
                PreviewCard(m, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, { spot.left(key) }) {
                    model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun PageTitle(title: String) {
    Text(title, style = H.title.copy(fontSize = 34.sp_()), modifier = Modifier.padding(top = 36.dp, bottom = 8.dp))
}

private const val SAVED = "Saved"

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun LibraryPage(model: AppModel, first: FocusRequester) {
    val width = cardWidth()
    val spot = Spot(model, Place.Library, keysOf(false, model.continueWatching, listOf(Row(SAVED, model.saved))), LocalSpotRequesters.current)
    val saved = model.scrollOf[Place.Library]
    val grid = androidx.compose.foundation.lazy.grid.rememberLazyGridState(saved?.first ?: 0, saved?.second ?: 0)
    DisposableEffect(grid) { onDispose { model.scrollOf[Place.Library] = grid.firstVisibleItemIndex to grid.firstVisibleItemScrollOffset } }
    LazyVerticalGrid(
        columns = GridCells.Adaptive(width + 16.dp),
        modifier = Modifier.fillMaxSize(),
        state = grid,
        contentPadding = PaddingValues(start = PageEdge, end = Gutter, bottom = 40.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        item(span = { GridItemSpan(maxLineSpan) }) { PageTitle(Place.Library.label) }
        if (model.continueWatching.isNotEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
            ContinueSection(model, spot, first, edge = 0.dp)
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Text(
                if (model.saved.isEmpty()) "Nothing saved yet. Titles you add to your library on any device show up here." else SAVED,
                style = if (model.saved.isEmpty()) H.body else H.label, modifier = Modifier.padding(top = 8.dp),
            )
        }
        items(model.saved, key = { "s" + it.id }) { m ->
            val key = "$SAVED/${m.id}"
            PosterCard(m.name, m.poster, 0f, width, spot.modifier(key, first).holdMenu(model) { posterMenu(model, m, it) }, { spot.left(key) }) {
                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SettingsPage(model: AppModel, first: FocusRequester) = androidx.compose.runtime.CompositionLocalProvider(LocalSettingsReturn provides model.returnTo) {
    // Scrolls: with every sign-in listed, the rows run past a 540 dp screen.
    Column(Modifier.fillMaxSize().verticalScroll(androidx.compose.foundation.rememberScrollState()).padding(start = PageEdge, end = Gutter, bottom = 40.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        PageTitle(Place.Settings.label)
        model.active?.let { p ->
            SettingRow("Profile", p.name, "Switch profile", Modifier.focusRequester(first)) { model.switchProfile() }
        }
        // Signing out or disconnecting asks for a second press: one stray press on a remote
        // shouldn't undo a sign-in only a phone or computer can redo.
        var armed by remember { mutableStateOf<String?>(null) }
        LaunchedEffect(armed) { if (armed != null) { kotlinx.coroutines.delay(4_000); armed = null } }
        fun confirm(id: String, label: String) = if (armed == id) "Press again to ${label.replaceFirstChar { it.lowercase() }}" else label
        fun twice(id: String, act: () -> Unit) { if (armed == id) { armed = null; act() } else armed = id }
        val harborFirst = if (model.active == null) Modifier.focusRequester(first) else Modifier
        if (model.harbor.signedIn) SettingRow("Harbor account", "Profiles, library and progress sync with your Mac", confirm("harbor", "Sign out of Harbor"), harborFirst) { twice("harbor") { model.signOutHarbor() } }
        // A TV signed in to Stremio alone otherwise has no way back to its Harbor profiles.
        else SettingRow("Harbor account", "Bring your profiles, library and progress from your Mac", "Sign in", harborFirst) { model.push(Screen.HarborLogin) }
        // A profile other than the primary uses the primary's Stremio login or its own, as on the Mac.
        val stremioChoice = model.stremioSource()
        val mainName = model.otherThanPrimary()
        if (stremioChoice == "primary") {
            SettingRow("Stremio", model.shareNote ?: "Using $mainName's account", "Use my own", Modifier) { model.useOwnStremio() }
        } else {
            if (!model.vaultLogin) SettingRow("Stremio", "Signed in on this TV", confirm("stremio", "Sign out"), Modifier) { twice("stremio") { model.signOut() } }
            // Sharing hides this profile's own library and addons until it switches back: asked twice.
            if (stremioChoice == "own") SettingRow(
                if (model.vaultLogin) "Stremio" else "", model.shareNote ?: "Or use $mainName's. This profile's own library stays, hidden",
                confirm("share", "Use $mainName's"), Modifier, key = "stremio-share",
            ) { twice("share") { model.usePrimaryStremio() } }
        }
        val context = androidx.compose.ui.platform.LocalContext.current
        val macAuto = model.macAutoPlay()
        val following = model.tvSettings.autoPlay(model.active?.syncId ?: "device") == null
        SettingRow(
            "Next episode", "Starts by itself when an episode ends" + if (following && macAuto != null) ", as on your Mac" else "",
            if (model.autoPlayNext()) "On" else "Off", Modifier,
        ) { model.setAutoPlayNext(!model.autoPlayNext()) }
        val primaryName = model.otherThanPrimary()
        Tracker.entries.forEach { t ->
            val s = model.trackerSession(t)
            // A profile other than the primary uses the primary's connection or its own (Trackers).
            if (primaryName != null && model.signinSource(t.key) == "primary") {
                val detail = if (s != null) "Using $primaryName's" + (s.username?.let { " ($it)" } ?: "") else "$primaryName hasn't connected it"
                SettingRow(t.label, detail, "Use my own", Modifier) { model.setSigninSource(t.key, "own") }
                return@forEach
            }
            // MyAnimeList and AniList sign in only on the Mac: no code to type here.
            if (s == null && t.anime) SettingRow(t.label, "Connect it in Harbor on your Mac to update your list as you watch", null, Modifier) {}
            else if (s == null) SettingRow(t.label, "Mark what you watch on ${t.label} as you watch it", "Connect", Modifier) { model.connect(t) }
            else SettingRow(t.label, "Connected" + (s.username?.let { " as $it" } ?: ""), confirm(t.name, "Disconnect"), Modifier) { twice(t.name) { model.disconnect(t) } }
            if (primaryName != null && model.primaryHas(t)) {
                SettingRow("", "Or use $primaryName's ${t.label}", "Use $primaryName's", Modifier, key = "${t.label}-primary") { model.setSigninSource(t.key, "primary") }
            }
        }
        SettingRow("Subtitle size", "For every video on this TV", model.tvSettings.subSize.label, Modifier) { model.tvSettings.nextSubSize() }
        val chosen = Device.chosen
        SettingRow(
            "Look", if (chosen == null) "Auto picks ${tierName(Device.auto)} for this TV" else "Lighter looks move more smoothly on older TVs",
            chosen?.let(::tierName) ?: "Auto", Modifier,
        ) {
            // Auto, then each look from the lightest.
            Device.choose(context, if (chosen == null) Tier.LITE else Tier.entries.getOrNull(chosen.ordinal + 1))
        }
        Spacer(Modifier.height(10.dp))
        Text("Harbor TV ${model.version}", style = H.body)
    }
}

private fun tierName(t: Tier) = t.name.lowercase().replaceFirstChar { it.uppercase() }

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SettingRow(title: String, detail: String, action: String?, modifier: Modifier, key: String = title, onClick: () -> Unit) {
    // Each row answers to its key, so coming back to Settings (Back from a sign-in it opened)
    // lands on the row left, as cards do on the other pages.
    val requesters = LocalSpotRequesters.current
    val returns = LocalSettingsReturn.current
    val spot = Modifier.focusRequester(requesters.getOrPut(key) { FocusRequester() })
        .onFocusChanged { if (it.isFocused) returns[Place.Settings] = key }
    androidx.compose.foundation.layout.Row(Modifier.fillMaxWidth(0.7f), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = H.label.copy(fontSize = 18.sp_()))
            Text(detail, style = H.body)
        }
        if (action != null) FocusButton(action, modifier.then(spot), onClick)
    }
}

private val LocalSettingsReturn = androidx.compose.runtime.staticCompositionLocalOf { mutableMapOf<Place, String>() }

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
