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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Text

/** The focused card's name, description and picture, shown above a page's rows. */
private data class Hero(val name: String, val description: String?, val image: String?)

/**
 * Home and the other rail places in one screen. Back from a page goes to the rail;
 * Back on the rail goes Home; Back on Home's rail leaves the app.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun BrowseScreen(model: AppModel) {
    val railEntry = remember { FocusRequester() }
    val pageFirst = remember { FocusRequester() }
    var railOpen by remember { mutableStateOf(false) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    // The page takes focus once it has something to focus: at launch, and after each pick on the rail.
    var focusPage by remember { mutableIntStateOf(1) }
    var pageFocused by remember { mutableStateOf(false) }
    val ready = when (model.place) {
        Place.Home -> model.rows.isNotEmpty() || model.continueWatching.isNotEmpty()
        Place.Movies, Place.Shows -> !model.placeRows[model.place].isNullOrEmpty()
        Place.Library -> model.saved.isNotEmpty() || model.continueWatching.isNotEmpty()
        Place.Settings -> true
        Place.Search -> false
    }
    LaunchedEffect(focusPage, model.place, ready) {
        if (focusPage == 0 || !ready) return@LaunchedEffect
        // The first card is composed a few frames after its data; ask until it exists.
        // A request can be taken before the card is placed and do nothing, so check where focus went.
        repeat(30) {
            runCatching { pageFirst.requestFocus() }
            kotlinx.coroutines.delay(60)
            if (pageFocused) { focusPage = 0; return@LaunchedEffect }
        }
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
        // One restorer per page: it pins the card it remembers, and a pin carried over from the
        // page before is released twice when that page goes ("Release should only be called once").
        FadeThrough(model.place) { place ->
            key(place) { Box(Modifier.fillMaxSize().padding(start = RailWidth).onFocusChanged { pageFocused = it.hasFocus }.focusRestorer { pageFirst }) {
                when (place) {
                    Place.Home -> HomePage(model, pageFirst)
                    Place.Movies, Place.Shows -> ShelfPage(model, place, model.placeRows[place].orEmpty(), pageFirst)
                    Place.Library -> LibraryPage(model, pageFirst)
                    Place.Search -> SearchPage(model, pageFirst)
                    Place.Settings -> SettingsPage(model, pageFirst)
                }
            } }
        }
        Rail(model, railEntry, onOpen = { railOpen = it }) { p ->
            model.go(p)
            focusPage++
        }
    }
}

internal val Gutter = 40.dp

@Composable
private fun cardWidth() = (LocalConfiguration.current.screenWidthDp / 7.6f).dp

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun HeroText(hero: Hero?) {
    Column(Modifier.height(150.dp).padding(horizontal = Gutter, vertical = 16.dp), verticalArrangement = Arrangement.Bottom) {
        Text(hero?.name.orEmpty(), style = H.title.copy(fontSize = 34.sp_()), maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(6.dp))
        Text(hero?.description.orEmpty(), style = H.body, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.fillMaxWidth(0.55f))
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun Section(title: String, edge: androidx.compose.ui.unit.Dp = Gutter, startIndex: Int = 0, content: LazyListScope.() -> Unit) {
    Column {
        Text(title, style = H.label.copy(color = H.text), modifier = Modifier.padding(start = edge, bottom = 10.dp))
        LazyRow(
            state = rememberLazyListState((startIndex - 1).coerceAtLeast(0)),
            contentPadding = PaddingValues(horizontal = edge, vertical = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            content = content,
        )
    }
}

/**
 * Which card a page hands focus to when it opens: the one left last time if it is still there,
 * else the first. Back from a title lands on the card that opened it, as on the Mac.
 */
private class Spot(model: AppModel, val place: Place, keys: List<String>) {
    private val returns = model.returnTo
    val target: String? = returns[place]?.takeIf { it in keys } ?: keys.firstOrNull()
    fun modifier(key: String, first: FocusRequester): Modifier = if (key == target) Modifier.focusRequester(first) else Modifier
    fun left(key: String) { returns[place] = key }
    /** The target's place in `row`, so the row opens scrolled to it. */
    fun indexIn(row: String, ids: List<String>): Int = target?.takeIf { it.startsWith("$row/") }?.let { ids.indexOf(it.removePrefix("$row/")) }?.coerceAtLeast(0) ?: 0
}

/** The page's vertical scroll, kept in the model while the page is away. */
@Composable
private fun rememberPageList(model: AppModel, place: Place): androidx.compose.foundation.lazy.LazyListState {
    val saved = model.scrollOf[place]
    val state = rememberLazyListState(saved?.first ?: 0, saved?.second ?: 0)
    DisposableEffect(state) { onDispose { model.scrollOf[place] = state.firstVisibleItemIndex to state.firstVisibleItemScrollOffset } }
    return state
}

/** A backdrop that follows focus, then the page's rows. */
@Composable
private fun Shelves(hero: Hero?, list: androidx.compose.foundation.lazy.LazyListState, rows: LazyListScope.() -> Unit) {
    Box(Modifier.fillMaxSize()) {
        if (LocalFx.current.homeBackdrop) Backdrop(hero?.image)
        Column(Modifier.fillMaxSize()) {
            HeroText(hero)
            LazyColumn(Modifier.fillMaxSize(), state = list, verticalArrangement = Arrangement.spacedBy(18.dp), contentPadding = PaddingValues(bottom = 40.dp), content = rows)
        }
    }
}

private const val CONTINUE = "Continue watching"

private fun keysOf(continueWatching: List<LibItem>, rows: List<Row>): List<String> =
    continueWatching.map { "$CONTINUE/${it._id}" } + rows.flatMap { r -> r.items.map { "${r.title}/${it.id}" } }

@Composable
private fun HomePage(model: AppModel, first: FocusRequester) {
    var hero by remember { mutableStateOf<Hero?>(null) }
    val width = cardWidth()
    val spot = Spot(model, Place.Home, keysOf(model.continueWatching, model.rows))
    Shelves(hero, rememberPageList(model, Place.Home)) {
        if (model.update != null) item(key = "update") { UpdateCard(model, { runCatching { first.requestFocus() } }, Modifier.padding(horizontal = Gutter)) }
        continueRow(model, spot, first, width, edge = Gutter) { hero = it }
        metaRows(model, model.rows, spot, first, width) { hero = it }
    }
}

private fun LazyListScope.continueRow(model: AppModel, spot: Spot, first: FocusRequester, width: androidx.compose.ui.unit.Dp, edge: androidx.compose.ui.unit.Dp, onHero: (Hero) -> Unit) {
    if (model.continueWatching.isEmpty()) return
    item(key = "continue") { ContinueSection(model, spot, first, width, edge, onHero) }
}

@Composable
private fun ContinueSection(model: AppModel, spot: Spot, first: FocusRequester, width: androidx.compose.ui.unit.Dp, edge: androidx.compose.ui.unit.Dp, onHero: (Hero) -> Unit) {
    Section(CONTINUE, edge, spot.indexIn(CONTINUE, model.continueWatching.map { it._id })) {
        items(model.continueWatching, key = { it._id }) { c ->
            val key = "$CONTINUE/${c._id}"
            PosterCard(c.name, c.poster, c.progress, width, spot.modifier(key, first), { spot.left(key); onHero(Hero(c.name, null, c.poster)) }) {
                model.openDetail(Screen.Detail(c.type, c._id, c.name, c.poster, c.state?.video_id))
            }
        }
    }
}

@Composable
private fun ShelfPage(model: AppModel, place: Place, rows: List<Row>, first: FocusRequester) {
    var hero by remember(place) { mutableStateOf<Hero?>(null) }
    val width = cardWidth()
    if (rows.isEmpty()) {
        Text("Loading ${place.label.lowercase()}…", style = H.body, modifier = Modifier.padding(Gutter))
        return
    }
    val spot = Spot(model, place, keysOf(emptyList(), rows))
    Shelves(hero, rememberPageList(model, place)) { metaRows(model, rows, spot, first, width) { hero = it } }
}

private fun LazyListScope.metaRows(model: AppModel, rows: List<Row>, spot: Spot, first: FocusRequester, width: androidx.compose.ui.unit.Dp, onHero: (Hero) -> Unit) {
    items(rows, key = { it.title }) { row ->
        Section(row.title, startIndex = spot.indexIn(row.title, row.items.map { it.id })) {
            items(row.items, key = { it.id }) { m ->
                val key = "${row.title}/${m.id}"
                PosterCard(m.name, m.poster, 0f, width, spot.modifier(key, first), { spot.left(key); onHero(Hero(m.name, m.description, m.background ?: m.poster)) }) {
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
    val spot = Spot(model, Place.Library, keysOf(model.continueWatching, listOf(Row(SAVED, model.saved))))
    val saved = model.scrollOf[Place.Library]
    val grid = androidx.compose.foundation.lazy.grid.rememberLazyGridState(saved?.first ?: 0, saved?.second ?: 0)
    DisposableEffect(grid) { onDispose { model.scrollOf[Place.Library] = grid.firstVisibleItemIndex to grid.firstVisibleItemScrollOffset } }
    LazyVerticalGrid(
        columns = GridCells.Adaptive(width + 16.dp),
        modifier = Modifier.fillMaxSize(),
        state = grid,
        contentPadding = PaddingValues(start = Gutter, end = Gutter, bottom = 40.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        item(span = { GridItemSpan(maxLineSpan) }) { PageTitle(Place.Library.label) }
        if (model.continueWatching.isNotEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
            ContinueSection(model, spot, first, width, edge = 0.dp) {}
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Text(
                if (model.saved.isEmpty()) "Nothing saved yet. Titles you add to your library on any device show up here." else SAVED,
                style = if (model.saved.isEmpty()) H.body else H.label, modifier = Modifier.padding(top = 8.dp),
            )
        }
        items(model.saved, key = { "s" + it.id }) { m ->
            val key = "$SAVED/${m.id}"
            PosterCard(m.name, m.poster, 0f, width, spot.modifier(key, first), { spot.left(key) }) {
                model.openDetail(Screen.Detail(m.type, m.id, m.name, m.poster))
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SearchPage(model: AppModel, first: FocusRequester) {
    Column(Modifier.fillMaxSize().padding(horizontal = Gutter)) {
        PageTitle(Place.Search.label)
        Text("Search is on its way.", style = H.body)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SettingsPage(model: AppModel, first: FocusRequester) {
    Column(Modifier.fillMaxSize().padding(start = Gutter, end = Gutter), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        PageTitle(Place.Settings.label)
        model.active?.let { p ->
            SettingRow("Profile", p.name, "Switch profile", Modifier.focusRequester(first)) { model.switchProfile() }
        }
        if (model.harbor.signedIn) SettingRow("Harbor account", "Profiles, library and progress sync with your Mac", "Sign out of Harbor", if (model.active == null) Modifier.focusRequester(first) else Modifier) { model.signOutHarbor() }
        if (!model.vaultLogin) SettingRow("Stremio", "Signed in on this TV", "Sign out", if (model.active == null && !model.harbor.signedIn) Modifier.focusRequester(first) else Modifier) { model.signOut() }
        Spacer(Modifier.height(10.dp))
        Text("Harbor TV ${model.version} · ${Device.profile?.tier?.name?.lowercase()?.replaceFirstChar { it.uppercase() } ?: ""} look for this TV", style = H.body)
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun SettingRow(title: String, detail: String, action: String, modifier: Modifier, onClick: () -> Unit) {
    androidx.compose.foundation.layout.Row(Modifier.fillMaxWidth(0.7f), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = H.label.copy(fontSize = 18.sp_()))
            Text(detail, style = H.body)
        }
        FocusButton(action, modifier, onClick)
    }
}
