package app.harbor.phone.pages.discover

import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.CatalogueClient
import app.harbor.core.browse.CatalogueDesk
import app.harbor.core.browse.DiscoverModel
import app.harbor.core.browse.FeedModel
import app.harbor.core.browse.GridModel
import app.harbor.core.browse.PageRows
import app.harbor.core.browse.RowsLoader
import app.harbor.core.browse.StreamingService
import app.harbor.core.browse.TitleGrid
import app.harbor.core.home.HomeModel
import app.harbor.core.data.BundledLists
import app.harbor.phone.base.Feed
import app.harbor.phone.base.PersonRef
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.PlayShown
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.json.JsonObject

/**
 * What Home, Discover and the pages behind them ask of the app. The app's own joins it to the model;
 * as it stands here there is nothing to show. Models are made once per profile and kept by the desk,
 * so a page is found as it was left.
 */
open class BrowseDesk {
    /** Null until a profile is in. */
    open val browsing: Browsing? get() = null
    /** Lives as long as the profile; models load on it. */
    open val scope: CoroutineScope? get() = null
    open val kid: Boolean get() = browsing?.isKid == true
    /** The profile signed in to Stremio, or has addons of its own. */
    open val addons: List<JsonObject> get() = emptyList()
    open val home: HomeModel? get() = null
    /** Asks for Home anew. */
    open suspend fun reloadHome() {}
    open fun continueWatching(): List<PlayShown> = emptyList()
    open fun resume(item: PlayShown) {}
    /** What can be done with such a card: another source, its page, off the row. */
    open fun menu(item: PlayShown): List<MenuItem> = emptyList()
    /** A lying picture of a film series, for its tile on Home. */
    open suspend fun sagaPicture(id: Long, name: String? = null): String? = null
    /** Up to three pictures of a film series: its own, then its films'. */
    open suspend fun sagaPictures(id: Long): List<String> = emptyList()
    open fun newEpisodes(): List<PlayShown> = emptyList()
    /** Discover's own rows of the day; null until a profile is in. */
    open fun discover(): FeedModel? = null
    open fun feed(feed: Feed): FeedModel? = null
    open val lists: BundledLists? get() = null
    open val extras: DiscoverModel? get() = null
    open val catalogues: CatalogueDesk? get() = null
    open val client: CatalogueClient = CatalogueClient()
    /** A grid's model, kept under `key`. */
    open fun grid(key: String, make: () -> TitleGrid?): GridModel? {
        val scope = scope ?: return null
        return kept.getOrPut(key) { GridModel(make() ?: return null, scope) }
    }
    /** One page of a Trakt list by its path, as titles; for a folder's lists. */
    open suspend fun traktPage(path: String): List<Meta> = emptyList()

    /** How the profile arranged "movies", "shows", "anime" or "discover". */
    open fun pageRows(page: String): PageRows = PageRows()
    /** The streaming services the profile ticked. */
    open val services: List<StreamingService> get() = emptyList()
    open suspend fun topPeople(): List<PersonRef> = emptyList()
    /** Changes the `home` document. */
    open fun arrangeHome(edit: (JsonObject) -> JsonObject) {}

    /** The places a PIN holds as things stand: "movies", "shows", "anime". Their titles are in no list. */
    open val held: Set<String> get() = emptySet()
    /** What was left part-way of the page's kind: shows alone on Shows, anime on Anime, all on Kids. */
    open fun continueWatching(feed: Feed): List<PlayShown> = continueWatching()
    /** "Top Picks for You" on Anime; null until a profile is in. */
    open val picks: StateFlow<List<Meta>>? get() = null
    /** Chooses them, once the page's rows are there; [visit] is that opening of the page, [hero] its big picture, which they leave out. */
    open fun loadPicks(visit: String, hero: List<Meta>) {}
    /** The page's rows asked anew, as [feed] makes them (null: [discover]); for a page pulled down. */
    open fun loader(feed: Feed?): RowsLoader? = null
    /** A page of rows of its own (a genre's, a studio's), kept under `key`. */
    fun rows(key: String, make: () -> RowsLoader?): FeedModel? {
        val scope = scope ?: return null
        return keptRows.getOrPut(key) { FeedModel(make() ?: return null, scope, tells = true) }
    }

    private val kept = HashMap<String, GridModel>()
    private val keptRows = HashMap<String, FeedModel>()
}

val LocalBrowseDesk = staticCompositionLocalOf { BrowseDesk() }
