package app.harbor.phone.pages.home

import app.harbor.phone.pages.LocalMe
import app.harbor.core.home.Because
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Alignment
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.background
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
import kotlinx.coroutines.flow.emptyFlow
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

/** Continue Watching as one large card and the two before it small. */
class ContinueSplit(val lead: PlayShown?, val tiles: List<PlayShown>) {
    companion object { fun of(items: List<PlayShown>) = ContinueSplit(items.firstOrNull(), items.drop(1).take(2)) }
}

/** The row "See all" stands under: the first that is neither numbered nor about what was watched. */
fun seeAllAfter(parts: List<HomePart>): String? = parts.filterIsInstance<HomePart.Titles>().firstOrNull { !it.row.ranked && it.id != Because.KEY }?.id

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
    val hero = parts.firstOrNull() == HomePart.Hero
    val me = LocalMe.current
    val seeAll = seeAllAfter(parts)
    val bare = parts.none { it is HomePart.Titles || it is HomePart.Folders }
    val page = LocalConfiguration.current.screenHeightDp.dp
    val height = heroHeight(page)
    val width = LocalPageWidth.current
    val scope = rememberCoroutineScope()
    val again: () -> Unit = { scope.launch { desk.reloadHome() } }
    val big = @Composable { HeroPager(state.content.hero, height, trailers = true, hangs = true, still = !hero) }
    PageFrame(tr("nav.home"), glow = me?.let { cssColor(it.profile.color) }, art = hero, until = page * 0.22f, head = if (hero) big else null, again = {
        desk.browsing?.tmdb?.forget()
        desk.reloadHome()
        // Over when Home stands anew.
        delay(300)
        model?.state?.first { !it.loading }
    }) {
        // Under the big picture where there is one, at the top where there is none.
        if (phone?.app?.update != null) item("update") { UpdateCard(phone.app) }
        // The big picture stands with the page's name when it leads, and where the profile put it else.
        items(parts.filterNot { hero && it == HomePart.Hero }, { it.id }) { part ->
            when (part) {
                HomePart.Hero -> big()
                HomePart.Again -> {
                    val title = tr("Continue Watching")
                    ContinueLead(title, going, more = if (going.size > 1) ({ way.open(Page.Grid(ListPage.Home("continue-titles", title))) }) else null)
                }
                HomePart.Episodes -> {
                    val title = tr("New Episodes")
                    Shelf(title, episodes, { it.source }, more = if (episodes.size > 3) ({ way.open(Page.Grid(ListPage.Home("new-episodes", title))) }) else null) { _, p ->
                        ContinueCard(p, CardSize.continues(width), menu = { desk.menu(p) }) { desk.resume(p) }
                    }
                }
                is HomePart.Titles -> {
                    val r = part.row
                    val all = { way.open(allOf(r, desk.addons)) }
                    // The row as it is when the cards ask.
                    val deck = DeckSource(r.id, { model?.state?.value?.content?.rows?.firstOrNull { it.id == r.id }?.items ?: r.items }, { model?.more(r.id) }, model?.state ?: emptyFlow<Unit>())
                    if (r.id == Because.KEY) BecauseShelf(r, deck, all)
                    else Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        TitleShelf(r.id, r.title, r.items, note = r.addon, ranked = r.ranked, more = all, goesOn = { model?.more(r.id) }, deck = deck)
                        if (r.id == seeAll) SeeAllButton(r.title, go = all)
                    }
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

/** The first of what goes on large, the two after it side by side beneath. */
@Composable
internal fun ContinueLead(title: String, items: List<PlayShown>, more: (() -> Unit)?) {
    val desk = LocalBrowseDesk.current
    val split = ContinueSplit.of(items)
    val width = LocalPageWidth.current - Theme.inset * 2
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ShelfHead(title, more = more)
        Column(Modifier.padding(horizontal = Theme.inset), Arrangement.spacedBy(Theme.gap)) {
            split.lead?.let { p -> key(p.source) { ContinueCard(p, width, ratio = 0.54f, menu = { desk.menu(p) }) { desk.resume(p) } } }
            if (split.tiles.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(Theme.gap)) {
                split.tiles.forEach { p -> key(p.source) { ContinueTile(p, Modifier.weight(1f)) } }
                if (split.tiles.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun ContinueTile(item: PlayShown, modifier: Modifier) {
    val desk = LocalBrowseDesk.current
    val press = remember { MutableInteractionSource() }
    Row(
        modifier.sinks(press).semantics(mergeDescendants = true) { contentDescription = item.title.name; stateDescription = item.said }
            .holdMenu(press, items = { desk.menu(item) }) { desk.resume(item) }.background(Theme.surface, Theme.cardShape).heightIn(min = 64.dp).padding(6.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
    ) {
        if (!bigText) Art(item.url ?: wideArt(item.title), 96.dp, Modifier.size(52.dp).clip(RoundedCornerShape(10.dp)), or = item.or)
        Column(Modifier.clearAndSetSemantics { }, Arrangement.spacedBy(2.dp)) {
            Text(item.title.name, style = Type.footnote.bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Fit(item.line, Type.caption, color = Theme.inkMuted, least = 0.8f)
        }
    }
}

/** Home's row about what was watched last: its first title large, the rest as posters. */
@Composable
private fun BecauseShelf(r: ShelfRow, deck: DeckSource, more: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ShelfHead(r.title, more = more)
        r.items.firstOrNull()?.let { first -> key(first.id) { FeatureCard(first, r.id, deck = deck) } }
        if (r.items.size > 1) TitleShelf("${r.id}-rest", r.title, r.items.drop(1), headless = true, deck = deck)
    }
}

@Composable
private fun Sagas() {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val width = CardSize.wide(LocalPageWidth.current) * 0.82f
    Shelf(tr("Collections"), remember { COLLECTIONS_CATALOG.take(30) }, { it.id }, more = { way.open(Page.Collections) }) { _, s -> SagaCover(s.id, s.name, width) }
}

/** A film series as a cover of up to three of its pictures. */
@Composable
private fun SagaCover(id: Long, name: String, width: Dp) {
    val desk = LocalBrowseDesk.current
    val way = LocalWay.current
    val from = "series|$id"
    val cards = LocalCardDesk.current
    val saga = SagaRef(id, name).pictured()
    // Asked for once the card is there to be seen; by its films where TMDB has no picture under this number.
    val found by produceState(emptyList<String>(), desk, cards, id) { cards.seek(saga); value = desk.sagaPictures(id) }
    val pictures = (listOfNotNull(cards.wide(saga)) + found).distinct().take(3)
    val height = width * 0.62f
    val side = width * 0.34f
    val press = remember { MutableInteractionSource() }
    Column(
        Modifier.width(width).sinks(press).semantics(mergeDescendants = true) { contentDescription = name }.holdMenu(press, items = { emptyList() }) { way.open(Page.Saga(SagaRef(id, name, pictures.firstOrNull())), from) },
        Arrangement.spacedBy(6.dp),
    ) {
        Row(Modifier.size(width, height).growsPage(from, Theme.card).clip(Theme.cardShape).background(Theme.surface), Arrangement.spacedBy(2.dp)) {
            Art(pictures.firstOrNull(), width, Modifier.size(if (pictures.size > 1) width - side - 2.dp else width, height))
            if (pictures.size > 1) Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                pictures.drop(1).forEach { Art(it, side, Modifier.size(side, if (pictures.size == 2) height else (height - 2.dp) / 2)) }
            }
        }
        Text(name, Modifier.clearAndSetSemantics { }, style = Type.footnote.bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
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
