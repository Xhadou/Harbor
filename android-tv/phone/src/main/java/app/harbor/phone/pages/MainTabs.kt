package app.harbor.phone.pages

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.saveable.SaveableStateHolder
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalBarDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.Step
import app.harbor.phone.base.Way
import app.harbor.phone.base.followLocks
import app.harbor.phone.look.Behind
import app.harbor.phone.look.Detents
import app.harbor.phone.look.Face
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.LocalGrows
import app.harbor.phone.look.LocalInFront
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Motion
import app.harbor.phone.look.SaysLayer
import app.harbor.phone.look.Theme
import app.harbor.phone.look.here
import app.harbor.phone.look.press
import app.harbor.phone.pages.discover.DiscoverPage
import app.harbor.phone.pages.home.HomePage
import app.harbor.phone.pages.library.CollectionEditor
import app.harbor.phone.pages.library.LibraryPage
import app.harbor.phone.pages.player.PlayerPage
import app.harbor.phone.pages.search.SearchPage
import app.harbor.phone.pages.settings.SettingsCover
import app.harbor.phone.pages.sources.SeasonSheet
import app.harbor.phone.pages.sources.SourcesSheet
import app.harbor.phone.pages.title.CardDeckPage
import app.harbor.phone.pages.trailers.TrailerPlayerLayer
import app.harbor.tv.TvProfile
import kotlinx.coroutines.delay

/** Who is watching, and the way to switch: what the face at a tab's upper end opens. */
class Me(val profile: TvProfile, val switch: () -> Unit)

val LocalMe = compositionLocalOf<Me?> { null }

/**
 * What a page holds as long as it stands on its tab's way, also while another lies over it: `viewModel { … }`
 * in a page belongs to that page's step, and is cleared when the step is gone.
 */
class Stores : ViewModel() {
    private class Owner : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() }
    private val owners = HashMap<String, Owner>()
    fun of(key: String): ViewModelStoreOwner = owners.getOrPut(key) { Owner() }
    fun keep(keys: Set<String>): List<String> = (owners.keys - keys).toList().onEach { owners.remove(it)?.viewModelStore?.clear() }
    override fun onCleared() { owners.values.forEach { it.viewModelStore.clear() }; owners.clear() }
}

/** The tabs there are for whoever is on: a locked one isn't offered, and a child has its own page and the search. */
internal fun openTabs(kid: Boolean = false, held: (String) -> Boolean): Set<PhoneTab> = PhoneTab.entries.filter {
    if (kid) it == PhoneTab.Home || it == PhoneTab.Search
    else !(it == PhoneTab.Discover && held("discover") || it == PhoneTab.Library && held("library"))
}.toSet()

/** The tabs, each with its own way, and what lies over them: sources, Settings, a collection being changed, the film. */
@Composable
fun MainTabs(modifier: Modifier = Modifier, held: (String) -> Boolean = { false }) {
    val way = LocalWay.current
    val bar = LocalBarDesk.current
    val me = LocalMe.current
    val tabs = openTabs(me?.profile?.kid == true, held)
    // One profile's pages are never another's.
    val stores = viewModel<Stores>(key = "pages ${me?.profile?.syncId}")
    val kept = rememberSaveableStateHolder()
    val first = remember { PhoneTab.entries.map { "tab $it" }.toSet() }
    val ids = way.steps.values.flatten().map { it.id }.toSet()
    LaunchedEffect(ids) { stores.keep(first + ids).forEach(kept::removeState) }
    LaunchedEffect(way.tab) { bar.opens() }
    LaunchedEffect(way.tab, tabs) { if (way.tab !in tabs) way.turn(PhoneTab.Home) }
    val holds by rememberUpdatedState(held)
    LaunchedEffect(way) { followLocks(way) { holds(it) } }
    BackHandler(way.canGoBack) { way.back() }

    val foot = BarSize.foot()
    // Settings lies over all of it, and a screen reader is to find only that.
    Behind(modifier.fillMaxSize().then(if (way.settings != null || way.deck != null) Modifier.clearAndSetSemantics { } else Modifier), {
        val spec = Motion.quick.here<Float>()
        AnimatedContent(way.tab, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "tabs") { tab ->
            CompositionLocalProvider(LocalBarRoom provides foot + BarSize.high) { TabPage(tab, way, stores, kept, inFront = tab == way.tab && !way.covered && way.deck == null) }
        }
    }) {
        ButtonsShade(Modifier.align(Alignment.BottomCenter))
        PhoneBar(way.tab, bar, Modifier.align(Alignment.BottomCenter).padding(bottom = foot), tabs) { t, shrunk ->
            // Shrunk, the open tab's symbol only draws the bar out again.
            if (!shrunk || t == PhoneTab.Search || t != way.tab) way.press(t, shrunk)
            bar.opens()
        }
        SaysLayer(Modifier.align(Alignment.BottomCenter).padding(bottom = foot + BarSize.high + 12.dp))
    }

    CardDeckPage(way.deck)

    // It stands over the player as well, so it goes while a film is up and is there again after it: a moment later,
    // or it would come up while the film's page still goes and fill the screen.
    val up = way.film != null
    val page = remember { PageRests() }
    LaunchedEffect(up) { page.follow(film = up) }
    val sources = way.sources.takeIf { !up && page.rests }
    HarborSheet(sources?.takeIf { it.season.isEmpty() }, { way.sources = null }) { SourcesSheet(it) }
    HarborSheet(sources?.takeIf { it.season.isNotEmpty() }, { way.sources = null }, Detents.Fits) { SeasonSheet(it) }
    SettingsCover(way.settings)
    HarborSheet(way.editing, { way.editing = null }, Detents.Large) { CollectionEditor(it) }
    way.film?.let { film -> PlayerPage(film) { if (way.film?.id == film.id) way.film = null } }
    TrailerPlayerLayer()
}

/** Whether the page a film came out of has stood again for a moment (the iPhone's `AfterFilm`). */
internal class PageRests {
    var rests by mutableStateOf(true)
        private set

    /** Told as the film comes and as it goes; ended where another one comes before that moment is over. */
    suspend fun follow(film: Boolean) {
        if (film) rests = false else if (!rests) { delay(450); rests = true }
    }
}

/** A tab's first page and what was opened from there. */
@Composable
private fun TabPage(tab: PhoneTab, way: Way, stores: Stores, kept: SaveableStateHolder, inFront: Boolean) {
    val steps = way.way(tab)
    val places = remember { CardPlaces() }
    CompositionLocalProvider(LocalGrows provides places) {
        Steps(steps, places, inFront, { way.back() }) { step ->
            val key = step?.id ?: "tab $tab"
            kept.SaveableStateProvider(key) {
                CompositionLocalProvider(
                    LocalViewModelStoreOwner provides stores.of(key), LocalStep provides step, LocalTab provides tab, LocalInFront provides (inFront && step?.id == steps.lastOrNull()?.id),
                ) {
                    // Under a page that was opened from a card's full view lies that view and not this page: it isn't to shine through on the way there or back.
                    val hidden = steps.getOrNull(steps.indexOfFirst { it.id == step?.id } + 1)?.deck?.full == true
                    val cover = Theme.surface
                    Box(Modifier.fillMaxSize().drawWithContent { if (hidden) drawRect(cover) else drawContent() }) { if (step == null) FirstPage(tab) else StepPage(step.page) }
                }
            }
        }
    }
}

@Composable
private fun FirstPage(tab: PhoneTab) = when (tab) {
    PhoneTab.Home -> HomePage()
    PhoneTab.Discover -> DiscoverPage()
    PhoneTab.Library -> LibraryPage()
    PhoneTab.Search -> SearchPage()
}

/** The profile that is on: Settings, and who is watching. A child has only the way out. */
@Composable
fun MeButton(modifier: Modifier = Modifier) {
    val me = LocalMe.current ?: return
    val way = LocalWay.current
    val face = @Composable { Face(me.profile, size = 34.dp) }
    if (me.profile.kid) MenuButton({ listOf(MenuItem.Deed(tr("Switch profile"), "arrow.left.arrow.right", go = me.switch)) }, me.profile.name, modifier.size(48.dp)) { face() }
    else Box(modifier.press(to = 0.92f) { way.settings = SettingsOpening() }.size(48.dp).semantics { contentDescription = "${tr("nav.settings")}: ${me.profile.name}" }, Alignment.Center) { face() }
}
