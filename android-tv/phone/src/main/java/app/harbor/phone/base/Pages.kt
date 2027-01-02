package app.harbor.phone.base

import app.harbor.core.data.Award
import app.harbor.core.data.Brand
import app.harbor.core.library.PeopleDepartment
import app.harbor.tv.Meta
import app.harbor.tv.Video
import java.util.UUID

enum class PhoneTab { Home, Discover, Library, Search }

/** A person as a card knows them. */
data class PersonRef(val number: Long, val name: String, val photo: String?, /** What they are known for, or the part they play. */ val note: String? = null)

/** A film collection of TMDB's, as a card. */
data class SagaRef(val id: Long, val name: String, val backdrop: String? = null, val count: Int? = null) {
    /** Half of Loaf's own choice has no number, only its name, by which it is looked up. */
    val key: String get() = if (id > 0) "$id" else name
}

/** A streaming service: the Mac's name for it ("netflix"), its own, and TMDB's numbers for it. */
data class ServiceRef(val key: String, val name: String, val numbers: List<Int> = emptyList(), val mark: String? = null)

/** What a page of titles side by side holds. `kind` is "movie" or "tv". */
sealed interface ListPage {
    data class Studio(val id: Int, val name: String) : ListPage
    data class Network(val id: Int, val name: String) : ListPage
    data class Genre(val id: Int, val name: String, val kind: String) : ListPage
    /** Any other of TMDB's questions, as the Discover rules ask it. */
    data class Filter(val query: Map<String, String>, val name: String, val kind: String) : ListPage
    /** A row of one of Discover's pages. */
    data class Row(val feed: Feed, val key: String, val title: String) : ListPage
    data class Catalogue(val base: String, val type: String, val id: String, val name: String, val genre: String? = null) : ListPage
    /** One of Home's own rows. */
    data class Home(val id: String, val title: String) : ListPage
}

/** Discover's pages for one kind of title. */
enum class Feed(/** What a PIN holds it under (lockable-tabs.ts). */ val lockKey: String? = null) { Movies("movies"), Shows("shows"), Anime("anime"), Kids }

/** My Library's own lists, and those of the profile's trackers. */
enum class LibraryTab { Saved, History, Trakt, AniList, Mal, Simkl, PublicMeta, Letterboxd }

/** A list no other page has: the best known of a cinema or of ten years. */
sealed interface KindList {
    data object Bollywood : KindList
    data object RegionalIndian : KindList
    data class Decade(val from: Int) : KindList
    data object Awards : KindList
}

/** Every page that can stand on a tab's way. Sources, Settings, the player and a collection being changed lie over the tabs instead ([Way]). */
sealed interface Page {
    /** `resume`: the video to begin on, where a card said which. */
    data class Title(val title: Meta, val resume: String? = null) : Page
    data class Episode(val title: Meta, val video: Video, val meta: Meta? = null) : Page
    data class Grid(val list: ListPage) : Page
    data class Person(val person: PersonRef) : Page
    /** The most popular, of one trade or of actors. */
    data class People(val trade: PeopleDepartment? = null) : Page
    data class Saga(val saga: SagaRef) : Page
    data class Collection(val id: String) : Page
    /** One of an addon's own. */
    data class AddonCollection(val title: Meta) : Page
    /** A kept list, an award, the studios or networks, by their names in the app's files. */
    data class Curated(val name: String) : Page
    data class Prize(val award: Award) : Page
    data class Brands(val kind: Brand.Kind) : Page
    data class Service(val service: ServiceRef) : Page
    /** A folder of a row the profile brought to Home, and one of its lists. */
    data class Folder(val row: String, val folder: String, val list: String? = null) : Page
    data class OfFeed(val feed: Feed) : Page
    data object Catalogues : Page
    data object Collections : Page
    data object Downloads : Page
    data object Calendar : Page
    data class Entries(val tab: LibraryTab) : Page
    data class Kind(val list: KindList) : Page
}

/** One page on a tab's way. */
data class Step(
    val page: Page,
    /** The card it grew out of (`growsPage`). */
    val from: String? = null, val id: String = UUID.randomUUID().toString(),
    /** The swipeable cards it was opened from, which are there again as it is left. */
    val deck: CardDeck? = null, val source: DeckSource? = null,
)

/** What the sources list is for: a title, and the episode when it is a show. */
data class SourcesRequest(
    val title: Meta,
    val videoId: String,
    val episode: Video? = null,
    /** Where to start, when the viewer asked to carry on. */
    val startMs: Long? = null,
    /** Plays by itself once the sources are in, as the profile's settings say; the list otherwise. */
    val auto: AutoPick? = null,
    /** Picked to be saved, not played. */
    val download: Boolean = false,
    /** Saved together, from one source that holds them all. */
    val season: List<Video> = emptyList(),
)

/** Which source a press of Play may start without asking: the last one, the season's release, the best ranked. */
data class AutoPick(val last: Boolean = false, val season: Boolean = false, val best: Boolean = false)

/** Settings, and the page to begin on ("addons", "advanced"); null for its first. */
data class SettingsOpening(val page: String? = null, val id: String = UUID.randomUUID().toString())

/** A collection being made (`of` null) or changed, and the title it was begun with. */
data class CollectionDraft(val of: String? = null, val adding: Meta? = null, val id: String = UUID.randomUUID().toString())
