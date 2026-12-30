package app.harbor.phone.pages.home

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.browse.AddonCatalogue
import app.harbor.core.home.HomeArrangement
import app.harbor.core.home.HomeModel
import app.harbor.core.home.ShelfRow
import app.harbor.phone.base.*
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.*
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.Theme
import app.harbor.phone.look.UpdateCard
import app.harbor.phone.look.hasSettings
import app.harbor.phone.pages.PageFrame
import app.harbor.phone.pages.discover.FeedPage
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.tv.COLLECTIONS_CATALOG
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** What stands on Home, from the top down. */
sealed class HomePart(val id: String) {
    data object Hero : HomePart("hero")
    data object Again : HomePart("again")
    data object Episodes : HomePart("episodes")
    data class Titles(val row: ShelfRow) : HomePart(row.id)
    data class Folders(val row: ShelfRow) : HomePart(row.id)
    /** The best known film series. */
    data object Series : HomePart("series")
}

/** The model has the rows in the profile's order already, without the hidden ones; the rest finds its place here. */
fun homeParts(rows: List<ShelfRow>, hero: Boolean, going: Boolean, episodes: Boolean, look: HomeArrangement, series: Boolean = false): List<HomePart> {
    val again = listOfNotNull(
        HomePart.Again.takeIf { going && look.shows(HomeArrangement.Part.AGAIN) },
        HomePart.Episodes.takeIf { episodes && look.shows(HomeArrangement.Part.NEW_EPISODES) },
    )
    val top = listOfNotNull(HomePart.Hero.takeIf { hero })
    val list = rows.mapNotNull { r ->
        if (r.isFolders) HomePart.Folders(r).takeIf { r.folders.isNotEmpty() }
        else HomePart.Titles(r).takeIf { r.items.isNotEmpty() }
    }
    // The film series come after the Top 10, or first where there is none.
    val after = list.indexOfFirst { it is HomePart.Titles && it.row.ranked && it.id !in look.numerals } + 1
    val rest = if (series && look.shows(HomeArrangement.Part.COLLECTIONS)) list.take(after) + HomePart.Series + list.drop(after) else list
    return (if (look.continueFirst) again + top else top + again) + rest
}

/** A child's Home is the page made for its age. */
@Composable
fun HomePage() {
    val desk = LocalBrowseDesk.current
    if (desk.kid) FeedPage(Feed.Kids) else OwnHome()
}

@Composable
private fun OwnHome() {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val phone = LocalApp.current
    val model = desk.home
    val none = remember { MutableStateFlow(HomeModel.State()) }
    val state by (model?.state ?: none).collectAsState()
    val going = desk.continueWatching()
    val episodes = desk.newEpisodes()
    val look = model?.arrangement ?: HomeArrangement()
    val series = desk.browsing?.tmdb?.hasKey == true && model?.curates == true
    val parts = homeParts(state.content.rows, state.content.hero.isNotEmpty(), going.isNotEmpty(), episodes.isNotEmpty(), look, series)
    val art = parts.firstOrNull() == HomePart.Hero
    val bare = parts.none { it is HomePart.Titles || it is HomePart.Folders }
    val page = LocalConfiguration.current.screenHeightDp.dp
    val height = heroHeight(page)
    val width = LocalPageWidth.current
    val scope = rememberCoroutineScope()
    val again: () -> Unit = { scope.launch { desk.reloadHome() } }
    PageFrame(tr("nav.home"), art = art, until = height - 230.dp, again = {
        desk.browsing?.tmdb?.forget()
        desk.reloadHome()
        // Over when Home stands anew.
        delay(300)
        model?.state?.first { !it.loading }
    }) {
        // Under the big picture where there is one, at the top where there is none.
        if (!art && phone?.app?.update != null) item("update") { UpdateCard(phone.app) }
        items(parts, { it.id }) { part ->
            when (part) {
                HomePart.Hero -> Column {
                    HeroPager(state.content.hero, height, trailers = true)
                    phone?.let { UpdateCard(it.app, Modifier.padding(top = Theme.rows)) }
                }
                HomePart.Again -> {
                    val title = tr("Continue Watching")
                    Shelf(title, going, { it.source }, more = if (going.size > 3) ({ way.open(Page.Grid(ListPage.Home("continue-titles", title))) }) else null) { _, p ->
                        ContinueCard(p, CardSize.continues(width), menu = { desk.menu(p) }) { desk.resume(p) }
                    }
                }
                HomePart.Episodes -> {
                    val title = tr("New Episodes")
                    Shelf(title, episodes, { it.source }, more = if (episodes.size > 3) ({ way.open(Page.Grid(ListPage.Home("new-episodes", title))) }) else null) { _, p ->
                        ContinueCard(p, CardSize.continues(width), menu = { desk.menu(p) }) { desk.resume(p) }
                    }
                }
                is HomePart.Titles -> {
                    val r = part.row
                    TitleShelf(r.id, r.title, r.items, note = r.addon, ranked = r.ranked, more = { way.open(allOf(r, desk.addons)) }, goesOn = { model?.more(r.id) })
                }
                HomePart.Series -> Sagas()
                is HomePart.Folders -> Folders(part.row, look)
            }
        }
        if (bare) {
            if (model == null || state.loading || !state.settled) items(3, { "wait|$it" }) { ShelfWaiting(null) }
            else item("nothing") {
                val box = Modifier.fillMaxWidth().heightIn(min = if (parts.isEmpty()) page * 0.6f else 240.dp)
                if (!Reach.on) Nothing("wifi.slash", tr("You're offline"), box, tr("Check your connection and try again."), tr("Try again"), again)
                else if (desk.addons.isEmpty() && desk.browsing?.tmdb?.hasKey != true) {
                    Nothing("square.stack", tr("Nothing to show yet"), box, tr("Install an addon with catalogs, or add a TMDB key in Settings."), if (hasSettings()) tr("nav.addons") else null) { way.settings = SettingsOpening("addons") }
                } else Nothing("wifi.exclamationmark", tr("Couldn't load this page"), box, tr("Check your connection and try again."), tr("Try again"), again)
            }
        }
    }
}

/** Where a row is in full: a collection's page, an addon's catalogue with its genres, else the row itself. */
internal fun allOf(r: ShelfRow, addons: List<kotlinx.serialization.json.JsonObject>): Page {
    if (r.id.startsWith("collection-")) return Page.Collection(r.id.removePrefix("collection-"))
    val c = AddonCatalogue.of(addons).firstOrNull { it.key == r.id } ?: return Page.Grid(ListPage.Home(r.id, r.title))
    return Page.Grid(ListPage.Catalogue(c.base, c.type, c.catalogId, c.name))
}

@Composable
private fun Sagas() {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val width = CardSize.wide(LocalPageWidth.current) * 0.82f
    Shelf(tr("Collections"), remember { COLLECTIONS_CATALOG.take(30) }, { it.id }, more = { way.open(Page.Collections) }) { _, s ->
        val from = "series|${s.id}"
        // Asked for once the card is there to be seen; by its films where TMDB has no picture under this number.
        val cards = LocalCardDesk.current
        val saga = SagaRef(s.id, s.name).pictured()
        val usual by produceState<String?>(null, desk, cards, s.id) { cards.seek(saga); if (cards.wide(saga) == null) value = desk.sagaPicture(s.id) }
        val picture = cards.wide(saga) ?: usual
        NameTile(s.name, picture, from, width = width) { way.open(Page.Saga(SagaRef(s.id, s.name, picture)), from) }
    }
}

/** Folders of lists the profile brought to its Home. */
@Composable
private fun Folders(row: ShelfRow, look: HomeArrangement) {
    val way = LocalWay.current
    val width = LocalPageWidth.current
    val source = look.sources.firstOrNull { it.key == row.id } ?: return
    val tall = source.folders.firstOrNull()?.isPoster == true
    val card = if (tall) CardSize.poster(width) else CardSize.wide(width) * 0.82f
    Shelf(row.title, row.folders, { it.id }) { _, f ->
        val from = "${row.id}|${f.id}"
        NameTile(f.title, f.cover, from, width = card, height = if (tall) card * 1.5f else null, names = !f.hidesTitle || f.cover == null) {
            way.open(Page.Folder(source.id, f.id), from)
        }
    }
}
