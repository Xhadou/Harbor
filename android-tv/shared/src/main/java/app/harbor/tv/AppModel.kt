package app.harbor.tv

import app.harbor.core.tracking.Letterboxd
import app.harbor.core.tracking.TrackerSignins
import kotlinx.coroutines.sync.Mutex
import app.harbor.core.browse.Browsing
import app.harbor.core.home.heroWatchable
import app.harbor.core.base.tr
import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.flow.transformWhile
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlinx.coroutines.withContext

sealed interface Screen {
    data object Login : Screen
    data object Home : Screen
    data object Who : Screen
    data object HarborLogin : Screen
    /** Getting the account's vault key: a code for another device, or the recovery key. */
    data object Unlock : Screen
    /** `setting` = choosing a new PIN for the profile instead of unlocking it; `parent` = the parent PIN holding a kid profile is asked for. */
    data class Pin(val profile: TvProfile, val ask: PinAsk) : Screen
    /** A kid profile has watched its day's limit. */
    data object TimeUp : Screen
    data class Detail(val type: String, val id: String, val name: String, val poster: String?, val resumeVideo: String? = null) : Screen
    /** Someone from a title's cast, by TMDB id. */
    data class Person(val id: Long, val name: String, val photo: String?) : Screen
    /** Every curated collection, by category. */
    data object Collections : Screen
    /** Settings > Licences. */
    data object Licences : Screen
    /** Connecting Trakt or Simkl: a code to type on another device. */
    data class Link(val tracker: Tracker) : Screen
    /** Adding a source from a title that has none: the options of the addon at [url], or null for any addon's link. */
    data class AddSource(val url: String?, val name: String) : Screen
    /** A TMDB collection: a saga's films. */
    data class Collection(val id: Long, val name: String, val poster: String?) : Screen
    /** A playback, and the source it came from, so the next episode can keep to the same release. */
    data class Play(
        val url: String, val title: String, val type: String, val id: String, val name: String, val poster: String?, val videoId: String,
        val addon: String? = null, val bingeGroup: String? = null,
        /** Where to start, when it isn't the saved progress: another source of the same video keeps the place. */
        val startMs: Long? = null,
    ) : Screen
}

/** A menu over the page, as each app draws its own; while one is open nothing under it is moved. */
interface OpenMenu

/** Which PIN is typed, and what the right one does. */
sealed interface PinAsk {
    data object Set : PinAsk
    class Own(val then: () -> Unit) : PinAsk
    /** The one a grown-up set to hold a child's profile. */
    class Parent(val then: () -> Unit) : PinAsk
}

/** A row of titles; [addon] names the addon whose catalog it is, for the profiles that show that. */
@kotlinx.serialization.Serializable
data class Row(val title: String, val items: List<Meta>, val addon: String? = null)

internal const val CINEMETA_NAME = "Cinemeta"
private const val BECAUSE = "Because you watched "

/** The rail's places. Home and the browse pages share one screen; the rail switches between them. */
enum class Place(val label: String, /** What the Mac calls it when locking it (lockable-tabs.ts). */ val lockKey: String? = null) {
    Search("Search"), Home("Home"), Movies("Movies", "movies"), Shows("Shows", "shows"), Discover("Discover", "discover"),
    Anime("Anime", "anime"), Library("My Library", "library"), Settings("Settings"),
}

/** Cinemeta's genres worth a row on Movies and Shows, in the order they are shown. */
val PLACE_GENRES = listOf("Action", "Comedy", "Drama", "Thriller", "Sci-Fi", "Animation", "Crime", "Documentary")

/** Cinemeta's genres, for when its manifest isn't among the profile's addons. */
private val CINEMETA_GENRES = mapOf(
    "movie" to listOf("Action", "Adventure", "Animation", "Biography", "Comedy", "Crime", "Documentary", "Drama", "Family", "Fantasy", "History", "Horror", "Mystery", "Romance", "Sci-Fi", "Sport", "Thriller", "War", "Western"),
    "series" to listOf("Action", "Adventure", "Animation", "Biography", "Comedy", "Crime", "Documentary", "Drama", "Family", "Fantasy", "History", "Horror", "Mystery", "Romance", "Sci-Fi", "Sport", "Thriller", "War", "Western", "Reality-TV", "Talk-Show", "Game-Show"),
)

/** At which of Home's looks (MainActivity) the library is asked after, and at which the Loaf account is. */
private const val LIBRARY_LOOKS = 3
private const val ACCOUNT_LOOKS = 9

/** How long Movies and Shows wait with the rest of the page for the profile's addons, whose rows come first. */
private const val ADDONS_WAIT_MS = 4_000L

/** How long a press on an anime card waits for the card's Kitsu entry. */
private const val KITSU_WAIT_MS = 6_000L

/** How long Continue Watching waits for the shows it doesn't know yet, before it is shown without them. */
private const val PAGES_WAIT_MS = 3_000L

/** What a phone sent can't sign this TV in: a part is missing, or it is of a kind this version doesn't know. */
private const val UNUSABLE = "Loaf couldn't use what your phone sent. Scan the new code to try again."

/** Sources the player tries by itself after the first fails, before it gives up. */
private const val MAX_FALLBACKS = 3

/** The account read this long ago is still as it is: choosing a profile at launch doesn't read it again. */
private const val FRESH_MS = 20_000L

/** A few changes of Home in a row are written once. */
private const val KEEP_REST_MS = 2_000L

/** The least time between two changes of a list of sources that is still coming in, as on the phone. */
private const val LIST_REST_MS = 250L

/** First try at once, then after 5 s, 20 s and a minute: long enough to ride out a slow spell. */
private val SAVE_RETRY_WAITS_MS = longArrayOf(0, 5_000, 20_000, 60_000)

/** A failure the same request may get past later (no connection, a busy server); Loaf refusing for good (too large, bad request) would only fail again. */
internal fun Throwable.mayPassLater(): Boolean = (this as? HarborException)?.retryable ?: true

/**
 * Runs `write`, then `refresh` whether or not the write got through: the list on screen follows
 * what the stores hold now, and a failed write is still reported to `onFailure`.
 */
internal suspend fun writeThenRefresh(write: suspend () -> Unit, refresh: () -> Unit, onFailure: (Throwable) -> Unit) {
    try { write() } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Throwable) { onFailure(e) }
    try { refresh() } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Throwable) { onFailure(e) }
}

/**
 * Runs `attempt` after each wait in turn until it succeeds, and stops once the save is no
 * longer wanted (a newer one carries the newer position). A timed-out save on closing the
 * player was otherwise lost: nothing came after it.
 */
internal suspend fun retrySave(waitsMs: LongArray, stillWanted: () -> Boolean, attempt: suspend () -> Boolean): Boolean {
    for (wait in waitsMs) {
        if (wait > 0) {
            kotlinx.coroutines.delay(wait)
            if (!stillWanted()) return false
        }
        if (attempt()) return true
    }
    return false
}

@OptIn(DelicateCoroutinesApi::class)
class AppModel(app: Application, val host: AppHost) : AndroidViewModel(app) {
    private val prefs = host.storage.preferences(app)
    init { app.cacheDir?.let { Net.keep(java.io.File(it, "web")) } }
    /** Places that haven't reached Stremio or the vault yet, on this device till they have. */
    private val waiting = WaitingPlaces(prefs)
    private val changesToShare = ChangesToShare(prefs)
    val harbor = HarborAccount(prefs).also { it.finishSignOut() }
    private val owner = DeviceOwner(prefs).also { it.settle(harbor.accountId.takeIf { _ -> harbor.signedIn }) }
    /** The Stremio login typed on this TV and not sealed with a profile. */
    private var authKey: String? = prefs.getString(DeviceOwner.STREMIO, null)
    /** Loaf ended this TV's session: the sign-in page comes up, once a player that is on has closed. */
    var harborEnded by mutableStateOf(harbor.ended)
        private set
    init { harbor.onEndedChange = { e -> viewModelScope.launch { harborEnded = e } } }
    val pins = PinStore(prefs)
    val pinGuard = PinGuard(prefs)
    /** The household's PINs as Settings sets them: a child's is the way out, and the way in where it was asked for. */
    val profilePins by lazy { ProfilePins(pins, pinGuard, vault) }
    var profiles by mutableStateOf(harbor.cachedRoster())
    var active by mutableStateOf<TvProfile?>(null)
    var rosterLoading by mutableStateOf(false)

    val vault = Vault(prefs, harbor)
    /** The profile's synced settings, with the Mac's field names. */
    var profileSettings: ProfileSettingsStore = VaultProfileSettings(vault, { primarySyncId }, prefs)
    /** Where Settings is, kept while the rest of the app is used. */
    val settingsNav = SettingsNav()
    /** How a phone answers what the TV asks for (a key, an address, a sign-in). */
    var handover: Handover = HarborHandover(Net.client, HARBOR_SERVICE)
    /** The devices signed in to the account, this one among them. */
    val sessions = Sessions(prefs, harbor, "${host.appName} ${Updates.currentVersion(app)}", host.deviceName)
    var vaultStatus by mutableStateOf(vault.status())
    /** The Stremio login Home uses: the profile's own from the vault, else the one typed on this TV. */
    private var activeKey by mutableStateOf(authKey)
    /** Whether the active profile has a Stremio login; without one Loaf keeps its watchlist, addons and places. */
    val hasStremio: Boolean get() = activeKey != null
    /** True when that login came from the vault, so this TV has nothing of its own to sign out of. */
    var vaultLogin by mutableStateOf(false)
    /**
     * The active profile keeps its places to itself: apart from the Stremio login it shares, or without
     * one. Asked each time: the settings it hangs on change here and on other devices.
     */
    private val privateWatching: Boolean
        get() = active?.let { activeKey == null || watchesApart(it, profiles, settingsOf(it.syncId)) } == true

    // Who's watching comes first on every launch; without a Loaf account there is only its sign-in.
    val stack = mutableStateListOf<Screen>(if (harbor.signedIn && !harbor.ended) Screen.Who else Screen.HarborLogin)
    val screen: Screen get() = stack.last()

    var introShowing by mutableStateOf(host.hasIntro)
    var introSkipped by mutableStateOf(false)
    var introArrived by mutableStateOf(false)

    val version = Updates.currentVersion(app)
    var update by mutableStateOf<TvRelease?>(null)
    var updateStatus by mutableStateOf<UpdateStatus>(UpdateStatus.Idle)

    var busy by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)

    var continueWatching by mutableStateOf<List<LibItem>>(emptyList())
    var rows by mutableStateOf<List<Row>>(emptyList())
    /** The profile's saved titles, newest first, for My Library. */
    var saved by mutableStateOf<List<Meta>>(emptyList())
        private set

    var place by mutableStateOf(Place.Home)
    /** Search's query, results and recent searches; recent searches are kept per profile. */
    val search = SearchState(prefs, viewModelScope, { active?.syncId }) { q -> searchSources(q, addons, tmdbKey(), anime = shown(Place.Anime)) }
    /** Per place: the card focus left from ("row/id") and the page's scroll, so Back returns to them. */
    val returnTo = mutableMapOf<Place, String>()
    val scrollOf = mutableMapOf<Place, Pair<Int, Int>>()
    /** The browse pages' rows, fetched the first time a page opens and kept for the session. */
    var placeRows by mutableStateOf<Map<Place, List<Row>>>(emptyMap())
        private set

    /** Why a place has no rows, when it can't have any (Discover without a TMDB key) or none came. */
    var placeNote by mutableStateOf<Map<Place, String>>(emptyMap())
        private set
    /** Places asked for again from their note, while they are. */
    var placeTrying by mutableStateOf<Set<Place>>(emptySet())
        private set

    /** Whether asking again can help the place: Discover needs a key first. */
    fun canTryAgain(p: Place): Boolean = p != Place.Discover || hasTmdbKey()

    /** The note's "Try again". The note stays until there is something in its place. */
    fun tryAgain(p: Place) {
        if (p in placeTrying) return
        placeTrying = placeTrying + p
        load(p)
    }

    /** The profile whose PIN was typed for its locked places; they lock again when the profile changes. */
    private var unlockedFor by mutableStateOf<String?>(null)

    /** The profile that is on has places locked. The PIN that opened the profile doesn't open them:
     *  a grown-up types it and hands over the remote. Without a PIN there is nothing to lock with. */
    private val locked: Boolean get() = active?.let { it.lockedTabs.isNotEmpty() && pins.has(it.syncId) && unlockedFor != it.syncId } == true

    /** For a way into Settings other than the sidebar's: whether the PIN is still to be asked, and that it was given. */
    val settingsLocked: Boolean get() = locked
    fun unlockSettings() { unlockedFor = active?.syncId }

    /** Whether the sidebar offers the place. */
    fun shown(p: Place): Boolean = !holds(p.lockKey)

    /** A locked tab by the Mac's name for it; the calendar is one too, without a place of its own. */
    fun holds(lockKey: String?): Boolean = locked && lockKey in active?.lockedTabs.orEmpty()

    /** Opens a rail place; Movies, Shows and Discover fetch their rows once. */
    fun go(p: Place) {
        if (kid && p != Place.Home) return
        if (!shown(p)) return
        val me = active
        // As on the Mac: Settings asks for the PIN, and the places it held back come with it.
        if (p == Place.Settings && locked && me != null) return push(Screen.Pin(me, PinAsk.Own { unlockedFor = me.syncId; go(p) }))
        place = p
        if (p !in placeTrying) placeNote = placeNote - p
        load(p)
    }

    private fun load(p: Place) {
        when (p) {
            Place.Discover -> discover()
            Place.Anime -> anime()
            // Its old place on the page means nothing once the rows are in another order.
            Place.Movies, Place.Shows -> {
                if (shelfRows.getValue(p).follow(rowsOf(p), onScreen = false)) { returnTo.remove(p); scrollOf.remove(p) }
                val me = active?.syncId
                if (addonsOf == null && !addonsLate) viewModelScope.launch {
                    kotlinx.coroutines.delay(ADDONS_WAIT_MS)
                    if (active?.syncId == me) goOnWithoutAddons()
                }
            }
            else -> return
        }
    }

    private val shelfRows = listOf(Place.Movies, Place.Shows).associateWith { p ->
        PlaceRows(viewModelScope, ask = { if (it.base == Stremio.CINEMETA) Stremio.titles(typeOf(p)!!, it.id) else Stremio.catalog(it.base, typeOf(p)!!, it.id) }) { rows, busy, failed ->
            placeRows = placeRows + (p to rows)
            if (rows.isNotEmpty()) landed(p)
            else if (!busy) landed(p, if (failed) "Couldn't load the titles. Check that ${host.thisDevice} is online, then try again." else "There is nothing here right now.")
        }
    }

    /** The place has its rows, or the `note` on why it has none. */
    private fun landed(p: Place, note: String? = null) {
        placeNote = if (note == null) placeNote - p else placeNote + (p to note)
        placeTrying = placeTrying - p
    }

    /** The rows of Movies or Shows in the page's order. Until the addons are read, the ones above theirs. */
    private fun rowsOf(p: Place): List<CatalogRow> {
        // By rating is a list only Cinemeta has.
        val top = listOf(CatalogRow("Popular", Stremio.CINEMETA, "top", null), CatalogRow("Top rated", Stremio.CINEMETA, "imdbRating", CINEMETA_NAME))
        if (addonsOf == null && !addonsLate) return top
        val genres = PLACE_GENRES.map { CatalogRow(it, Stremio.CINEMETA, Stremio.catalogPath("top", it), null) }
        return top + addonRows(addons, typeOf(p)!!, taken = (top + genres).map { it.title }) + genres
    }

    /** The addons are read, or have changed: the page being looked at gets their rows under its own, another is put in order when it opens. */
    private fun followAddons() {
        shelfRows.forEach { (p, rows) -> if (place == p) rows.follow(rowsOf(p), onScreen = true) }
    }

    /**
     * Discover: TMDB's rails, as the Mac's Discover page has them (tmdb-catalogs.ts): what's in
     * cinemas, trending, popular, top rated, on the air. A title shows in the first row that has
     * it only; rows land in order, so one never loses a card it already showed.
     */
    private fun discover() {
        val p = Place.Discover
        if (placeRows.containsKey(p)) return
        val key = tmdbKey()
        if (key == null) return landed(p, "Discover needs a TMDB key. Add one in Settings, under Connections & keys.")
        placeRows = placeRows + (p to emptyList())
        val owner = active?.syncId
        val day = 86_400_000L
        val now = System.currentTimeMillis()
        val date = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("UTC") }
        val region = macString("region")?.takeIf { it.length == 2 } ?: "US"
        val rows = listOf(
            Triple("In cinemas", "discover/movie", "movie") to "&region=$region&with_release_type=3&release_date.gte=${date.format(java.util.Date(now - 75 * day))}" +
                "&release_date.lte=${date.format(java.util.Date(now + 7 * day))}&with_runtime.gte=60&sort_by=popularity.desc",
            Triple("Trending movies", "trending/movie/week", "movie") to "",
            Triple("Trending shows", "trending/tv/week", "tv") to "",
            Triple("Popular movies", "movie/popular", "movie") to "&region=$region",
            Triple("Popular shows", "tv/popular", "tv") to "",
            Triple("Top rated movies", "movie/top_rated", "movie") to "&region=$region",
            Triple("Top rated shows", "tv/top_rated", "tv") to "",
            Triple("On the air", "tv/on_the_air", "tv") to "",
        )
        viewModelScope.launch {
            val loaded = rows.map { (r, query) ->
                async(Dispatchers.Default) { r.first to runCatching { Tmdb.list(key, r.second, r.third, query) }.getOrNull().orEmpty() }
            }
            val done = mutableListOf<Row>()
            val seen = HashSet<String>()
            for (d in loaded) {
                val (title, items) = d.await()
                if (active?.syncId != owner) return@launch
                val fresh = items.filter { seen.add(it.id) }
                if (fresh.isNotEmpty()) { done += Row(title, fresh); landed(p) }
                placeRows = placeRows + (p to done.toList())
            }
            // Nothing came back: say so, and try again the next time the page opens.
            if (done.isEmpty()) { placeRows = placeRows - p; landed(p, "Couldn't reach TMDB. Try again in a moment.") }
        }
    }

    /** Anime: MyAnimeList's lists, landing in order; the source takes four requests a second. */
    private fun anime() {
        val p = Place.Anime
        if (placeRows.containsKey(p)) return
        placeRows = placeRows + (p to emptyList())
        val owner = active?.syncId
        viewModelScope.launch {
            val loaded = Anime.ROWS.mapIndexed { i, (title, path) ->
                async(Dispatchers.Default) {
                    kotlinx.coroutines.delay(i * 300L)
                    Row(title, runCatching { Anime.row(path) }.onFailure { android.util.Log.w("HarborTV", "anime row failed: ${it.javaClass.simpleName}") }.getOrDefault(emptyList()))
                }
            }
            val done = mutableListOf<Row>()
            for (d in loaded) {
                val row = d.await()
                if (active?.syncId != owner) return@launch
                if (row.items.isNotEmpty()) { done += row; landed(p) }
                placeRows = placeRows + (p to done.toList())
            }
            if (done.isEmpty()) { placeRows = placeRows - p; landed(p, "Couldn't reach MyAnimeList. Try again in a moment.") }
        }
    }

    /** Collections fetched, by TMDB id; null while one loads, absent when it failed or wasn't asked for. */
    val collections = androidx.compose.runtime.mutableStateMapOf<Long, TmdbCollection?>()
    /** The card left on each collection's page, so Back from a film lands on it. */
    val collectionReturn = HashMap<Long, String>()
    /** The card left on All collections. */
    var collectionsReturn: String? = null

    fun hasTmdbKey() = tmdbKey() != null

    /** Fetches a collection once (its card's poster, its page's films). */
    fun loadCollection(id: Long) {
        if (collections.containsKey(id)) return
        val key = tmdbKey() ?: return
        collections[id] = null
        viewModelScope.launch {
            val got = withContext(Dispatchers.Default) { runCatching { Tmdb.collection(key, id) }.getOrNull() }
            if (got != null) collections[id] = got else collections.remove(id)
        }
    }

    fun openCollection(c: Screen.Collection) {
        push(c)
        loadCollection(c.id)
    }

    private fun typeOf(p: Place) = when (p) { Place.Movies -> "movie"; Place.Shows -> "series"; else -> null }

    /** The genres Movies and Shows filter by: Cinemeta's own list for the type, else the usual few. */
    fun genresFor(p: Place): List<String> {
        val type = typeOf(p) ?: return emptyList()
        val cinemeta = addons.firstOrNull { it.base == Stremio.CINEMETA }?.catalogs?.firstOrNull { it.type == type && it.id == "top" }
        return cinemeta?.genres?.takeIf { it.isNotEmpty() } ?: CINEMETA_GENRES[type].orEmpty()
    }

    /** Per place, the genre picked on the page's filter row; none for all of it. */
    var pickedGenre by mutableStateOf<Map<Place, String>>(emptyMap())
        private set
    /** A picked genre's titles so far, by "place/genre", and whether its catalog has run out. */
    var genreTitles by mutableStateOf<Map<String, List<Meta>>>(emptyMap())
        private set
    /** Picked genres none of whose titles could be read. */
    var genreFailed by mutableStateOf<Set<String>>(emptySet())
        private set
    private val genreEnded = mutableSetOf<String>()
    private val genreLoading = mutableSetOf<String>()

    fun pickGenre(p: Place, genre: String?) {
        pickedGenre = if (genre == null) pickedGenre - p else pickedGenre + (p to genre)
        // Back to the top of the page: the old place in a list it no longer shows means nothing.
        scrollOf.remove(p)
        if (genre != null && genreTitles["${p.name}/$genre"] == null) moreOfGenre(p)
    }

    /** The next page of the picked genre, as the grid nears its end. */
    fun moreOfGenre(p: Place) {
        val type = typeOf(p) ?: return
        val genre = pickedGenre[p] ?: return
        val key = "${p.name}/$genre"
        if (key in genreEnded || !genreLoading.add(key)) return
        val have = genreTitles[key].orEmpty()
        genreFailed = genreFailed - key
        viewModelScope.launch {
            val page = withContext(Dispatchers.Default) {
                runCatching { Stremio.titles(type, Stremio.catalogPath("top", genre, have.size)) }.getOrNull()
            }
            genreLoading.remove(key)
            if (page == null) { if (have.isEmpty()) genreFailed = genreFailed + key; return@launch }
            if (page.isEmpty()) genreEnded += key
            genreTitles = genreTitles + (key to (have + page).distinctBy { it.id })
        }
    }

    private var addons: List<Addon> = emptyList()
        set(value) { field = value; sourceless = value.none { it.has("stream") } }
    private var sourceless by mutableStateOf(true)
    /** The profile's addons are read, and none of them finds streams: Play has nobody to ask. */
    val nobodyToAsk: Boolean get() = sourceless && addonsOf != null
    /** Whether the profile may do something about that: a child may not, nor one that takes the primary's addons as they are. */
    val mayAddSources: Boolean get() = active != null && !kid && accountEdits.topicShown(SettingsTopic.Addons)

    /** Does [then], which changes what Settings holds, from elsewhere in the app: behind the same PIN, where it asks for one. */
    fun pastSettingsLock(then: () -> Unit) {
        val me = active
        if (locked && me != null) push(Screen.Pin(me, PinAsk.Own { unlockedFor = me.syncId; then() })) else then()
    }

    /** To the catalogue of addons in Settings, from a title's sources. */
    fun browseAddons() = pastSettingsLock {
        dropStreams()
        settingsNav.goTo(SettingsTopic.Addons, SettingsStep("add", "Add an addon"), SettingsStep("catalogue", "Stremio's catalogue"))
        // The focus starts on the page's first row, or the one that waits for it.
        val first = (addonCollection.catalog as? CatalogResult.Loaded)?.addons?.firstOrNull()
        returnTo[Place.Settings] = "${settingsNav.pageId()}|${first?.let { "cat:${it.transportUrl}" } ?: "wait"}"
        stack.clear()
        stack.add(Screen.Home)
        go(Place.Settings)
    }

    /** The shelf [addons] were read from ([AddonShelf.id]); null until this profile's are read. */
    private var addonsOf by mutableStateOf<String?>(null)
    /** The addons can't be read, or not soon: Movies and Shows go on without them. */
    private var addonsLate by mutableStateOf(false)

    /** Addons read from `shelf`: in use at once, where that is still the profile's. */
    private fun takeAddons(shelf: String, read: List<Addon>) {
        if (addonShelf()?.id != shelf) return
        val changed = addonsOf != shelf || addons != read
        addonsOf = shelf
        if (!changed) return
        val had = !sourceless
        addons = read
        showPages.forget()
        followAddons()
        // A source was added for the title that had none: it is asked at once.
        val video = streamsFor
        if (!had && !sourceless && video != null && streams?.isEmpty() == true) {
            (stack.lastOrNull { it is Screen.Detail } as? Screen.Detail)?.let { loadStreams(it.type, video) }
        }
    }

    private fun goOnWithoutAddons() {
        if (addonsOf != null || addonsLate) return
        addonsLate = true
        followAddons()
    }

    /** Reads the profile's addons. Ones that can't be read now stay as they were. */
    private suspend fun readAddons() {
        val from = addonShelf() ?: return
        val read = withContext(Dispatchers.Default) { runCatching { from.read() } }
            .onFailure { android.util.Log.w("HarborTV", "addons not read: ${it.javaClass.simpleName}") }.getOrNull()
        if (addonShelf()?.id != from.id) return
        if (read != null) {
            addonDesk.took(from, read)
            val turn = ++addonsTurn
            val used = addonDesk.inUse(from, read)
            val parsed = withContext(Dispatchers.Default) { used.mapNotNull(Stremio::addonOf) }
            // A change made meanwhile, or another profile, has put its own list in use.
            if (turn == addonsTurn && addonShelf()?.id == from.id) takeAddons(from.id, parsed)
        } else {
            // Those on this device alone don't need the account to answer.
            if (addonsOf == null) addons = addonDesk.inUse(from, null).mapNotNull(Stremio::addonOf)
            goOnWithoutAddons()
        }
    }

    /** `list` is what the profile's shelf holds: used without what is switched off here, and with what is on this device alone. */
    private fun useAddons(from: AddonShelf, list: List<kotlinx.serialization.json.JsonObject>) {
        addonsTurn++
        takeAddons(from.id, addonDesk.inUse(from, list).mapNotNull(Stremio::addonOf))
    }
    private var addonsTurn = 0

    /** Another profile, or another login: the last one's addons and their rows are not this one's. */
    private fun forgetAddons() {
        addonsTurn++
        addons = emptyList()
        addonsOf = null
        addonsLate = false
        shelfRows.values.forEach { it.forget() }
        placeRows = emptyMap()
        placeNote = emptyMap()
        placeTrying = emptySet()
        showPages.forget()
        addonDesk.forget()
    }
    private var library: List<LibItem> = emptyList()
        set(value) { field = value; libraryTurn++ }
    /** Goes up as [library] is read anew, for who watches [accountHistory]; pages that only show it aren't drawn again for it. */
    private var libraryTurn by mutableIntStateOf(0)
    /** What the Stremio account has as watched or begun; nothing where this profile's watching is kept apart from it. */
    val accountHistory: List<LibItem>
        get() {
            libraryTurn
            if (privateWatching) return emptyList()
            val shelf = shelfFor(active)
            return library.filter { i -> i.state?.let { it.timeOffset > 0 || it.timesWatched > 0 || it.flaggedWatched > 0 || !it.watched.isNullOrEmpty() } == true && shelf?.owns(i._id) != false }
        }
    /** Whose library that is ([libraryOwner]); null until this profile's is read. */
    private var libraryOf: String? = null
    private var libraryMark: String? = null
    /** Changes made to the library here so far, and how many are on their way to where it is kept. */
    private var libraryChanges = 0
    private var libraryWrites = 0

    /** Whether [saved] is all there is: only then can a library be called empty. */
    enum class LibraryState { Reading, Read, Unread }
    var libraryState by mutableStateOf(LibraryState.Reading)
        private set

    private fun libraryOwner(): String = "${active?.syncId}|$activeKey"

    /**
     * Reads the profile's library: Stremio's, or without a login the one Loaf keeps. One that
     * can't be read stays as it was, and so does one changed here meanwhile, which is newer than
     * the answer. False when it couldn't be read.
     */
    private suspend fun readLibrary(): Boolean {
        val of = libraryOwner()
        val key = activeKey
        val me = active?.syncId
        val seen = libraryMark.takeIf { libraryOf == of }
        val asOf = libraryChanges
        val read = withContext(Dispatchers.Default) {
            runCatching {
                if (key != null) Stremio.library(key, seen)
                else if (vault.status() == VaultStatus.Locked) throw IllegalStateException("locked")
                else LibraryRead(me?.let { p -> vault.titles(p).map { it.item } }.orEmpty(), "")
            }
        }.onFailure { android.util.Log.w("HarborTV", "library not read: ${it.javaClass.simpleName}") }
        if (libraryOwner() != of) return true
        if (read.isFailure) {
            if (libraryOf != of) { forgetLibrary(); libraryState = LibraryState.Unread }
            return false
        }
        val fresh = read.getOrNull() ?: return true
        if (libraryOf == of && (libraryWrites > 0 || libraryChanges != asOf)) return true
        if (library != fresh.items) library = fresh.items
        libraryOf = of
        libraryMark = fresh.mark
        libraryState = LibraryState.Read
        if (key != null) { keepPlacesHere(); sendPlacesSoon() }
        return true
    }

    private fun forgetLibrary() {
        library = emptyList()
        libraryOf = null
        libraryMark = null
        libraryState = LibraryState.Reading
    }

    /** `change` to the library where it is kept: an answer from before it is through doesn't have it. On the main thread. */
    private suspend fun <T> changingLibrary(change: suspend () -> T): T {
        libraryChanges++
        libraryWrites++
        try { return change() } finally { libraryWrites--; libraryChanges++; libraryMark = null }
    }

    // Addons & sources, from Settings.

    /** Where the active profile's addons are: its Stremio account, or its Loaf account without one. */
    private fun addonShelf(): AddonShelf? =
        activeKey?.let { StremioShelf(it) } ?: active?.let { HarborShelf(vault, sourceOf(it)) }

    /** The active profile's addon collection, as Settings changes it; a change is in use at once. */
    val addonCollection = AddonCollection(viewModelScope, host.thisDevice, shelf = ::addonShelf, desk = { addonDesk }) { changed ->
        addonShelf()?.let { addonDesk.took(it, changed); useAddons(it, changed) }
        viewModelScope.launch { addonDesk.settle() }
    }

    /** The profile's addons as the phone's pages show them: in order, on or off, on this device alone. */
    val addonDesk: AddonDesk by lazy {
        AddonDesk(prefs, { active?.syncId }, ::addonShelf, { phoneSettings.showAdultAddons.value }, { url -> AddonManager.descriptor(url, withContext(Dispatchers.IO) { Parser.parseToJsonElement(Net.get(url, most = 5_000_000)) } as kotlinx.serialization.json.JsonObject) }) { shelf, account ->
            addonShelf()?.takeIf { it.id == shelf && account != null }?.let { useAddons(it, account.orEmpty()); addonCollection.took(shelf, account.orEmpty()) }
        }
    }

    /** The community's list of addons. */
    val addonDirectory by lazy { AddonDirectory(getApplication<Application>().getSharedPreferences("addon-directory", android.content.Context.MODE_PRIVATE)) }

    /** Which sources come first and which are left out: this TV's choice. */
    private fun sourceChoice(): SourceChoice = tvSettings.sources.choice()

    var meta by mutableStateOf<Meta?>(null)
    /** The open title's cast and More Like This, from TMDB; null until they arrive or without a key. */
    var extras by mutableStateOf<TitleExtras?>(null)
        private set
    internal class Page(val meta: Meta?, val extras: TitleExtras?)
    /** Each title page on the stack, by its id, so Back can put the one underneath back as it was. */
    internal val pages = HashMap<String, Page>()
    /** The histories [showStack] put away, whose pages are kept too. None on the TV, which has a single one. */
    private val aside = mutableListOf<List<Screen>>()
    /**
     * The details of the title with this id, when its page is the one open (or under the player).
     * By the page's id first: a title opened by a TMDB id is served by its IMDb one, so the two differ.
     */
    fun metaFor(id: String): Meta? = pages[id]?.meta ?: meta?.takeIf { it.id == id || it.imdb_id == id }

    /** On a title page, the More Like This card that was opened, so Back lands on it. */
    val relatedReturn = HashMap<String, String>()

    /** The TMDB key, as the profile takes it (macKey). */
    private fun tmdbKey(): String? = macKey("tmdbKey")
    init { Trailers.tmdbKey = { runCatching { tmdbKey() }.getOrNull() } }
    /** The open title's watched episodes ("season:episode"), and whether a film is watched. */
    var watchedEpisodes by mutableStateOf<Set<String>>(emptySet())
        private set
    var movieWatched by mutableStateOf(false)
        private set
    var streams by mutableStateOf<List<Stream>?>(null)
    var streamsFor by mutableStateOf<String?>(null)
    /** Whether addons are still asked for more of [streams]. */
    var streamsComing by mutableStateOf(false)
        private set
    private var streamsJob: kotlinx.coroutines.Job? = null

    /** Puts the list of sources away, and stops asking for more of it. */
    fun dropStreams() {
        streamsJob?.cancel()
        streams = null
        streamsFor = null
        streamsComing = false
    }

    init {
        if (screen == Screen.HarborLogin) host.publishContinue(emptyList())
        if (harbor.signedIn) refreshRoster()
        checkForUpdate()
        // The film that is on is seen out; anything else gives way to the sign-in at once.
        viewModelScope.launch {
            androidx.compose.runtime.snapshotFlow { harborEnded to (screen is Screen.Play) }.collect { (ended, playing) ->
                if (ended && !playing && harbor.signedIn && screen != Screen.HarborLogin) {
                    vault.closeOpened()
                    active = null
                    clearPlayNext()
                    stack.clear()
                    stack.add(Screen.HarborLogin)
                } else if (!ended && harbor.signedIn && screen == Screen.HarborLogin && !busy && !accountEdits.busy && leaving?.isActive != true) {
                    // The session turned out to be good after all.
                    stack.clear()
                    stack.add(Screen.Who)
                }
            }
        }
    }

    /** The TV's own home screen shows nothing of an account that isn't signed in. */
    private fun clearPlayNext() {
        continueReady = false
        host.publishContinue(emptyList())
    }

    private var startedOnce = false

    /**
     * Back in the app (the TV keeps it alive in the background): Home shows what the other
     * devices did meanwhile. The first start already loads it.
     */
    fun onForeground() {
        if (!startedOnce) { startedOnce = true; return }
        // A new day gives the watching back.
        if (screen == Screen.TimeUp && !timeUp()) active?.let { enter(it) }
        if (screen != Screen.Home) return
        viewModelScope.launch {
            if (harbor.signedIn) runCatching { pullAccount() }
            followLogin()
            loadHome()
        }
    }

    fun refreshRoster() {
        rosterLoading = true
        reading = viewModelScope.launch { readAccount() }
    }
    private var reading: kotlinx.coroutines.Job? = null
    /** When the account was last read whole (wall clock: a TV sleeps with the app open). */
    private var pulledAt: Long? = null

    /** The account as it was just read, or is being read; else it is read now. */
    private suspend fun pullUnlessFresh() {
        // Waited for and not asked again, also where nobody answered: that would be the same wait twice.
        reading?.takeIf { it.isActive }?.let { it.join(); return }
        val age = pulledAt?.let { System.currentTimeMillis() - it }
        if (age == null || age !in 0..FRESH_MS) pullAccount()
    }

    /** False when it couldn't be reached. */
    private suspend fun readAccount(): Boolean {
        rosterLoading = true
        return try {
            pullAccount()
            true
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            android.util.Log.w("HarborTV", "roster failed: ${e.forLog()}")
            false
        } finally {
            rosterLoading = false
        }
    }

    /** What the account hasn't got of this device's changes, and sending it by hand. */
    val accountSync by lazy {
        AccountSync(
            vault, waiting = { profilePins.waiting(profiles).size + waitingPlaces().size },
            send = { profilePins.send(profiles) and sendPlaces() }, pull = ::readAccount,
        )
    }

    /** Profiles, what other profiles may do, and a Loaf account made here (SettingsAccount.kt). */
    val accountEdits = AccountEdits(this, prefs)

    fun signInHarbor(username: String, password: String, answer: (GateAnswer) -> Unit = {}) {
        if (busy) return answer(GateAnswer.Ignored)
        if (username.isBlank() || password.isEmpty()) { error = tr("Enter your username and password."); return answer(GateAnswer.Refused(error.orEmpty())) }
        enterHarbor(answer) {
            val key = harbor.signIn(username.trim(), password)
            arrived()
            vault.rememberPasswordKey(key)
        }
    }

    /**
     * What a phone sent for a [SetupAsk]: a session it had made for this TV, with the vault key where it
     * has it, or the username and password typed on Loaf's page, which count as typed here.
     */
    fun setUpFromPhone(answer: Map<String, String>) {
        if (busy) return
        when (answer["kind"]) {
            "session" -> {
                fun part(k: String) = answer[k].orEmpty()
                // They go into requests' headers: nothing but the characters a token is made of.
                val whole = listOf("token", "refresh", "id").all { k -> part(k).let { it.isNotEmpty() && it.all { c -> c in '!'..'~' } } }
                if (!whole || part("username").isBlank()) { error = UNUSABLE; return }
                enterHarbor {
                    harbor.adopt(part("token"), part("refresh"), part("id"), part("username"))
                    arrived()
                    runCatching { VaultCrypto.fromBase64(part("vault")) }.getOrNull()?.takeIf { it.size == 32 }?.let(vault::offerKey)
                }
            }
            "password" -> signInHarbor(answer["username"].orEmpty(), answer["password"].orEmpty())
            else -> error = UNUSABLE
        }
    }

    /** Into the account `signIn` brings, up to Who's watching, or why not. */
    private fun enterHarbor(answer: (GateAnswer) -> Unit = {}, signIn: suspend () -> Unit) {
        busy = true
        error = null
        viewModelScope.launch {
            runCatching {
                finishLeaving()
                signIn()
                pullAccount()
            }
                .onSuccess { stack.clear(); stack.add(Screen.Who) }
                .onFailure { error = it.message ?: "Could not sign in to Loaf" }
                .let { answered ->
                    busy = false
                    val e = answered.exceptionOrNull()
                    answer(if (e == null) GateAnswer.SignedIn else GateAnswer.Refused(error.orEmpty(), (e as? HarborException)?.about))
                }
        }
    }

    /** True while this TV has something of its own to bring into the account that signs in. */
    val bringsAlong: Boolean get() = authKey != null && owner.current == null

    /** A sign-out still on its way must not end the session of whoever signs in next. */
    suspend fun finishLeaving() { leaving?.join() }
    private var leaving: kotlinx.coroutines.Job? = null

    /** Someone signed in: another account's profiles and login are put away first, this one's come back. */
    fun arrived() {
        val account = harbor.accountId ?: return
        pulledAt = null
        if (owner.arrive(account)) {
            forgetHomes()
            vault.forget()
            prefs.edit().remove("roster").apply()
            profiles = emptyList()
            active = null
        }
        authKey = prefs.getString(DeviceOwner.STREMIO, null)
        activeKey = authKey
    }

    /** What was chosen on this TV before it had an account becomes the main profile's. */
    private suspend fun giveChoices() {
        val main = primarySyncId ?: return
        owner.giveChoicesTo(main)
        trackers.giveDeviceSigninsTo(main)
        (profileSettings as? VaultProfileSettings)?.giveDeviceSettingsTo(main)
    }

    /** Profiles and the vault's sealed documents, from one pull. */
    private suspend fun pullAccount() {
        val account = harbor.accountId
        val docs = harbor.state()
        // Signed out, or someone else signed in, while it was on its way: none of it is theirs.
        if (harbor.accountId != account || leaving?.isActive == true) return
        profiles = withContext(Dispatchers.Default) { harbor.roster(docs) }
        // The profile that is on takes the changes too (a new daily limit).
        active = active?.let { a -> profiles.firstOrNull { it.syncId == a.syncId } ?: a }
        if (vault.ingest(docs)) homeRev++
        viewModelScope.launch { shareChanges() }
        // After a new password by recovery key: the vault opens with it on the next device too.
        runCatching { vault.settlePassword(docs) }.onFailure { android.util.Log.w("HarborTV", "vault not locked with the password: ${it.javaClass.simpleName}") }
        vaultStatus = vault.status()
        giveChoices()
        mergeSignins()
        mergePins()
        forgetProfiles(harbor.removed(docs))
        // Signed out from another device that was on the account first.
        if (runCatching { sessions.settle(docs) }.getOrDefault(false)) signOutHarbor(announce = false)
        else { pulledAt = System.currentTimeMillis(); accountSync.reached(); sendPlacesSoon(); dropOldLetterboxdSignIn(); viewModelScope.launch { addonDesk.settle() } }
    }

    private val oldSignIns = Mutex()

    /** The Letterboxd sign-in of earlier versions goes from the profile that is on, once the account was read. */
    private fun dropOldLetterboxdSignIn() {
        val me = active?.syncId ?: return
        if (pulledAt == null) return
        val among = profiles
        viewModelScope.launch {
            oldSignIns.withLock {
                Letterboxd(TrackerSignins(trackers)).dropOldSignIn(me, own = { profileSettings.read(me) }, seen = { settingsOf(me) }) {
                    saveSetting(profileSettings, tvSettings, me, mapOf("letterboxd" to it), among).also { ok -> if (ok) shareLater(me, setOf("letterboxd"), among) }
                }
            }
        }
    }

    /**
     * Out of Loaf, to its sign-in page. What this TV keeps for the account is hidden until the same
     * one signs in again; with `erase`, the account is gone and so is that.
     */
    fun signOutHarbor(announce: Boolean = true, erase: Boolean = false) {
        // The other devices' lists drop this TV; the token it needs goes right after.
        if (announce) {
            harbor.beginSignOut()
            leaving = GlobalScope.launch {
                kotlinx.coroutines.withTimeoutOrNull(3_000) { sessions.announceSignOut() }
                harbor.signOut()
            }
        } else harbor.signOut()
        vault.forget()
        pulledAt = null
        forgetHomes()
        accountSync.forget()
        vaultStatus = vault.status()
        owner.leave(erase)
        authKey = null
        activeKey = null
        clearPlayNext()
        profiles = emptyList()
        active = null
        error = null
        stack.clear()
        stack.add(Screen.HarborLogin)
    }

    /** A kid profile is on: only its own pages, with no way out of them but the parent PIN. */
    val kid: Boolean get() = active?.kid == true

    /** What the sidebar calls a place. */
    fun nameOf(p: Place): String = if (kid && p == Place.Home) "Kids" else p.label

    /** The kid profile a parent PIN keeps this TV on: the one that is on, or was last. */
    fun heldBy(): TvProfile? {
        val on = active ?: prefs.getString(DeviceOwner.LAST_PROFILE, null)?.let { id -> profiles.firstOrNull { it.syncId == id } }
        return on?.takeIf { profilePins.parentHash(it) != null }
    }

    /** Picks a profile. Leaving a held kid profile asks for the parent PIN; then the profile's own, if it has one. */
    fun choose(p: TvProfile) {
        val held = heldBy()
        if (held != null && needsParentPin(held, p, profilePins.parentHash(held))) push(Screen.Pin(held, PinAsk.Parent { open(p) }))
        else open(p)
    }

    private fun open(p: TvProfile) {
        if (pins.has(p.syncId)) push(Screen.Pin(p, PinAsk.Own { enter(p) })) else enter(p)
    }

    /** The parent PIN, typed at the end of the day's watching, gives this day back. */
    fun askToKeepWatching(held: TvProfile) = push(Screen.Pin(held, PinAsk.Parent {
        saveCurfew(held.syncId, curfewOf(held.syncId).copy(unlocked = true))
        enter(active ?: held)
    }))

    /** Whether `pin` is the one `s` asks for. Counted: too many wrong ones have to wait. */
    fun pinRight(s: Screen.Pin, pin: String): Boolean {
        val id = s.profile.syncId
        val parent = s.ask is PinAsk.Parent
        return pinGuard.guard(id, parent) { if (parent) profilePins.parentHash(s.profile) == pinHash(pin) else pins.check(id, pin) }
            .also { if (it) sendPins() }
    }

    fun setPin(p: TvProfile, pin: String) { pins.set(p.syncId, pin); sendPins() }

    /** Takes a profile's PIN off, once it has been typed. */
    fun removePin(p: TvProfile) = push(Screen.Pin(p, PinAsk.Own { pins.clear(p.syncId); sendPins() }))

    /**
     * Takes the PIN `s` asks for off, on every device, for whoever knows the Loaf password.
     * Null once it is off, otherwise why it isn't.
     */
    suspend fun forgetPin(s: Screen.Pin, password: String): String? {
        val id = s.profile.syncId
        val parent = s.ask is PinAsk.Parent
        try {
            vault.rememberPasswordKey(harbor.signIn(harbor.username.orEmpty(), password))
            // A parent PIN that also opens the profile is one PIN to them, so both go.
            val both = s.profile.kid && pins.same(id, profilePins.parentHash(s.profile))
            if (parent || both) { if (!vault.clearParentPin(id)) return "The PIN couldn't be taken off here. Take it off on your computer." }
            if (!parent || both) { pins.clear(id); sendPins() }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            return e.message ?: tr("Something went wrong. Try again.")
        }
        pinGuard.forget(id, parent)
        return null
    }

    /** Does `then` once the profile's PIN, or the parent PIN holding it, is typed; at once for a profile with neither. */
    fun withPin(p: TvProfile, then: () -> Unit) = when {
        pins.has(p.syncId) -> push(Screen.Pin(p, PinAsk.Own(then)))
        profilePins.parentHash(p) != null -> push(Screen.Pin(p, PinAsk.Parent(then)))
        else -> then()
    }

    /** Told of profiles that were removed, for what an app keeps of them itself. */
    var forgotten: (Set<String>) -> Unit = {}

    /** Removed profiles leave nothing on this TV: PINs, tries, the day's watching, sign-ins, choices, searches. */
    fun forgetProfiles(ids: Set<String>) {
        if (ids.isEmpty()) return
        trackers.forget(ids)
        pictures.forget(ids)
        homes?.let { h -> viewModelScope.launch(Dispatchers.IO) { h.forget(ids) } }
        forgotten(ids)
        val keys = prefs.all.keys.filter { keptFor(it, ids) }
        if (keys.isEmpty()) return
        val e = prefs.edit()
        keys.forEach { e.remove(it) }
        e.apply()
        pins.changed()
    }

    /** After a pull: a PIN changed on another device counts here, one changed here goes to the account. */
    private fun mergePins() {
        profilePins.take(profiles)
        sendPins()
    }

    /** What doesn't get through now goes with the next pull. */
    private fun sendPins() = viewModelScope.launch {
        if (!harbor.signedIn) return@launch
        profilePins.send(profiles)
    }

    private fun today() = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
    private fun curfewOf(id: String) = CurfewRecord.read(prefs.getString("curfew.$id", null), today())
    private fun saveCurfew(id: String, r: CurfewRecord) = prefs.edit().putString("curfew.$id", r.write(prefs.getString("curfew.$id", null))).apply()

    fun timeUp(p: TvProfile? = active): Boolean = p != null && p.kid && curfewReached(p.curfewMinutes, curfewOf(p.syncId))

    /** Each second the player is on screen counts toward a kid's day; at the limit playback closes. */
    fun watchedASecond() {
        val p = active?.takeIf { it.kid && it.curfewMinutes != null } ?: return
        val r = curfewOf(p.syncId)
        if (r.unlocked) return
        saveCurfew(p.syncId, r.copy(seconds = r.seconds + 1))
        if (!timeUp(p)) return
        menu = null
        resuming = null
        fallbackNotice = null
        dropStreams()
        stack.clear()
        stack.add(Screen.TimeUp)
    }

    fun enter(p: TvProfile) {
        if (active?.syncId != p.syncId) { unlockedFor = null; vault.closeOpened() }
        active = p
        dropOldLetterboxdSignIn()
        prefs.edit().putString(DeviceOwner.LAST_PROFILE, p.syncId).apply()
        continueReady = false
        kidHero = emptyList()
        homeHero = null
        // The TV's home screen would offer the last grown-up's titles to a child.
        if (p.kid) host.publishContinue(emptyList())
        val own = vault.stremioKey(sourceOf(p))
        activeKey = own ?: authKey
        vaultLogin = own != null
        // A Stremio login made on this TV before its Loaf account: the primary's login takes
        // it, sealed, as signIn seals one made after, so the profile's other devices get it too.
        if (own == null && authKey != null && harbor.signedIn && sourceOf(p) == primaryLogin && vault.status() == VaultStatus.Ready) adoptTvLogin(p)
        continueWatching = emptyList()
        followed = emptyList()
        newEpisodes = emptyList()
        newEpisodesFound = emptyList()
        comingSoon = emptyList()
        rows = emptyList()
        saved = emptyList()
        if (libraryOf != libraryOwner()) forgetLibrary()
        homeShort = false
        homeKept = null
        place = Place.Home
        returnTo.clear()
        scrollOf.clear()
        // Movies and Shows carry the profile's addons' rows: fetched again for this one.
        forgetAddons()
        pickedGenre = emptyMap()
        search.reset()
        aside.clear()
        stack.clear()
        stack.add(if (timeUp(p)) Screen.TimeUp else Screen.Home)
        takeLink()
        viewModelScope.launch { showKeptHome(p) }
        // The vault from launch can be hours old: what this profile watched elsewhere since
        // is only in a fresh pull. The Stremio key is read before it, so a failed pull costs nothing.
        viewModelScope.launch {
            if (harbor.signedIn) runCatching { pullUnlessFresh() }
            if (active?.syncId == p.syncId) {
                followLogin()
                loadHome()
            }
        }
    }

    private val homes: HomeStore? by lazy { host.homeFolder(app)?.let(::HomeStore) }
    /** The Home on screen is the one kept from last time ([HomeStore]), until the new one is read. */
    private var homeKept by mutableStateOf<KeptHome?>(null)

    private suspend fun showKeptHome(p: TvProfile) {
        val store = homes ?: return
        val key = activeKey
        val kept = withContext(Dispatchers.IO) { store.read(p.syncId) } ?: return
        // Another profile or login by now, or the new one was quicker.
        val now = active?.takeIf { it.syncId == p.syncId } ?: return
        if (activeKey != key || !kept.fits(now, key) || continueReady || rows.isNotEmpty()) return
        homeKept = kept
        continueWatching = kept.going
        newEpisodes = kept.fresh
        comingSoon = kept.soon.filter { it.released > System.currentTimeMillis() }
        kidHero = kept.hero
        rows = kept.rows
    }

    /** The account says otherwise than when it was kept (another login, a child's age): none of it is shown on. */
    private fun dropKeptHome() {
        val p = active ?: return
        if (homeKept?.fits(p, activeKey) != false) return
        homeKept = null
        continueWatching = emptyList()
        newEpisodes = emptyList()
        comingSoon = emptyList()
        kidHero = emptyList()
        homeHero = null
        rows = emptyList()
    }

    /** Home is kept for the next time once it is whole, and again as it changes. */
    private fun keepHome() = viewModelScope.launch {
        val store = homes ?: return@launch
        androidx.compose.runtime.snapshotFlow {
            val p = active
            if (p == null || !continueReady || homeShort || homeKept != null || rows.isEmpty()) null
            else p.syncId to KeptHome.of(p, activeKey, continueWatching, rows, kidHero, newEpisodes, comingSoon)
        }.collectLatest { home ->
            if (home == null) return@collectLatest
            kotlinx.coroutines.delay(KEEP_REST_MS)
            withContext(Dispatchers.IO) { store.write(home.first, home.second) }
        }
    }

    private fun forgetHomes() { homes?.let { h -> viewModelScope.launch(Dispatchers.IO) { h.clear() } } }

    /** After a pull: the login another device signed in to since this profile was opened, or signed out of. */
    private fun followLogin() {
        val p = active ?: return
        val now = vault.stremioKey(sourceOf(p))
        if (now != null) {
            activeKey = now
            vaultLogin = true
        } else if (vaultLogin && vault.status() == VaultStatus.Ready) {
            activeKey = authKey
            vaultLogin = false
        }
    }

    private fun adoptTvLogin(p: TvProfile) {
        val key = authKey ?: return
        val into = sourceOf(p)
        viewModelScope.launch {
            val user = Stremio.user(key) ?: return@launch
            // Signed out while Stremio was asked.
            if (authKey != key) return@launch
            val sealed = runCatching { vault.adoptStremio(into, key, user) }.getOrDefault(false)
            if (sealed && active?.syncId == p.syncId) vaultLogin = true
        }
    }

    /** The profile whose Stremio login `p` uses: its own, or the one it shares. */
    private fun sourceOf(p: TvProfile): String = loginHolder(profiles, p.syncId)

    /** The profile holding the login the primary uses: what "use the primary's" links to. */
    private val primaryLogin get() = profiles.firstOrNull { it.isPrimary }?.let(::sourceOf)

    fun cancelVaultLink() {
        viewModelScope.launch { runCatching { vault.cancelLink() } }
    }

    /** The vault came open (code or recovery key): pull again so the profiles' sealed documents can be read. */
    fun vaultUnlocked() {
        vaultStatus = vault.status()
        refreshRoster()
    }

    fun switchProfile() {
        stack.clear()
        vault.closeOpened()
        stack.add(Screen.Who)
    }

    fun push(s: Screen) { stack.add(s) }
    /** When the remote was last pressed, anywhere in the app (set by the activity). */
    var lastPressAt = android.os.SystemClock.uptimeMillis()
    private var autoRun = 0
    private var autoRunAt = 0L

    /**
     * An episode has ended and the next would start by itself. After the third in a row with no
     * press of the remote since, false: the player asks whether anyone is still watching first,
     * as Netflix does, so a show left on doesn't play on all night.
     */
    fun mayPlayOn(): Boolean {
        if (lastPressAt > autoRunAt) autoRun = 0
        autoRun++
        autoRunAt = android.os.SystemClock.uptimeMillis()
        return autoRun < STILL_WATCHING_AFTER
    }

    fun back(): Boolean {
        if (stack.size <= 1) return false
        if (stack.last() is Screen.Link) cancelLink()
        if (stack.last() == Screen.Login) ownLoginFor = null
        val left = stack.removeAt(stack.lastIndex)
        fallbackNotice = null
        resuming = null
        // Out of a film that played: back to its page, not to the list it was chosen from. A source
        // that never showed a picture leaves the list up, to choose another.
        if (left is Screen.Play && left.url == shownUrl) dropStreams()
        // Left before its list of sources came up: nothing of it follows to the next page.
        if (left is Screen.Detail) dropStreams()
        // A title opened from another's More Like This: going back shows the first one's page again.
        (stack.last() as? Screen.Detail)?.let { d ->
            val kept = pages[d.id]
            if (kept != null && meta?.id != kept.meta?.id) putBack(kept)
        }
        return true
    }

    private fun putBack(kept: Page) {
        meta = kept.meta
        extras = kept.extras
        dropStreams()
        refreshWatched()
        refreshInLibrary()
    }

    /**
     * Puts another history in use, for an app whose tabs each keep their own: the caller holds on to
     * the one that was in [stack] and hands it back as it was. The title page on it is as it was left;
     * one that hadn't finished loading is loaded now.
     */
    fun showStack(screens: List<Screen>) {
        require(screens.isNotEmpty()) { "a history needs a screen" }
        val left = stack.toList()
        if (left == screens) return
        opening?.cancel()
        streamsJob?.cancel()
        resuming = null
        fallbackNotice = null
        aside.remove(screens)
        aside.add(left)
        stack.clear()
        stack.addAll(screens)
        titleTrouble = null
        val d = stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
        val kept = d?.let { pages[it.id] }
        putBack(kept ?: Page(null, null))
        // What was still on its way when the page was left found another history in use, and was dropped.
        if (d != null && d == stack.last() && kept?.extras == null) loadDetail(d)
    }

    fun signIn(email: String, password: String) {
        if (busy) return
        busy = true
        error = null
        viewModelScope.launch {
            runCatching { Stremio.login(email.trim(), password) }
                .onSuccess { login ->
                    val p = active
                    val forOwn = ownLoginFor?.takeIf { p?.syncId == it }
                    // A Loaf profile's sign-in is the profile's: sealed into its vault, where
                    // its Mac finds it too. The TV's own key is for a TV without Loaf.
                    val into = forOwn ?: p?.let(::sourceOf)
                    val sealed = into != null && harbor.signedIn && login.user != null &&
                        runCatching { vault.writeStremio(into, login.authKey, login.user) }.getOrDefault(false)
                    if (forOwn != null && !sealed) {
                        error = "Couldn't keep the sign-in with this profile. Check your connection, and that ${host.thisDevice} is unlocked in Settings › Connections & keys."
                        return@onSuccess
                    }
                    ownLoginFor = null
                    val kept = activeKey == null
                    if (forOwn != null && p != null) {
                        // Signed in: now the profile stops using the primary's login.
                        applyShare(p, null)
                        if (kept && vaultLogin) loginPassedOn(forOwn, login.authKey, overNewer = false)
                        return@onSuccess
                    }
                    activeKey = login.authKey
                    vaultLogin = sealed
                    if (!sealed) {
                        authKey = login.authKey
                        prefs.edit().putString("authKey", login.authKey).apply()
                    }
                    stack.clear()
                    stack.add(Screen.Home)
                    loadHome()
                    if (kept && into != null) loginPassedOn(into, login.authKey, overNewer = false)
                }
                .onFailure { error = stremioProblem(it) }
            busy = false
        }
    }

    /** Out of the Stremio login made on this device; the profile goes on with what Loaf keeps for it. */
    fun signOut() {
        authKey = null
        activeKey = null
        prefs.edit().remove("authKey").apply()
        active?.let(::enter) ?: switchProfile()
    }

    private fun checkForUpdate() {
        val releases = host.releases ?: return
        viewModelScope.launch {
            // After the opening and the first screen have settled; the card is not worth a dropped frame.
            kotlinx.coroutines.delay(5_000)
            runCatching { Updates.latest(releases, version) }
                .onSuccess { r -> if (r != null && prefs.getString("updateLater", null) != r.version) update = r }
                .onFailure { android.util.Log.w("HarborTV", "update check failed: ${it.forLog()}") }
        }
    }

    /** Settings › This TV is looking for a newer version. */
    var updateChecking by mutableStateOf(false)
        private set
    /** Settings › This TV has looked, and this is the newest. */
    var updateChecked by mutableStateOf(false)
        private set

    /** Looks now, from Settings: a version put off with Later is offered again here. */
    fun checkUpdateNow() {
        val releases = host.releases ?: return
        if (updateChecking) return
        // A failed look is over once another starts; otherwise its notice would outlive a check that worked.
        if (updateStatus is UpdateStatus.Failed) updateStatus = UpdateStatus.Idle
        updateChecking = true
        viewModelScope.launch {
            runCatching { Updates.latest(releases, version) }
                .onSuccess { r -> update = r; updateChecked = r == null }
                .onFailure { updateStatus = UpdateStatus.Failed("Couldn't reach the update server. Check the connection, then try again.") }
            updateChecking = false
        }
    }

    /** True while the card fades out, before the release is cleared and Home's row closes up. */
    var updateLeaving by mutableStateOf(false)

    /** Hides this version's card; a newer release shows it again. */
    fun updateLater() {
        val r = update ?: return
        prefs.edit().putString("updateLater", r.version).apply()
        updateLeaving = true
        viewModelScope.launch {
            kotlinx.coroutines.delay(300)
            update = null
            updateLeaving = false
        }
    }

    /** The update's button, on its card and in Settings: starts it, starts it again, or does what is left on this TV. */
    fun updatePressed() {
        val r = update ?: return
        if ((updateStatus as? UpdateStatus.Failed)?.byHand == true) {
            updateStatus = byHandAddress(host, Updates.openInBrowser(getApplication(), r))
            return
        }
        startUpdate()
    }

    /** The page that allows installs was opened, or this TV has none: from then on the update goes ahead. */
    private var installAsked = false

    /** Back in Loaf. From that page, the update carries on if it was allowed there. */
    fun backFromInstallPage() {
        if (updateStatus !is UpdateStatus.NeedsPermission) return
        if (Updates.canInstall(getApplication())) startUpdate()
        else updateStatus = UpdateStatus.NeedsPermission(refused = true)
    }

    private fun startUpdate() {
        val r = update ?: return
        val releases = host.releases ?: return
        val app = getApplication<Application>()
        if (updateStatus is UpdateStatus.Downloading || updateStatus is UpdateStatus.Installing) return
        if (!Updates.canInstall(app) && !installAsked) {
            installAsked = true
            if (Updates.askInstallPermission(app)) { updateStatus = UpdateStatus.NeedsPermission(); return }
        }
        if (!listening) {
            listening = true
            androidx.core.content.ContextCompat.registerReceiver(
                app, installStatus, android.content.IntentFilter(releases.installAction), androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED,
            )
        }
        updateStatus = UpdateStatus.Downloading(0, r.apkBytes)
        viewModelScope.launch {
            val apk = runCatching {
                Updates.download(app, releases, r) { done, total ->
                    viewModelScope.launch { updateStatus = UpdateStatus.Downloading(done, total) }
                }
            }.getOrElse {
                updateStatus = UpdateStatus.Failed("The update didn't download. Check the connection, then try again.")
                return@launch
            }
            updateStatus = UpdateStatus.Installing
            runCatching { withContext(Dispatchers.IO) { Updates.install(app, releases, apk) } }.onFailure {
                android.util.Log.w("HarborTV", "install didn't start: ${it.forLog()}")
                updateStatus = afterInstall(host, android.content.pm.PackageInstaller.STATUS_FAILURE, Updates.canInstall(app), "Android couldn't start the install. Try again.")
            }
        }
    }

    private var listening = false

    /** Android's answer after an install attempt. Success replaces this app, so it never lands here. */
    private val installStatus = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: android.content.Intent) {
            when (val status = intent.getIntExtra(android.content.pm.PackageInstaller.EXTRA_STATUS, Int.MIN_VALUE)) {
                // Android's own confirmation screen.
                android.content.pm.PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    @Suppress("DEPRECATION")
                    val confirm = intent.getParcelableExtra<android.content.Intent>(android.content.Intent.EXTRA_INTENT)
                    if (confirm == null || !Updates.opens(context, confirm)) updateStatus = byHand(host)
                }
                android.content.pm.PackageInstaller.STATUS_SUCCESS -> Unit
                else -> updateStatus = afterInstall(
                    host, status, Updates.canInstall(context), intent.getStringExtra(android.content.pm.PackageInstaller.EXTRA_STATUS_MESSAGE),
                )
            }
        }
    }

    override fun onCleared() {
        if (listening) runCatching { getApplication<Application>().unregisterReceiver(installStatus) }
    }

    /** Something Home shows couldn't be read, and is asked for again at the next look ([lookAgain]). */
    var homeShort by mutableStateOf(false)
        private set
    private var looks = 0
    private var looking: kotlinx.coroutines.Job? = null
    private var homeLoading: kotlinx.coroutines.Job? = null
    /** A change that waits for the focus to leave its card. */
    private var homeOwes = false

    /**
     * Every half minute while the app is in front (MainActivity): with a page of the sidebar on
     * screen, what another device changed since is shown, as on the Mac. The library is asked after
     * every third time and the Loaf account every ninth; nothing is drawn when neither changed.
     */
    fun lookAgain() {
        if (screen != Screen.Home || introShowing || menu != null || looking?.isActive == true || homeLoading?.isActive == true) return
        looks++
        if (homeShort) { loadHome(); return }
        if (!homeOwes && looks % LIBRARY_LOOKS != 0) return
        looking = viewModelScope.launch {
            val of = libraryOwner()
            val before = library
            val rev = homeRev
            // Not under a choice being made in Settings, nor while something is on its way there.
            if (looks % ACCOUNT_LOOKS == 0 && harbor.signedIn && place != Place.Settings && continueHeld.isEmpty() && !vaultWrites.isLocked) {
                runCatching { pullAccount() }
                followLogin()
                if (libraryOwner() != of) return@launch loadHome()
            }
            readLibrary()
            if (libraryOwner() != of || screen != Screen.Home) return@launch
            if (library !== before || homeRev != rev || homeOwes) showLibrary()
        }
    }

    /** Home and My Library as the library is now, but for a card that would go from under the focus. */
    private suspend fun showLibrary() {
        homeOwes = false
        val focused = returnTo[place]?.substringAfter('/')
        if (!kid) {
            val next = savedTitles()
            if (wouldLose(focused, saved.map { it.id }, next.map { it.id })) homeOwes = true
            else if (next != saved) {
                saved = next
                refreshInLibrary()
                rows = homeRows(rows.firstOrNull { it.title.startsWith(BECAUSE) }, saved, null, null, rows)
            }
        }
        showContinue(focused)
    }

    fun loadHome() {
        val key = activeKey
        if (key == null && active == null) return
        dropKeptHome()
        catchUpPlaces()
        // The profile was signed in to another Stremio account, here or on another device.
        if (addonsOf != null && addonsOf != addonShelf()?.id) { forgetAddons(); load(place) }
        if (kid) return loadKidHome()
        homeLoading = viewModelScope.launch {
            // Parsed off the main thread: these land while the opening is still moving.
            if (key != null) withContext(Dispatchers.Default) { carryIntoStremio(key) }
            val of = libraryOwner()
            val lib = async { readLibrary() }
            val add = launch { readAddons() }
            val films = async(Dispatchers.Default) { runCatching { Stremio.titles("movie", "top") }.getOrNull() }
            val shows = async(Dispatchers.Default) { runCatching { Stremio.titles("series", "top") }.getOrNull() }
            val read = lib.await()
            add.join()
            // Another profile or login by now: that one has a load of its own.
            if (libraryOwner() != of) return@launch
            refreshWatched()
            android.util.Log.i("HarborTV", "library ${library.size} items, ${library.count { it.removed }} removed")
            // Without a library to go by, what was kept of last time says more than an empty Home.
            val blind = homeKept != null && !read && libraryOf != of
            if (!blind) {
                showContinue(underRemote())
                refreshSaved()
            }
            android.util.Log.i("HarborTV", "continue watching ${continueWatching.size}")
            episodesTurn++
            val popular = films.await() to shows.await()
            if (libraryOwner() != of) return@launch
            rows = homeRows(rows.firstOrNull { it.title.startsWith(BECAUSE) }, if (blind) rows.firstOrNull { it.title == YOUR_LIBRARY }?.items.orEmpty() else saved, popular.first, popular.second, rows)
            if (!blind) homeKept = null
            if (popular.first != null || popular.second != null) {
                val featured = withContext(Dispatchers.Default) { Browsing.of(null, tmdbKey()).heroWatchable(popularSlides(popular.first.orEmpty(), popular.second.orEmpty())) }
                if (libraryOwner() != of) return@launch
                homeHero = featured
            }
            homeShort = !read || popular.first == null || popular.second == null
            // Two loads can overlap (right after a sign-in): one such row, never two of a name.
            val because = becauseYouWatched(shelfFor(active), rows.firstOrNull { it.title.startsWith(BECAUSE) })
            if (libraryOwner() == of) rows = listOfNotNull(because) + rows.filterNot { it.title.startsWith(BECAUSE) }
        }
    }

    /** The card with the focus, where it can be one of the Home kept from last time: that one isn't taken from under it. */
    private fun underRemote(): String? = if (homeKept == null) null else returnTo[Place.Home]?.substringAfter('/')

    /** Home's big picture: popular films and series in turn, those that can be watched at home. Null until asked. */
    var homeHero by mutableStateOf<List<Meta>?>(null)
        private set

    /** The Kids hero's titles: the Mac's own kids lists, never the grown-ups' popular ones. */
    var kidHero by mutableStateOf<List<Meta>>(emptyList())
        private set

    /**
     * The Mac's Kids page: TMDB's PG-and-family lists when there is a key, else Cinemeta's
     * family and funny-cartoon films, under what the child left part-way. No library or
     * recommendations rows.
     */
    private fun loadKidHome() {
        val owner = active?.syncId
        homeLoading = viewModelScope.launch {
            val lib = async { readLibrary() }
            val add = launch { readAddons() }
            val shelves = async(Dispatchers.Default) { kidPages(tmdbKey()) }
            val read = lib.await()
            add.join()
            if (active?.syncId != owner) return@launch
            refreshWatched()
            // The child's own: a profile sharing a login keeps its watching to itself.
            val blind = homeKept != null && !read && libraryOf != libraryOwner()
            if (!blind) showContinue(underRemote())
            val (hero, found) = shelves.await()
            if (active?.syncId != owner) return@launch
            homeShort = !read || found.isEmpty()
            if (found.isEmpty() && homeKept != null) return@launch
            kidHero = hero
            rows = found
            if (!blind) homeKept = null
        }
    }

    private suspend fun kidPages(key: String?): Pair<List<Meta>, List<Row>> = coroutineScope {
        val day = today()
        if (key != null) {
            val pool = kidHeroLists(active?.age).map { q -> async { runCatching { Tmdb.list(key, "discover/movie", "movie", q) { kidSafeTmdb(it, day) } }.getOrNull().orEmpty() } }
                .awaitAll().flatten().distinctBy { it.id }.filter { it.background != null }
            // Ten of them, a different ten each day.
            val from = java.util.Calendar.getInstance().get(java.util.Calendar.DAY_OF_YEAR) * 10
            val hero = if (pool.size <= 10) pool else List(10) { pool[(from + it) % pool.size] }
            val rows = kidRows(active?.age).map { r -> async { Row(r.title, runCatching { Tmdb.list(key, "discover/${r.kind}", r.kind, r.query) { kidSafeTmdb(it, day) } }.getOrNull().orEmpty()) } }
                .awaitAll()
            hero to kidShelves(rows, hero.map { it.id }.toSet())
        } else {
            val year = day.take(4).toInt()
            val (animation, family) = listOf("Animation", "Family").map { genre ->
                async { kidCinemeta(runCatching { Stremio.titles("movie", Stremio.catalogPath("top", genre)) }.getOrDefault(emptyList()), year) }
            }.awaitAll()
            // Nothing here says what a title is rated, so the big picture keeps to ones people know.
            val hero = animation.filter { it.background != null && (it.imdbRating?.toFloatOrNull() ?: 0f) >= 6f }.take(5)
            hero to kidShelves(listOf(Row("Animated Movies", animation), Row("Family Movies", family)), hero.map { it.id }.toSet())
        }
    }

    /**
     * "Because you watched …": titles like the one the profile watched last, as Netflix adds a
     * row after a title is watched. TMDB's recommendations when the owner gave their Mac a key;
     * else Cinemeta's best of that title's first genre. Titles already in the library are left out.
     * The row Home `had` stays while it is still for that title, and when no other can be read.
     */
    private suspend fun becauseYouWatched(shelf: Shelf?, had: Row?): Row? = withContext(Dispatchers.Default) {
        val seed = lastWatched(shelf) ?: return@withContext null
        val have = library.filter { !it.removed }.map { it._id }.toSet() + saved.map { it.id } + seed._id
        if (had?.title == "$BECAUSE${seed.name}") {
            return@withContext had.items.filter { it.id !in have && it.imdb_id !in have }.let { if (it.size == had.items.size) had else had.copy(items = it) }.takeIf { it.items.size >= 4 }
        }
        val type = if (seed.type == "movie") "movie" else "series"
        val key = tmdbKey()
        val like = key?.let { runCatching { Tmdb.extras(it, Meta(id = seed._id, type = type, name = seed.name)) }.getOrNull()?.related }
            ?.takeIf { it.size >= 4 }
            ?: runCatching {
                val genre = Stremio.meta(emptyList(), type, seed._id, seed.name).genres.firstOrNull() ?: return@runCatching emptyList()
                Stremio.titles(type, Stremio.catalogPath("top", genre))
            }.getOrElse { return@withContext had }
        val items = like.filter { it.id !in have && it.imdb_id !in have }.take(20)
        android.util.Log.i("HarborTV", "because you watched: ${items.size} titles (${if (key != null) "tmdb" else "cinemeta"})")
        Row("$BECAUSE${seed.name}", items).takeIf { items.size >= 4 }
    }

    /** The title this profile played last: its own Continue Watching, or the cloud items it owns. */
    private fun lastWatched(shelf: Shelf?): LibItem? {
        val played = if (shelf?.privateWatching == true) emptyList() else library.filter { item ->
            val st = item.state ?: return@filter false
            shelf?.owns(item._id) != false && item._id.startsWith("tt") &&
                (st.timeOffset > 0 || st.timesWatched > 0 || st.flaggedWatched > 0 || !st.watched.isNullOrEmpty())
        }
        return (continueWatching.filter { it._id.startsWith("tt") } + played)
            .maxByOrNull { NewEpisodes.lastWatchedMs(it) ?: 0L }
    }

    private fun savedTitles(): List<Meta> {
        val shelf = shelfFor(active)
        return library.filter { !it.removed && !it.temp && shelf?.owns(it._id) != false }.sortedByDescending { it._mtime }
            .map { Meta(id = it._id, type = it.type, name = it.name, poster = it.poster) }
    }

    /** Adds titles to a profile's watchlist, one after another; how many it didn't have. One that can't be saved doesn't stop the rest. */
    suspend fun addToWatchlist(by: TvProfile, all: List<Meta>, step: (done: Int) -> Unit): Int {
        val settings = settingsOf(by.syncId)
        val list = ProfileWatchlist(vault, profiles, by, librariesSeparate(settings), pointsOf(settings))
        var added = 0
        var failed: Exception? = null
        changingLibrary {
            val there = list.saved().flatMapTo(HashSet()) { it.ids }
            all.forEachIndexed { i, m ->
                if (m.id !in there && m.imdb_id !in there) try {
                    list.set(m, true)
                    added++
                } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { failed = e }
                step(i + 1)
            }
        }
        if (active?.syncId == by.syncId) { readLibrary(); refreshSaved() }
        if (added == 0) failed?.let { throw it }
        return added
    }

    private fun refreshSaved() {
        saved = savedTitles()
        refreshInLibrary()
    }

    /** Whether the open title is in this profile's library: the Mac's Watchlist button. */
    var inLibrary by mutableStateOf(false)
        private set

    private fun refreshInLibrary() {
        val d = stack.lastOrNull { it is Screen.Detail } as? Screen.Detail
        val ids = listOfNotNull(d?.id, meta?.id, meta?.imdb_id).toSet()
        inLibrary = ids.isNotEmpty() && saved.any { it.id in ids }
    }

    /**
     * Adds the open title to the library or takes it out, as the Mac's Watchlist button does
     * (watchlist.ts, profile-library.ts). A profile sharing a Stremio login records the change
     * as its own in the vault; taking a title out leaves the shared cloud copy while another
     * profile on the login still has it.
     */
    fun toggleLibrary() { meta?.let { setLibrary(it, !inLibrary) } }

    /** Whether a title is in this profile's library (the hold menu's Watchlist line). */
    fun inWatchlist(id: String): Boolean = saved.any { it.id == id }

    /** [toggleLibrary] for any title, such as a card's from the hold menu. */
    fun setLibrary(m: Meta, on: Boolean) {
        val key = activeKey
        val forms = listOfNotNull(m.id, m.imdb_id).distinct()
        val writeId = m.imdb_id?.takeIf { it.startsWith("tt") } ?: m.id
        // Shown at once; the cloud and the vault follow.
        saved = if (on) listOf(Meta(id = writeId, type = m.type, name = m.name, poster = m.poster)) + saved.filter { it.id !in forms }
        else saved.filter { it.id !in forms }
        refreshInLibrary()
        val profile = active
        if (key == null) {
            profile ?: return
            viewModelScope.launch {
                val sealed = changingLibrary { runCatching { vault.recordTitle(profile.syncId, m, forms, on) }.getOrDefault(false) }
                if (!sealed) android.util.Log.w("HarborTV", "watchlist change not sealed")
                // As the account holds it now: a change that didn't get there shows as not made.
                if (active?.syncId == profile.syncId && activeKey == null) {
                    readLibrary()
                    refreshSaved()
                }
            }
            return
        }
        val shared = shelfFor(profile)?.separate == true
        viewModelScope.launch {
            runCatching { changingLibrary {
                var keepCloud = false
                if (shared && profile != null) {
                    val t = System.currentTimeMillis()
                    val group = profiles.filter { sourceOf(it) == sourceOf(profile) }
                    val holder = sourceOf(profile)
                    val records = group.associate { it.syncId to vault.owners(it.syncId) }
                    fun record(syncId: String) = forms.firstNotNullOfOrNull { records[syncId]?.get(it) }
                    // An untagged title already in the cloud is the login holder's: pinned to them
                    // first, so this profile adding it doesn't take it from their library.
                    val inCloud = library.any { it._id in forms && !it.removed }
                    if (on && inCloud && holder != profile.syncId && record(holder) == null &&
                        group.none { it.syncId != holder && record(it.syncId)?.on == true }
                    ) vault.recordOwnership(holder, forms, true, t - 1)
                    // A title the cloud didn't hold is this profile's alone: without a record of
                    // that, taking it out again would leave it to the holder (untagged = theirs).
                    if (on && !inCloud && holder != profile.syncId && record(holder) == null)
                        vault.recordOwnership(holder, forms, false, t - 1)
                    // Whether another profile on the login still has it (libraryHeldByOthers).
                    keepCloud = !on && group.filter { it.syncId != profile.syncId }.any { other ->
                        record(other.syncId)?.on ?: (other.syncId == holder &&
                            group.none { it.syncId != other.syncId && it.syncId != profile.syncId && record(it.syncId)?.on == true })
                    }
                    // Taken off the watchlist mid-watch, the cloud keeps it as removed + temp and it
                    // stays in Continue Watching. An "off" record would hide it from this profile's
                    // Continue Watching too, so it is written only when the cloud copy stays listed
                    // for another profile and the record is all that keeps it out of this library.
                    val watching = library.any { it._id in forms && it.inProgress(watchedPoint(it._id)) }
                    if (on || keepCloud || !watching) {
                        if (!vault.recordOwnership(profile.syncId, forms, on, t)) android.util.Log.w("HarborTV", "library record not sealed")
                    }
                }
                if (!keepCloud) Stremio.setInLibrary(key, writeId, m.type, m.name, m.poster, on)
            } }.onFailure { android.util.Log.w("HarborTV", "library change failed: ${it.forLog()}") }
            // As the account holds it now: a change that didn't get there shows as not made.
            if (active?.syncId == profile?.syncId && activeKey == key && readLibrary()) refreshSaved()
        }
    }

    /** People's pages already fetched, by TMDB id; null while one loads, absent when it failed. */
    val people = androidx.compose.runtime.mutableStateMapOf<Long, Person?>()
    /** The card left on each person's page, so Back from a title lands on it. */
    val personReturn = HashMap<Long, String>()

    fun openPerson(p: Screen.Person) {
        push(p)
        if (people[p.id] != null) return
        val key = tmdbKey() ?: return
        people[p.id] = null
        viewModelScope.launch {
            val got = runCatching { Tmdb.person(key, p.id) }.getOrNull()
            if (got != null) people[p.id] = got else people.remove(p.id)
        }
    }

    val trackers by lazy { Trackers(prefs, version, { primarySyncId }, kept = if (host.keepsEverySignin) signinItems else usedSignins) { profile -> sendSignins(profile) } }

    private val primarySyncId get() = profiles.firstOrNull { it.isPrimary }?.syncId

    /** Whose sign-ins are in use: the active profile's, else the primary's (no one chosen yet). */
    private val signinProfile: String get() = active?.syncId ?: primarySyncId ?: "device"

    /** Takes each profile's sign-ins and choices from its vault, newest winning, and sends back what changed later here. */
    private fun mergeSignins() {
        if (vault.status() != VaultStatus.Ready) return
        for (p in profiles) {
            if (trackers.merge(p.syncId, vault.signins(p.syncId), vault.sources(p.syncId))) sendSignins(p.syncId)
        }
    }

    /** Puts the profile's newer sign-ins and choices in its vault; without the key they stay here until it opens. */
    @OptIn(DelicateCoroutinesApi::class)
    private fun sendSignins(profile: String) {
        if (profiles.none { it.syncId == profile }) return
        GlobalScope.launch {
            val ok = runCatching { vault.writeSignins(profile, trackers.entries(profile), trackers.choicesOf(profile)) }.getOrDefault(false)
            if (!ok) android.util.Log.w("HarborTV", "sign-ins not sealed")
        }
    }

    /** The pictures of profiles that are only on this device. */
    val pictures = OwnPictures(java.io.File(app.filesDir, "profile-pictures"))

    /** What the profile forms do: a new one, one's data to another, the primary role, pictures, locked tabs. */
    val profileActions by lazy {
        ProfileActions(AppHousehold(), vault, { trackers }, { profileSettings }, settingsWriter, profilePins, pictures, prefs)
    }

    private inner class AppHousehold : Household {
        override val profiles get() = this@AppModel.profiles
        override val active get() = this@AppModel.active
        override fun allows(what: Capability) = accountEdits.allows(what)
        override suspend fun settled() = settingsDesk.flush()

        override suspend fun editRoster(edit: (kotlinx.serialization.json.JsonObject, Long) -> kotlinx.serialization.json.JsonObject?): Boolean {
            adopt(harbor.editRoster { edit(it, System.currentTimeMillis()) } ?: return false)
            return true
        }

        override fun shelf(holder: String): AddonShelf = vault.stremioKey(holder)?.let { StremioShelf(it) } ?: HarborShelf(vault, holder)

        override fun watchlist(p: TvProfile): Watchlist =
            ProfileWatchlist(vault, profiles, p, librariesSeparate(settingsOf(p.syncId)), pointsOf(settingsOf(p.syncId)))

        override suspend fun inStremio(p: TvProfile, parts: Set<ProfileCopy.Part>): List<ProfileCopy.Edit> {
            val key = vault.stremioKey(sourceOf(p)) ?: return emptyList()
            // Kept apart from the login, what it watched is in its vault already.
            val settings = settingsOf(p.syncId)
            val apart = watchesApart(p, profiles, settings)
            var wanted = parts.intersect(setOf(ProfileCopy.Part.Watched, ProfileCopy.Part.Places))
            if (apart) wanted = wanted - ProfileCopy.Part.Places
            if (apart && sourceOf(p) != p.syncId) wanted = wanted - ProfileCopy.Part.Watched
            if (wanted.isEmpty()) return emptyList()
            val library = Stremio.library(key)
            val episodes = HashMap<String, List<Video>>()
            // A few at a time: only so many pages are kept.
            if (ProfileCopy.Part.Watched in wanted) for (some in ProfileCopy.ticked(library).chunked(40)) {
                showPages.settle(some)
                showPages.of(some, 0).forEach { (id, page) -> episodes[id] = page.videos }
            }
            return withContext(Dispatchers.Default) { ProfileCopy.history(library, wanted, episodes, pointsOf(settings)) }
        }

        override fun intoStremio(p: TvProfile) { vault.stremioKey(p.syncId)?.let { loginPassedOn(p.syncId, it, overNewer = false) } }

        override fun changed(p: TvProfile) {
            keysRev++
            if (active?.syncId == p.syncId) refreshLogin()
        }
    }

    private fun adopt(list: List<TvProfile>) {
        profiles = list
        active = active?.let { a -> list.firstOrNull { it.syncId == a.syncId } ?: a }
    }

    /** The profile that is on may use another login, or other addons and titles: all of it is read again. */
    private fun refreshLogin() {
        followLogin()
        forgetAddons()
        if (libraryOf != libraryOwner()) forgetLibrary() else libraryMark = null
        homeRev++
        loadHome()
    }

    // ------------------------------------------------------------ a profile's Stremio login, for pages that wait for the answer

    /** Signs `p` in to a Stremio account of its own; null once it is kept with the profile, else why not. */
    suspend fun signInStremio(p: TvProfile, email: String, password: String): String? {
        val login = try {
            Stremio.login(email.trim(), password)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            return stremioProblem(e)
        }
        return keepStremio(p, login.authKey, login.user)
    }

    /** The same with the key a sign-in through the browser came back with ([StremioBrowser]). */
    suspend fun signInStremio(p: TvProfile, key: String): String? = keepStremio(p, key, null)

    private suspend fun keepStremio(p: TvProfile, key: String, known: kotlinx.serialization.json.JsonObject?): String? {
        val user = known ?: Stremio.user(key) ?: return tr("That Stremio sign-in did not go through. Try again.")
        val had = vault.stremioKey(sourceOf(p)) != null
        vaultProblem { vault.writeStremio(p.syncId, key, user) }?.let { return it }
        // Signed in: now it stops using another profile's login.
        val now = profiles.firstOrNull { it.syncId == p.syncId } ?: p
        if (now.shareWith != null) shareStremio(now, null)?.let { return it }
        if (active?.syncId == p.syncId) refreshLogin()
        if (!had) loginPassedOn(p.syncId, key, overNewer = false)
        return null
    }

    /** Takes `p`'s own Stremio login out of its vault, on every device, and the one typed here where it is that login; whoever shares it is without one too. Null once it is out. */
    suspend fun signOutStremio(p: TvProfile): String? {
        if (vault.status() == VaultStatus.Locked) return tr("This device needs your key")
        val key = vault.stremioKey(p.syncId)
        if (key != null) vaultProblem { vault.clearStremio(p.syncId, key) }?.let { return it }
        val typed = authKey
        val goes = typedLoginGoes(typed, key, p.syncId, sourceOf(p), primaryLogin)
        if (key == null && !goes) return null
        waiting.forgetLogin(p.syncId)
        val inUse = active?.let(::sourceOf) == p.syncId || (goes && activeKey == typed)
        if (goes) {
            authKey = null
            prefs.edit().remove(DeviceOwner.STREMIO).apply()
            if (activeKey == typed) activeKey = null
        }
        if (inUse) refreshLogin()
        return null
    }

    /** `p` uses the login of `with` (a syncId), or its own when null. Null once it does, else why not. */
    suspend fun shareStremio(p: TvProfile, with: String?): String? {
        val list = try {
            harbor.setShareWith(p.syncId, with)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            return (e as? HarborException)?.message ?: tr("Couldn't save the change. Try again.")
        }
        adopt(list)
        if (active?.syncId == p.syncId) refreshLogin()
        return null
    }

    /** For Settings: the primary profile's name, when the active profile isn't the primary (else null). */
    fun otherThanPrimary(): String? {
        val main = profiles.firstOrNull { it.isPrimary } ?: return null
        return main.name.takeIf { active != null && active?.syncId != main.syncId }
    }

    /** Set while the Stremio sign-in screen signs this profile (a syncId) in to an account of its own. */
    var ownLoginFor by mutableStateOf<String?>(null)
    /** Why the last Stremio login change didn't go through, for Settings. */
    var shareNote by mutableStateOf<String?>(null)

    /**
     * "primary", "other" (another profile's that isn't the primary's, [stremioHolder]) or "own":
     * whose Stremio login the active profile uses, when it may choose (a profile other than the
     * primary, not a kid, on a Loaf account). Null otherwise, and for the profile holding the
     * login the primary uses.
     */
    fun stremioSource(): String? {
        val p = active ?: return null
        if (p.isPrimary || p.kid || !harbor.signedIn || otherThanPrimary() == null) return null
        return when (sourceOf(p)) {
            p.syncId -> if (primaryLogin == p.syncId) null else "own"
            primaryLogin -> "primary"
            else -> "other"
        }
    }

    /** The name of the profile whose Stremio login the active one uses. */
    fun stremioHolder(): String? = active?.let { p -> profiles.firstOrNull { it.syncId == sourceOf(p) }?.name }

    /** Stops sharing: what the profile has of its own is in use again. */
    fun useOwnAddons() {
        val p = active ?: return
        shareNote = null
        changeShare(p, null)
    }

    /** Its own Stremio login: the one sealed in its vault, else signed in here first. */
    fun useOwnStremio() {
        val p = active ?: return
        shareNote = null
        if (vault.stremioKey(p.syncId) != null) return changeShare(p, null)
        when (vault.status()) {
            VaultStatus.Ready -> { error = null; ownLoginFor = p.syncId; push(Screen.Login) }
            VaultStatus.Locked -> push(Screen.Unlock)
            else -> shareNote = "Turn on sync in Loaf on your Mac first"
        }
    }

    /** Signs the profile in to Stremio from Settings, when it has none. */
    fun signInStremio() {
        error = null
        ownLoginFor = null
        push(Screen.Login)
    }

    fun usePrimaryStremio() {
        val p = active ?: return
        val login = primaryLogin ?: return
        shareNote = null
        changeShare(p, login)
    }

    private fun changeShare(p: TvProfile, to: String?) {
        if (busy) return
        busy = true
        viewModelScope.launch {
            applyShare(p, to)
            busy = false
        }
    }

    private suspend fun applyShare(p: TvProfile, to: String?) {
        runCatching { harbor.setShareWith(p.syncId, to) }
            .onSuccess { list ->
                profiles = list
                // Home again, on the login the profile now uses.
                list.firstOrNull { it.syncId == p.syncId }?.let(::enter)
            }
            .onFailure {
                android.util.Log.w("HarborTV", "Stremio login change failed: ${it.javaClass.simpleName}")
                shareNote = "Couldn't change it. Try again."
                if (stack.lastOrNull() == Screen.Login) error = shareNote
            }
    }

    /** One at a time: Home can load again while the first is still carrying. */
    private val carrying = kotlinx.coroutines.sync.Mutex()

    /**
     * What Loaf kept while the active login's profiles had no Stremio account goes into it: the
     * watchlists, and the addons after its own. Nothing there is overwritten, and only what is
     * there afterwards leaves Loaf's lists, so a lost connection is made up for the next time.
     */
    private suspend fun carryIntoStremio(key: String) = carrying.withLock {
        val holder = active?.let(::sourceOf) ?: return@withLock
        // Signed out on another device meanwhile: the lists are what that profile goes on with.
        if (vault.stremioKey(holder) != key) return@withLock
        val group = profiles.filter { sourceOf(it) == holder }.map { it.syncId }.sortedByDescending { it == holder }
        val kept = group.associateWith { vault.titles(it) }.filterValues { it.isNotEmpty() }
        val ownAddons = vault.addons(holder)
        if (kept.isEmpty() && ownAddons.isEmpty()) return@withLock
        runCatching {
            val carriedAddons = if (ownAddons.isEmpty()) emptyList() else {
                val there = Stremio.addonCollection(key)
                // Every Stremio account has some: none means the answer wasn't its list, and writing would replace it.
                check(there.isNotEmpty()) { "no addon list" }
                val missing = HarborShelf(vault, holder).read().filter { a -> there.none { AddonManager.urlOf(it) == AddonManager.urlOf(a) || AddonManager.idOf(it) == AddonManager.idOf(a) } }
                // One that didn't answer has nothing to tell Stremio yet: it waits for the next time.
                val (ready, silent) = missing.partition { (it["manifest"] as? kotlinx.serialization.json.JsonObject)?.containsKey("resources") == true }
                if (ready.isNotEmpty()) Stremio.addonCollectionSet(key, there + ready)
                ownAddons.map { it.url } - silent.mapNotNull(AddonManager::urlOf).toSet()
            }
            val inCloud = if (kept.isEmpty()) mutableSetOf() else Stremio.library(key).filter { !it.removed }.map { it._id }.toMutableSet()
            for (syncId in group) {
                val done = ArrayList<String>()
                for (title in kept[syncId].orEmpty()) {
                    val m = title.item
                    val had = title.forms.any { it in inCloud }
                    val t = System.currentTimeMillis()
                    // The records a shared login goes by, as setLibrary writes them.
                    if (syncId != holder) {
                        if (!had && title.forms.none { it in vault.owners(holder) }) vault.recordOwnership(holder, title.forms, false, t - 1)
                        vault.recordOwnership(syncId, title.forms, true, t)
                    }
                    if (!had) Stremio.setInLibrary(key, m._id, m.type, m.name, m.poster, true)
                    inCloud += m._id
                    done += title.forms
                }
                val addons = if (syncId == holder) carriedAddons else emptyList()
                if (done.isNotEmpty() || addons.isNotEmpty()) vault.recordCarried(syncId, done, addons)
            }
        }.onFailure { android.util.Log.w("HarborTV", "not all carried into Stremio: ${it.javaClass.simpleName}") }
    }

    /**
     * `heir` now holds a Stremio login, so its Continue Watching is the cloud's: what it was
     * part-way through goes there. One taking over a removed profile's login has its own place
     * win; one that has just signed in keeps a newer place its Stremio account already had.
     */
    fun loginPassedOn(heir: String, key: String, overNewer: Boolean = true) {
        val pointOf = pointsOf(settingsOf(heir))
        val under = vault.privateContinue(heir, point = pointOf).filter { it._id.startsWith("tt") }.reversed()
        GlobalScope.launch {
            val there = if (overNewer) emptyMap() else runCatching { Stremio.library(key) }.getOrNull()?.associateBy { it._id } ?: return@launch
            for (item in under) {
                val s = item.state ?: continue
                if ((there[item._id]?.let(NewEpisodes::lastWatchedMs) ?: 0L) > item.mtimeMs) continue
                runCatching { Stremio.saveProgress(key, item.type, item._id, item.name, item.poster, s.video_id ?: item._id, s.timeOffset, s.duration, null, pointOf(item._id)) }
                    .onFailure { android.util.Log.w("HarborTV", "progress not passed on: ${it.javaClass.simpleName}") }
            }
            withContext(Dispatchers.Main) { loadHome() }
        }
    }

    /** "own" or "primary": where the active profile takes a sign-in or key from. */
    fun signinSource(item: String) = trackers.source(signinProfile, item)
    fun setSigninSource(item: String, v: String) = trackers.setSource(signinProfile, item, v)
    fun primaryHas(t: Tracker) = trackers.primaryHas(t)

    sealed interface LinkState {
        data object Asking : LinkState
        data class Code(val code: DeviceCode) : LinkState
        data class Failed(val why: String) : LinkState
    }
    var link by mutableStateOf<LinkState?>(null)
        private set
    private var linkJob: kotlinx.coroutines.Job? = null

    /** The connection the active profile uses: its own, or the primary's. */
    fun trackerSession(t: Tracker) = trackers.session(signinProfile, t)
    fun disconnect(t: Tracker) = trackers.disconnect(signinProfile, t)

    /** Shows a code for the tracker and waits for it to be typed in; connected, the page goes. */
    fun connect(t: Tracker) {
        if (stack.lastOrNull() !is Screen.Link) push(Screen.Link(t))
        linkJob?.cancel()
        link = LinkState.Asking
        val owner = signinProfile
        linkJob = viewModelScope.launch {
            val code = runCatching { trackers.deviceCode(t) }
                .onFailure { android.util.Log.w("HarborTV", "${t.label} code failed: ${it.javaClass.simpleName}") }
                .getOrNull()
            if (code == null) { link = LinkState.Failed("Couldn't reach ${t.label}. Try again in a moment."); return@launch }
            link = LinkState.Code(code)
            val why = trackers.await(owner, code)
            if (why != null) { link = LinkState.Failed(why); return@launch }
            link = null
            if (stack.lastOrNull() == Screen.Link(t)) back()
        }
    }

    private fun cancelLink() { linkJob?.cancel(); linkJob = null; link = null }

    /** Tells the account's trackers what this playback did; each on its own, none waited for. */
    @OptIn(DelicateCoroutinesApi::class)
    fun scrobble(p: Screen.Play, action: String, progress: Double) {
        val target = ScrobbleTarget.of(p.type, p.id, p.videoId) ?: return
        val owner = signinProfile
        Tracker.entries.filterNot { it.anime }.forEach { t ->
            if (trackers.session(owner, t) != null) GlobalScope.launch { trackers.scrobble(owner, t, action, target, progress) }
        }
    }

    /** How ticks made by hand reach the profile's Trakt and Simkl. */
    var tellMarks: suspend (profile: String, all: List<ScrobbleTarget>) -> Unit = trackers::addWatched

    val animeLists by lazy { AnimeLists(prefs, trackers) }

    /**
     * Tells the profile's MyAnimeList and AniList about this anime episode: being watched, or
     * `ready` (watched to 70%). Each follows its Mac's auto-sync and rewatch settings (on by default).
     */
    @OptIn(DelicateCoroutinesApi::class)
    fun animeProgress(p: Screen.Play, ready: Boolean) {
        val target = AnimeTarget.of(p.videoId) ?: return
        val owner = signinProfile
        val settings = macSettings()
        fun on(k: String) = (settings?.get(k) as? kotlinx.serialization.json.JsonPrimitive)?.booleanOrNull ?: true
        Tracker.entries.filter { it.anime }.forEach { t ->
            val prefix = t.name.lowercase()
            if (!on("${prefix}AutoSync") || trackers.session(owner, t) == null) return@forEach
            val rewatches = on("${prefix}CountRewatches")
            GlobalScope.launch { animeLists.push(owner, t, target, ready, rewatches) }
        }
    }

    /** Rotten Tomatoes, Metacritic and the rest for titles opened, by IMDb id. */
    val ratings = androidx.compose.runtime.mutableStateMapOf<String, TitleRatings>()

    /** MyAnimeList's and IMDb's scores for the anime pages opened, by the page's title id. */
    val animeScores = androidx.compose.runtime.mutableStateMapOf<String, AnimeScores>()

    /** Which ratings the profile's Mac shows on a title page (its showXDetail toggles; all on by default). */
    fun ratingShown(field: String): Boolean {
        val s = macSettings()
        fun on(k: String) = (s?.get(k) as? kotlinx.serialization.json.JsonPrimitive)?.booleanOrNull ?: true
        return on("showDetailRatings") && on(field)
    }

    /**
     * The scores for a page just opened. OMDb is asked first; a kid's page shows no other
     * ratings, so it asks only where IMDb's own number is missing (an anime from Kitsu), and
     * only then, with nothing from OMDb, is the backup asked.
     */
    private fun loadScores(m: Meta, kid: Boolean) {
        val tt = (m.imdb_id ?: m.id).substringBefore(':').takeIf { it.startsWith("tt") }
        val kitsu = if (m.id.startsWith("kitsu:")) m.id.split(':').getOrNull(1)?.toLongOrNull() else null
        // An anime is a Kitsu page, or a drawn title ARM knows by its IMDb id.
        val drawn = kitsu != null || (tt != null && m.genres.any { it == "Animation" || it == "Anime" })
        val omdb = sealed("omdbKey"); val mdb = sealed("mdblistKey")
        if (omdb == null && mdb == null) android.util.Log.i("HarborTV", "ratings: no OMDb or MDBList key from the Mac")
        viewModelScope.launch {
            val mal = async {
                if (!drawn || animeScores[m.id]?.mal != null) return@async animeScores[m.id]?.mal
                runCatching {
                    val id = if (kitsu != null) Anime.malOfKitsu(kitsu) else Anime.malOfImdb(tt!!, m.type == "series")
                    id?.let { Anime.score(it) }
                }.getOrNull()
            }
            val other = if (tt == null || (kid && kitsu == null) || (omdb == null && mdb == null)) null
                else ratings[tt] ?: runCatching { Ratings.fetch(omdb, mdb, tt, m.type) }.getOrNull()
            if (!kid && tt != null && other?.isEmpty == false) ratings[tt] = other
            if (drawn) {
                val imdb = if (kitsu == null || tt == null) null
                    else other?.imdb ?: animeScores[m.id]?.imdb ?: runCatching { Ratings.backupImdb(tt) }.getOrNull()
                val got = AnimeScores(mal.await(), imdb)
                if (got.mal != null) learnAnime(m)
                if (got.mal != null || got.imdb != null) animeScores[m.id] = got
            }
        }
    }

    private fun sealed(field: String): String? = macKey(field)

    /**
     * A key typed on a Mac or here: the profile's own, or the primary's when it takes the primary's
     * (profile-keys.ts). Before a profile is chosen, the primary's. Without a primary, any
     * profile's, as before profiles chose.
     */
    private fun macKey(field: String): String? = keyInUse(field)

    /** The same for what is outside this class: debrid services, subtitles. Read each time, so a change counts at once. */
    fun keyInUse(field: String): String? { keysRev; return keys.inUse(active?.syncId, field) }

    /** Whose key a profile uses, and saving one. */
    val keys by lazy { ProfileKeys(vault, { trackers }, { profiles }) }

    /** The Kitsu entry of each other list's asked for here; one that failed is asked again. */
    private val kitsuAsked = HashMap<Anime.Entry, kotlinx.coroutines.Deferred<Long?>>()
    private var cardAhead: kotlinx.coroutines.Job? = null

    private fun kitsuFor(e: Anime.Entry) = kitsuAsked.getOrPut(e) {
        viewModelScope.async { Anime.kitsuOf(e).also { if (it == null) kitsuAsked.remove(e) } }
    }

    /**
     * A card has the focus. A MyAnimeList card can't open until its Kitsu entry is known, so the
     * lookup starts once the focus rests on it, and the press doesn't wait for it.
     */
    fun cardFocused(id: String) {
        cardAhead?.cancel()
        val entry = Anime.entryOf(id) ?: return
        cardAhead = viewModelScope.launch { kotlinx.coroutines.delay(400); kitsuFor(entry) }
    }

    /** Why the open title's page has nothing on it: nobody has details for it, or they couldn't be loaded. */
    data class TitleTrouble(val id: String, val unknown: Boolean)
    var titleTrouble by mutableStateOf<TitleTrouble?>(null)
        private set
    /** The page is asked for again, from its note. */
    var titleTrying by mutableStateOf(false)
        private set
    private var opening: kotlinx.coroutines.Job? = null

    /**
     * Opens a title's page. An anime card of MyAnimeList's or AniList's opens as its Kitsu entry,
     * which anime-kitsu and the addons know; one without opens as it is, for an addon that has it.
     */
    fun openDetail(d: Screen.Detail) {
        opening?.cancel()
        if (Anime.entryOf(d.id) == null) return showDetail(d)
        val from = stack.lastOrNull()
        opening = viewModelScope.launch {
            val found = onKitsu(d)
            if (stack.lastOrNull() == from) showDetail(found)
        }
    }

    private suspend fun onKitsu(d: Screen.Detail): Screen.Detail {
        val entry = Anime.entryOf(d.id) ?: return d
        val kitsu = kotlinx.coroutines.withTimeoutOrNull(KITSU_WAIT_MS) { kitsuFor(entry).await() }
        return if (kitsu == null) d else d.copy(id = "kitsu:$kitsu")
    }

    /** "Try again" on a title's page that has nothing on it. */
    fun openDetailAgain() {
        val d = stack.lastOrNull() as? Screen.Detail ?: return
        if (titleTrying) return
        titleTrying = true
        viewModelScope.launch {
            val found = onKitsu(d)
            if (stack.lastOrNull() == d) {
                if (found != d) stack[stack.lastIndex] = found
                loadDetail(found).join()
            }
            titleTrying = false
        }
    }

    private fun showDetail(d: Screen.Detail) {
        titleTrouble = null
        titleTrying = false
        meta = null
        extras = null
        refreshWatched()
        dropStreams()
        // Only the pages still on the stack, or on one put away, are kept.
        val open = (stack + aside.flatten()).filterIsInstance<Screen.Detail>().map { it.id }.toSet()
        pages.keys.retainAll(open)
        relatedReturn.keys.retainAll(open)
        push(d)
        refreshInLibrary()
        loadDetail(d)
    }

    private fun loadDetail(d: Screen.Detail) = viewModelScope.launch {
        val key = withContext(Dispatchers.Default) { tmdbKey() }
        // With TMDB's number known from the card, the cast is asked for beside the details.
        val card = numbered(d)
        val early = if (key != null && card != null) viewModelScope.async { titleExtras(key, card) } else null
        // Opened as the app starts, a title only an addon knows waits for the addons to be read.
        if (!d.id.startsWith("tt") && addonsOf == null) kotlinx.coroutines.withTimeoutOrNull(ADDONS_WAIT_MS) {
            androidx.compose.runtime.snapshotFlow { addonsOf != null || addonsLate }.first { it }
        }
        // More Like This hands over TMDB ids; Cinemeta serves the page by its IMDb id.
        val id = if (key != null && d.id.startsWith("tmdb:")) runCatching { Tmdb.imdbId(key, d.id) }.getOrNull() ?: d.id else d.id
        runCatching { Stremio.meta(addons, d.type, id, d.name) }
            .onSuccess {
                if ((stack.lastOrNull() as? Screen.Detail)?.id != d.id) return@onSuccess
                titleTrouble = null
                meta = it; pages[d.id] = Page(it, null); refreshWatched(); refreshInLibrary()
                if (isAnime(it.id, it.genres)) learnAnime(it)
                loadScores(it, kid)
                if (key == null) return@onSuccess
                // Asked for as another title than the details say this is: asked again.
                val number = card?.tmdb ?: card?.id?.substringAfterLast(':')?.toLongOrNull()
                val same = it.type == d.type && (it.tmdb == null || it.tmdb == number)
                val more = early?.await()?.takeIf { same } ?: titleExtras(key, it)
                if (more != null && meta?.id == it.id) { extras = more; pages[d.id] = Page(it, more) }
            }
            .onFailure {
                android.util.Log.w("HarborTV", "meta ${d.type}/${d.id} failed: ${it.javaClass.simpleName}")
                if ((stack.lastOrNull() as? Screen.Detail)?.id == d.id && meta == null) titleTrouble = TitleTrouble(d.id, unknown = it is NoDetails)
            }
    }

    /** The title as far as TMDB can be asked for it before its details: null where its number isn't known yet. */
    private fun numbered(d: Screen.Detail): Meta? {
        if (d.id.startsWith("tmdb:")) return Meta(id = d.id, type = d.type)
        if (!d.id.startsWith("tt")) return null
        val number = (rows.asSequence().flatMap { it.items } + kidHero).firstOrNull { it.id == d.id && it.tmdb != null }?.tmdb ?: return null
        return Meta(id = d.id, type = d.type, tmdb = number)
    }

    private suspend fun titleExtras(key: String, m: Meta): TitleExtras? {
        val safeOn = if (kid) today() else null
        return runCatching { Tmdb.extras(key, m, macString("region")?.takeIf { r -> r.length == 2 } ?: "US", safeOn) }
            .onFailure { e -> android.util.Log.w("HarborTV", "tmdb extras failed: ${e.javaClass.simpleName}") }
            .getOrNull()
    }

    private val sourceMemory = SourceMemory(prefs)

    /** The player says a source has shown its first picture: Continue Watching carries on from it. */
    fun rememberSource(p: Screen.Play) {
        shownUrl = p.url
        sourceMemory.put(trackOwner, p.id, LastSource(p.videoId, p.url, p.addon, p.bingeGroup))
    }

    /** The source the open title was last played from on this TV, for its list of sources. */
    fun lastSource(d: Screen.Detail, videoId: String): LastSource? =
        listOf(playIdOf(d, videoId), d.id).distinct().firstNotNullOfOrNull { sourceMemory.get(trackOwner, it) }

    /** The source whose picture last reached the screen: leaving it, there is nothing left to choose. */
    private var shownUrl: String? = null

    /** The title whose Resume is carrying on, while its sources are asked for. */
    var resuming by mutableStateOf<String?>(null)
        private set

    /**
     * Play on a title's page. As Resume (`carryOn`), behind its "Resuming…" the sources are asked
     * for and the one last played from (or the same release, for the next episode) starts at once;
     * where this TV never played it, or that source is gone, the list of sources comes up. Otherwise
     * the list, except for a kid profile, which starts the best one at once as the Mac's Kids page does.
     */
    fun play(type: String, videoId: String, carryOn: Boolean = false) {
        val d = stack.lastOrNull() as? Screen.Detail ?: return loadStreams(type, videoId)
        val last = lastSource(d, videoId)
        when {
            kid -> start(d, videoId, last?.takeIf { it.videoId == videoId }) { list -> list.firstOrNull { it.playable } }
            carryOn && last != null -> start(d, videoId, last)
            else -> loadStreams(type, videoId)
        }
    }

    /** Asks for the sources of a video while `use` follows what comes of it. */
    private suspend fun hunt(type: String, videoId: String, use: suspend (Flow<FoundStreams>) -> Unit) = coroutineScope {
        val found = MutableStateFlow<FoundStreams?>(null)
        val asking = launch {
            val device = Device.profile
            if (device != null) try {
                Stremio.finding(addons, type, videoId, device, sourceChoice()).collect { found.value = it }
            } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { android.util.Log.w("HarborTV", "sources not ranked: ${e.javaClass.simpleName}") }
            if (found.value?.done != true) found.value = FoundStreams(found.value?.list.orEmpty())
        }
        use(found.filterNotNull())
        asking.cancel()
    }

    /** Shows the sources of a video as they come, until all have or another list is up. */
    private suspend fun showStreams(videoId: String, found: Flow<FoundStreams>) {
        streamsFor = videoId
        streamsComing = true
        found.transformWhile { emit(it); !it.done }.takeWhile { streamsFor == videoId }.collect { f ->
            // Nothing yet is no empty list: that says there are no sources.
            if (f.list.isEmpty() && !f.done) return@collect
            streams = f.list
            streamsComing = !f.done
            // A few answers in a row are one change of the list.
            if (!f.done) kotlinx.coroutines.delay(LIST_REST_MS)
        }
    }

    /**
     * Asks for the sources and plays the one of `last` as soon as its addon has it, else what `best`
     * takes of those there soon after the first; with none to take, their list comes up.
     */
    private fun start(d: Screen.Detail, videoId: String, last: LastSource?, best: ((List<Stream>) -> Stream?)? = null) {
        dropStreams()
        resuming = d.id
        streamsJob = viewModelScope.launch {
            // A kids list card carries a TMDB id; the addons serve the IMDb one.
            val key = withContext(Dispatchers.Default) { tmdbKey() }
            val id = if (key != null && videoId.startsWith("tmdb:")) runCatching { Tmdb.imdbId(key, videoId) }.getOrNull() ?: videoId else videoId
            hunt(d.type, id) { found ->
                val pick = found.firstToStart(last?.addon, { resumePick(it.list, last) }, best)
                // Left the page, or pressed Play, while it looked: nothing to start.
                if (resuming != d.id || stack.lastOrNull() != d) return@hunt
                resuming = null
                failedSources.remove(id)
                if (pick == null) return@hunt showStreams(id, found)
                val name = meta?.name?.takeIf { it.isNotBlank() } ?: d.name
                val play = Screen.Play(pick.url!!, name, d.type, playIdOf(d, id), name, d.poster, id, pick.addon, pick.bingeGroup)
                push(play)
                // The list is for the player's own Source panel and its fallback, and for Back. Set once
                // the player has the screen, so the page doesn't slide its sources in as it leaves.
                kotlinx.coroutines.delay(700)
                if (stack.lastOrNull() == play || (stack.lastOrNull() as? Screen.Play)?.videoId == id) showStreams(id, found)
            }
        }
    }

    /** Streams for a title, or for one episode of a series (its video id). */
    fun loadStreams(type: String, videoId: String) {
        dropStreams()
        resuming = null
        streamsFor = videoId
        failedSources.remove(videoId)
        streamsJob = viewModelScope.launch { hunt(type, videoId) { showStreams(videoId, it) } }
    }

    /** The episode the player is finding a source for, while it looks. */
    var episodeLoading by mutableStateOf<String?>(null)
        private set
    /** Set when no source could be found for the episode the player asked for. */
    var episodeFailed by mutableStateOf<String?>(null)

    /**
     * Plays another episode of the series in place of the one playing (Up Next, or the
     * player's next and previous buttons). As the Mac's auto-play does with "keep the same
     * source" on: the same release first (bingeGroup), then the same addon, then the best.
     * Back from it still goes to the title page, with that episode's sources ready.
     */
    fun playEpisode(from: Screen.Play, v: Video) {
        if (episodeLoading != null) return
        episodeLoading = v.id
        episodeFailed = null
        viewModelScope.launch {
            val looking = coroutineContext[kotlinx.coroutines.Job]
            hunt(from.type, v.id) { found ->
                val pick = found.firstToStart(from.addon, { sameSource(it, from.addon, from.bingeGroup) }) { list -> list.firstOrNull { it.playable } }
                episodeLoading = null
                // Left the player while it looked: nothing to replace.
                if (stack.lastOrNull() != from) return@hunt
                // Only now is the list of the episode that was on, which the panel shows meanwhile, done with.
                dropStreams()
                streamsJob = looking
                streamsFor = v.id
                streams = found.first().list
                if (pick == null) { episodeFailed = v.id; return@hunt }
                stack[stack.lastIndex] = from.copy(url = pick.url!!, videoId = v.id, addon = pick.addon, bingeGroup = pick.bingeGroup, startMs = null)
                showStreams(v.id, found)
            }
        }
    }

    /** The addon subtitle in use, kept for another source of the same video. */
    val trackPrefs = TrackPrefs()
    private val trackMemory = TrackMemory(prefs)

    /**
     * The profile's synced settings; the primary's for a profile that has none synced, and the
     * Mac's defaults where neither has any, with this TV's language where the Mac would have its
     * own. Without a Loaf account, the ones kept on this TV.
     */
    private fun macSettings(): kotlinx.serialization.json.JsonObject? {
        val p = active ?: profiles.firstOrNull { it.isPrimary } ?: return profileSettings.read(DEVICE_PROFILE)
        return settingsOf(p.syncId)
    }

    private fun settingsOf(syncId: String): kotlinx.serialization.json.JsonObject =
        settingsDesk.over(syncId, vault.withServices(syncId, primarySyncId, profileSettings.read(syncId) ?: primarySyncId?.let { profileSettings.read(it) } ?: tvDefaults))

    /** This TV's language by the Mac's names, then English: what a profile starts with here. */
    private fun tvLanguages(): List<String> =
        preferredLangs().mapNotNull { k -> MAC_LANGUAGES.firstOrNull { langKey(it) == k } }.ifEmpty { listOf("English") }

    private val tvDefaults: kotlinx.serialization.json.JsonObject by lazy {
        val langs = kotlinx.serialization.json.JsonArray(tvLanguages().map { kotlinx.serialization.json.JsonPrimitive(it) })
        // Audio keeps the Mac's Japanese after the TV's languages, for anime with no other dub.
        val audio = kotlinx.serialization.json.JsonArray((tvLanguages() + "Japanese").distinct().map { kotlinx.serialization.json.JsonPrimitive(it) })
        kotlinx.serialization.json.JsonObject(MacDefaults.settings + mapOf("preferredLanguages" to langs, "preferredSubLangs" to langs, "preferredAudioLangs" to audio))
    }

    /** The profile's audio and subtitle languages from its Mac. */
    fun trackDefaults(): TrackDefaults = TrackDefaults.from(macSettings())

    /** The profile's skip settings from its Mac. */
    fun skipSettings(): SkipSettings = SkipSettings.from(macSettings())

    val tvSettings = TvSettings(prefs)

    /** The settings that are this device's and never sent. */
    val deviceSettings = DeviceSettings(prefs)
    private val settingsWriter by lazy { SettingsWriter(vault, { profileSettings }, deviceSettings, tvSettings) }
    private val settingsDesk = SettingsDesk(viewModelScope) { profile, changes ->
        val among = profiles
        val saved = settingsWriter.write(changes, profile, among)
        if (saved) shareLater(profile, changes.keys, among)
        else if (active?.syncId == profile) {
            settingsNote = tr("Couldn't save the change. Try again.")
            // Dispatched, so it runs once the desk has let go of the change.
            viewModelScope.launch(Dispatchers.Main) { followUnsaved(changes.keys) }
        }
    }

    /** `fields` were saved for `owner`; those it shares its settings with may not all be known. */
    private suspend fun shareLater(owner: String, fields: Set<String>, among: List<TvProfile>) {
        changesToShare.add(owner, fields, among)
        shareChanges()
    }

    /** What was changed while it wasn't known who shares settings goes to the others, now that it is. */
    internal suspend fun shareChanges() = changesToShare.spread(profileSettings, tvSettings, profiles)

    /** Every setting the phone's pages show, of the profile that is on. */
    val phoneSettings by lazy {
        PhoneSettings(
            document = ::macSettings,
            device = { active?.let { settingsDesk.over(it.syncId, deviceSettings.document(deviceSettingsOwner(profiles, it.syncId))) } ?: deviceSettings.document() },
        ) { changes ->
            active?.let { p ->
                settingsNote = null
                settingsDesk.change(p.syncId, changes)
                viewModelScope.launch { followSettings(changes.keys) }
            }
        }
    }

    /** Whether the next episode starts by itself: this TV's choice, else the profile's (autoPlayNextEpisode), else on. */
    fun autoPlayNext(): Boolean = tvSettings.autoPlay(trackOwner) ?: settingOn("autoPlayNextEpisode", true)

    /** When Up Next comes without a credits timing: the profile's nextEpisodeLeadSec, 0 off, -1 (Auto) unset. */
    fun nextEpisodeLeadSec(): Int = (setting("nextEpisodeLeadSec") as? kotlinx.serialization.json.JsonPrimitive)?.doubleOrNull?.toInt() ?: -1

    private fun macString(field: String): String? = (macSettings()?.get(field) as? kotlinx.serialization.json.JsonPrimitive)?.contentOrNull

    /** How the picture fills the screen: this TV's choice, else the profile's Mac (cropMode), else Fit. */
    fun fit(): Fit = Fit.of(tvSettings.option(trackOwner, "fit")) ?: macFit()
    private fun macFit() = Fit.of(macString("cropMode")) ?: Fit.Fit
    // Back on the Mac's value, the TV follows the Mac again.
    fun setFit(f: Fit) = tvSettings.setOption(trackOwner, "fit", f.key.takeIf { f != macFit() })

    /** The sound profile: this TV's choice, else the Mac's audioProfile, else Flat. */
    fun soundProfile(): SoundProfile = SoundProfile.of(tvSettings.option(trackOwner, "sound")) ?: macSound()
    private fun macSound() = SoundProfile.of(macString("audioProfile")) ?: SoundProfile.Flat
    fun setSoundProfile(s: SoundProfile) = tvSettings.setOption(trackOwner, "sound", s.key.takeIf { s != macSound() })

    /** Loudness evened out: this TV's choice, else the Mac's audioNormalize, else off. */
    fun evenLoudness(): Boolean = tvSettings.option(trackOwner, "even")?.toBooleanStrictOrNull() ?: macEven()
    private fun macEven() = (macSettings()?.get("audioNormalize") as? kotlinx.serialization.json.JsonPrimitive)?.booleanOrNull ?: false
    fun setEvenLoudness(on: Boolean) = tvSettings.setOption(trackOwner, "even", on.toString().takeIf { on != macEven() })

    /** A show's speed, else the profile's defaultPlaybackSpeed. */
    fun speedFor(show: String): Float = tvSettings.speed(trackOwner, show) ?: defaultSpeed()

    /** Where every video starts: the profile's defaultPlaybackSpeed, else normal. */
    fun defaultSpeed(): Float = macString("defaultPlaybackSpeed")?.toFloatOrNull()?.takeIf { it in 0.25f..3f } ?: 1f
    fun setSpeedFor(show: String, speed: Float) = tvSettings.setSpeed(trackOwner, show, speed)

    private val animeTitles by lazy { AnimeTitles(prefs) }

    /** Each title's chosen watched point under these settings, null where none is chosen; the settings are read once. */
    private fun pointsOf(settings: kotlinx.serialization.json.JsonObject?): (String) -> Double? {
        val points = WatchedPoints.from(settings)
        return { id -> if (points.chosen) points.of(id in animeTitles) else null }
    }

    /** The share of a title that counts as watched, as the profile chose it; null while nobody has. */
    fun watchedPoint(id: String): Double? = pointsOf(macSettings())(id)

    /** Remembers that a title is anime, and looks at it again by its own point if that changes. */
    private fun learnAnime(m: Meta) {
        if (animeTitles.learn(listOfNotNull(m.id, m.imdb_id)) && WatchedPoints.from(macSettings()).chosen) { followContinue(); refreshWatched() }
    }

    // ------------------------------------------------------------ settings changed on this TV

    /** Why the last change in Settings didn't save, shown there. */
    var settingsNote by mutableStateOf<String?>(null)

    /** A synced setting of the profile in use (the Mac's field name). */
    fun setting(field: String): kotlinx.serialization.json.JsonElement? = macSettings()?.get(field)

    /** [Stremio.meta] as the profile's metadata settings have it (`addonOnlyMetadata`, `cinemetaEnabled`). */
    suspend fun titleMeta(addons: List<Addon>, type: String, id: String, name: String): Meta =
        Stremio.meta(addons, type, id, name, settingOn("addonOnlyMetadata", false), settingOn("cinemetaEnabled", true))

    /** The same for what Home asks by itself, in the installed addons' own order. */
    private suspend fun detailsOf(type: String, id: String, name: String): Meta =
        Stremio.meta(addons, type, id, name, settingOn("addonOnlyMetadata", false), false.takeUnless { settingOn("cinemetaEnabled", true) })

    fun settingOn(field: String, default: Boolean): Boolean =
        (setting(field) as? kotlinx.serialization.json.JsonPrimitive)?.booleanOrNull ?: default

    /** What is on the pages follows a change made in Settings, which is read back at once. */
    private suspend fun followSettings(changed: Set<String>) {
        if (ANIME_WATCHED in changed || TITLES_WATCHED in changed) { followContinue(); refreshWatched() }
        else if (changed.any { it in CONTINUE_FIELDS }) {
            placesAskedAt.clear()
            // Whose place counts may be another now: the whole of Home follows, not the row alone.
            if ("cwPerProfile" in changed || "libraryPerProfile" in changed) loadHome() else followContinue()
        }
    }

    /** A change that wasn't saved: what holds again decides whose places and titles these are. */
    private suspend fun followUnsaved(changed: Set<String>) {
        if (changed.any { it in CONTINUE_FIELDS }) { followContinue(); refreshSaved(); refreshWatched() }
    }

    /** Saves synced settings (the Mac's field names) to the profile in use, letting go of this TV's own choice for each. */
    fun setSetting(vararg changes: Pair<String, kotlinx.serialization.json.JsonElement?>) {
        settingsNote = null
        val owner = trackOwner
        val sharers = profiles
        viewModelScope.launch {
            launch { followSettings(changes.map { it.first }.toSet()) }
            if (saveSetting(profileSettings, tvSettings, owner, changes.toMap(), sharers)) shareLater(owner, changes.toMap().keys, sharers)
            else settingsNote = "Couldn't save that. Check the connection, then try again."
            if (settingsNote != null) followUnsaved(changes.map { it.first }.toSet())
        }
    }

    /** Bumped when the `home` document may have changed, so the rows redraw. */
    private var homeRev by mutableStateOf(0)
    /** A choice on its way to being saved, by profile. */
    private var addonNamesNext by mutableStateOf<Pair<String, Boolean>?>(null)

    /** Whether rows say which addon they come from: the profile's own choice, shared with its Mac. */
    val addonNames: Boolean
        get() {
            homeRev
            val owner = active?.syncId ?: return false
            return addonNamesNext?.takeIf { it.first == owner }?.second ?: addonNamesOn(vault.home(owner))
        }

    fun setAddonNames(on: Boolean) {
        val owner = active?.syncId ?: return
        val next = owner to on
        settingsNote = null
        addonNamesNext = next
        viewModelScope.launch {
            val saved = try {
                homeWrites.withLock { vault.writeHome(owner) { applied(it, mapOf(ADDON_NAMES to kotlinx.serialization.json.JsonPrimitive(on))) } }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                android.util.Log.w("HarborTV", "home rows not saved: ${e.javaClass.simpleName}")
                false
            }
            // A newer press stands until its own save is through.
            if (addonNamesNext === next) addonNamesNext = null
            homeRev++
            if (!saved) settingsNote = "Couldn't save that. Check the connection, then try again."
        }
    }
    private val homeWrites = kotlinx.coroutines.sync.Mutex()

    /**
     * A language list as playback reads it (TrackDefaults), by the Mac's names: the profile's, else
     * its general languages, else English. Without any settings, this TV's language first, as playback does.
     */
    fun langList(field: String): List<String> {
        val s = macSettings() ?: return tvLanguages()
        fun list(f: String) = (s[f] as? kotlinx.serialization.json.JsonArray)
            ?.mapNotNull { (it as? kotlinx.serialization.json.JsonPrimitive)?.contentOrNull?.trim()?.takeIf(String::isNotEmpty) }.orEmpty()
        return list(field).ifEmpty { list("preferredLanguages") }.ifEmpty { listOf("English") }
    }

    /** Bumped when a key is saved here, so Settings redraws. */
    private var keysRev by mutableStateOf(0)

    /** Whether the profile in use has [field] (a key such as tmdbKey): its own, or the primary's when it takes that. */
    fun hasKey(field: String): Boolean { keysRev; return macKey(field) != null }

    fun primaryHasKey(field: String): Boolean { keysRev; return primarySyncId?.let { vault.sealedSetting(it, field) } != null }

    /** Seals a key typed or sent from a phone in the active profile's vault, or takes it out (null); once kept, it uses its own. */
    fun setKey(field: String, value: String?) {
        val p = active ?: return
        settingsNote = null
        viewModelScope.launch {
            if (keys.save(p.syncId, field, value)) keysRev++
            else settingsNote = "Couldn't save the key. Check the connection, then try again."
        }
    }

    /** A MyAnimeList or AniList sign-in sent from a phone, kept as the profile's own. */
    fun connectAnime(t: Tracker, answer: Map<String, String>) {
        val owner = signinProfile
        settingsNote = null
        viewModelScope.launch { trackers.signedIn(owner, t, answer)?.let { settingsNote = it } }
    }

    /** The sleep timer, kept here so "end of next episode" outlives the episode's player. */
    val sleepTimer = SleepTimer()

    /** TheIntroDB's key, if the profile's Mac holds one (sealed, like the TMDB key). */
    fun introDbKey(): String? = macKey("theIntroDbKey")

    /** Who choices are kept for: the profile, or this TV's own Stremio sign-in. */
    private val trackOwner: String get() = active?.syncId ?: "device"

    fun showTracks(show: String): ShowTracks? = trackMemory.get(trackOwner, show)

    fun rememberTracks(show: String, change: (ShowTracks) -> ShowTracks) = trackMemory.put(trackOwner, show, change)

    /** Plays another source of what is playing, from where it is (the player's Source list). */
    fun switchSource(from: Screen.Play, s: Stream, atMs: Long) {
        val url = s.url ?: return
        if (stack.lastOrNull() != from || url == from.url) return
        stack[stack.lastIndex] = from.copy(url = url, addon = s.addon, bingeGroup = s.bingeGroup, startMs = atMs)
    }

    /** Sources that failed to play, per video: the player's fallback passes over them. */
    private val failedSources = mutableMapOf<String, MutableSet<String>>()
    /** Said while the player moves on from a source that wouldn't play. */
    var fallbackNotice by mutableStateOf<String?>(null)

    /**
     * After [from] failed (an error, or no picture for a while): the next source of the same
     * video by rank that hasn't failed, from where it was. False when none is left or three
     * have been tried, and the player says so instead.
     */
    fun fallBack(from: Screen.Play, atMs: Long): Boolean {
        if (stack.lastOrNull() != from) return false
        val failed = failedSources.getOrPut(from.videoId) { mutableSetOf() }.apply { add(from.url) }
        if (failed.size > MAX_FALLBACKS) return false
        val pick = streams?.takeIf { streamsFor == from.videoId }?.firstOrNull { it.playable && it.url !in failed } ?: return false
        android.util.Log.i("HarborTV", "source failed; trying the next (${failed.size} failed)")
        fallbackNotice = "That source didn't play. Trying the next one…"
        stack[stack.lastIndex] = from.copy(url = pick.url!!, addon = pick.addon, bingeGroup = pick.bingeGroup, startMs = atMs.takeIf { it > 0 } ?: from.startMs)
        return true
    }

    /** The sources the installed addons have for a video, best first, for who keeps a list of their own. */
    suspend fun sourcesOf(type: String, videoId: String): List<Stream> {
        val device = Device.profile ?: return emptyList()
        return runCatching { Stremio.streams(addons, type, videoId, device, sourceChoice()) }.getOrDefault(emptyList())
    }

    /** Titles like this one, for a film's end; a child gets only what its age may see. */
    suspend fun titlesLike(m: Meta): List<Meta> {
        val key = withContext(Dispatchers.Default) { tmdbKey() } ?: return emptyList()
        val viewer = app.harbor.core.library.Viewer.of(active)
        val like = runCatching { Tmdb.extras(key, m, kidsOn = if (viewer.isKid) today() else null) }.getOrNull()?.related.orEmpty().take(20)
        return app.harbor.core.library.KidsGate(key, viewer).allowed(like)
    }

    /** Subtitles the installed addons offer for a title or an episode. */
    suspend fun subtitlesFor(type: String, videoId: String): List<AddonSubtitle> =
        runCatching { Stremio.subtitles(addons, type, videoId) }.getOrDefault(emptyList())

    /** Called when playback pauses or the player closes; it never stalls playback, and a save the network drops is tried again. */
    fun saveProgress(p: Screen.Play, offsetMs: Long, durationMs: Long) {
        if (offsetMs < 5_000 || durationMs <= 0) return
        val seq = ++saveSeq
        // The shared cloud's Continue Watching is the login holder's: writing there would put this
        // profile's progress on theirs. Its own goes to the vault, where its Mac keeps it.
        val profile = active
        if (privateWatching && profile != null) {
            savePrivateProgress(profile, p, offsetMs, durationMs, seq)
            return
        }
        val key = activeKey ?: return
        val login = profile?.let(::sourceOf)
        val point = watchedPoint(p.id)
        val series = meta?.takeIf { p.type != "movie" && p.id.startsWith("tt") && countsAsWatched(offsetMs, durationMs, point) && (it.id == p.id || it.imdb_id == p.id) }
        val place = WaitingPlace(
            profile?.syncId.orEmpty(), login.orEmpty(), p.id, p.type, p.name, p.poster, p.videoId, offsetMs, durationMs, System.currentTimeMillis(), point,
            series?.videos?.map { WaitingPlace.Episode(it.id, it.season, it.episode, it.released) },
        )
        if (login != null) waiting.note(place)
        GlobalScope.launch(Dispatchers.Main) {
            var again = false
            val saved = retrying(seq) {
                val first = !again
                again = true
                // An episode seen to its end before this one goes first: after it, it would count as old.
                val before = login?.let(waiting::ofLogin).orEmpty().filter { it.id == place.id && it.t < place.t }.sortedBy { it.t }
                before.all { sendToStremio(it, key, again = true) } && sendToStremio(place, key, again = !first, kept = login != null)
            }
            if (activeKey != key) return@launch
            if (saved) { if (readLibrary()) { followContinue(); refreshWatched() } }
            else if (seq == saveSeq) { followContinue(); refreshWatched() }
        }
    }

    private fun waitingPlaces(): List<WaitingPlace> = profiles.flatMap { waiting.ofProfile(it.syncId) + waiting.ofLogin(it.syncId) }.sortedBy { it.t }

    /** What no try at the time got through. True when nothing is left. */
    private suspend fun sendPlaces(): Boolean {
        var told = false
        for ((_, places) in waitingPlaces().groupBy { it.login to it.profile.takeIf { _ -> it.login == null } }) for (w in places) {
            val login = w.login
            // What stops one stops the others that go there too.
            if (login == null) { if (!sendToVault(w, again = true)) break }
            else if (!sendToStremio(w, vault.stremioKey(login) ?: authKey ?: break, again = true)) break
            else told = true
        }
        if (told && activeKey != null && readLibrary()) { followContinue(); refreshWatched() }
        return waitingPlaces().isEmpty()
    }

    private fun sendPlacesSoon() {
        if (waitingPlaces().isNotEmpty()) viewModelScope.launch { sendPlaces(); accountSync.count() }
    }

    /** The login's library with what it hasn't got yet; what was kept of it here where it couldn't be read. */
    private fun libraryNow(): List<LibItem> {
        val login = active?.takeIf { activeKey != null }?.let(::sourceOf) ?: return library
        return WaitingPlaces.over(if (libraryOf == libraryOwner()) library else waiting.held(login), waiting.ofLogin(login))
    }

    /** Keeps the places of the titles this device holds itself; also when it comes to hold others. */
    fun keepPlacesHere() {
        val login = active?.takeIf { activeKey != null && libraryOf == libraryOwner() }?.let(::sourceOf) ?: return
        waiting.hold(login, library.filter { (it.state?.timeOffset ?: 0) > 0 && downloadedTitle(it._id) })
    }

    private val vaultWrites = kotlinx.coroutines.sync.Mutex()
    private val stremioWrites = kotlinx.coroutines.sync.Mutex()

    /** Counts saves asked for; a retry gives way once a newer one exists, since that carries the newer position. */
    @Volatile private var saveSeq = 0L

    private suspend fun retrying(seq: Long, attempt: suspend () -> Boolean): Boolean =
        retrySave(SAVE_RETRY_WAITS_MS, stillWanted = { seq == saveSeq }, attempt = attempt)

    /** True once there is nothing more to do for it. `kept`: it waits here till then, unless it was taken back. On the main thread. */
    private suspend fun sendToStremio(w: WaitingPlace, key: String, again: Boolean, kept: Boolean = true): Boolean = stremioWrites.withLock {
        if (kept && w !in waiting) return@withLock true
        changingLibrary {
            withContext(Dispatchers.Default) { runCatching { Stremio.saveProgress(key, w.type, w.id, w.name, w.poster, w.videoId, w.offsetMs, w.durationMs, w.videos, w.point, w.t, again) } }
        }.onFailure { android.util.Log.w("HarborTV", "progress save failed: ${it.javaClass.simpleName}") }.isSuccess.also { if (it) waiting.settle(w) }
    }

    /** A LocalCwEntry and resume point (local-cw.ts, resume.ts) for the profile's own stores. */
    private fun savePrivateProgress(profile: TvProfile, p: Screen.Play, offsetMs: Long, durationMs: Long, seq: Long) {
        val w = WaitingPlace(profile.syncId, null, p.id, p.type, p.name, p.poster, p.videoId, offsetMs, durationMs, System.currentTimeMillis(), watchedPoint(p.id))
        val (season, episode) = w.numbers
        val done = (!w.series && w.finished) || (w.point != null && w.finished)
        // Shown here at once; the vault write follows and can take a moment.
        waiting.note(w)
        if (active == profile) continueWatching = (if (done) emptyList() else listOf(w.item)) + continueWatching.filter { it._id != p.id }
        if (w.marks && active == profile && meta?.id == p.id) {
            if (w.series) watchedEpisodes = watchedEpisodes + "$season:$episode" else movieWatched = true
        }
        // Only a network failure is tried again; a locked vault or a refusal would only fail again.
        GlobalScope.launch {
            var again = false
            val kept = retrying(seq) {
                val first = !again
                again = true
                waiting.ofProfile(profile.syncId).filter { it.id == w.id && it.t < w.t }.sortedBy { it.t }.all { sendToVault(it, again = true) } && sendToVault(w, again = !first)
            }
            // The model may be gone by the last try.
            if (kept && viewModelScope.isActive) followContinue()
        }
    }

    /** Past 70%, or the point the profile chose, it counts as watched (manual-watched.ts / movie-watched.ts on its Mac). */
    private val WaitingPlace.marks: Boolean get() = watched && (!series || numbers.let { it.first != null && it.second != null })

    /** True when another try would bring nothing: it is there, or can't be now. Sent `again`, it gives way to what is newer. */
    private suspend fun sendToVault(w: WaitingPlace, again: Boolean): Boolean = vaultWrites.withLock {
        if (w !in waiting) return@withLock true
        val (season, episode) = w.numbers
        val finishedMovie = !w.series && w.finished
        val cw = kotlinx.serialization.json.buildJsonObject {
            put("id", w.id); put("type", if (w.series) "series" else "movie"); put("name", w.name)
            w.poster?.let { put("poster", it) }
            put("source", "library")
            season?.let { put("season", it) }; episode?.let { put("episode", it) }
            if (w.series) put("videoId", w.videoId)
            put("positionMs", w.offsetMs); put("durationMs", w.durationMs); put("t", w.t)
        }
        val resumeKey = if (season != null && episode != null) "${w.id}|s${season}e$episode" else w.id
        val resume = kotlinx.serialization.json.buildJsonObject { put("ms", w.offsetMs); put("t", w.t) }
        var settled = true
        val ok = runCatching { vault.recordWatching(w.profile, cw, resumeKey, resume, finishedMovie, again) }
            .onFailure { settled = !it.mayPassLater(); android.util.Log.w("HarborTV", "vault write failed: ${it.forLog()}") }.getOrDefault(false)
        android.util.Log.i("HarborTV", "vault watching write ${if (ok) "sent" else "not sent"}")
        if (settled && w.marks && !alreadyWatched(w.profile, w.id, season, episode)) {
            val sent = runCatching { vault.recordWatched(w.profile, w.id, season, episode, w.t, again) }
                .onFailure { settled = !it.mayPassLater(); android.util.Log.w("HarborTV", "vault watched write failed: ${it.forLog()}") }.getOrDefault(false)
            android.util.Log.i("HarborTV", "vault watched write ${if (sent) "sent" else "not sent"}")
        }
        if (ok && settled) waiting.settle(w)
        settled
    }

    /** Whether the profile's own marks already hold this; spares a vault write every minute of the credits. */
    private fun alreadyWatched(profile: String, id: String, season: Int?, episode: Int?): Boolean {
        val marks = vault.watchedMarks(profile)
        return if (season != null && episode != null) "$id|$season|$episode" in marks.episodes else id in marks.movies
    }

    /** The open title's watched state ([watchedOf]). */
    private fun refreshWatched() {
        val (episodes, film) = meta?.let(::watchedOf) ?: (emptySet<String>() to false)
        watchedEpisodes = episodes
        movieWatched = film
    }

    /**
     * What the profile that is on has seen of a title: a show's "season:episode" keys, or whether a film
     * was watched, as the Mac decides it (context-watched-state.ts): the profile's own mark for an
     * episode, under any of the title's ids, wins either way; without one, the Stremio item's
     * watched field. A profile keeping its progress apart doesn't read the shared item:
     * those marks are the primary's.
     */
    fun watchedOf(m: Meta): Pair<Set<String>, Boolean> {
        val ids = idForms(listOfNotNull(m.id, m.imdb_id))
        val cloud = if (privateWatching) null else library.firstOrNull { it._id in ids }
        val marks = active?.let { vault.watchedMarks(it.syncId) } ?: WatchedMarks(emptySet(), emptySet(), emptySet())
        val place = lastPlace(m.type, m.id, m.imdb_id)
        if (m.type != "movie") return episodesWatched(ids, cloud, m.videos, marks, place) to false
        return emptySet<String>() to (
            ids.any { it in marks.movies } || pastPoint(place?.state, watchedPoint(m.id)) ||
                (cloud?.state?.let { it.flaggedWatched > 0 || it.timesWatched > 0 } ?: false)
            )
    }

    /** A show's watched "season:episode" keys: the profile's own marks, else the cloud item's field, or a `place` left past the chosen point. */
    private fun episodesWatched(ids: List<String>, cloud: LibItem?, videos: List<Video>, marks: WatchedMarks, place: LibItem?): Set<String> {
        val fromCloud = WatchedBits.decode(cloud?.state?.watched, videos).orEmpty()
        val past = place?.takeIf { pastPoint(it.state, watchedPoint(it._id)) }?.let { episodeOf(it, videos) }?.key
        fun mark(season: Int, episode: Int): Boolean? {
            for (id in ids) {
                val k = "$id|$season|$episode"
                if (k in marks.episodes) return true
                if (k in marks.unwatched) return false
            }
            return null
        }
        return videos.map { "${it.season}:${it.episode}" }.distinct().filter { key ->
            val (s, e) = key.split(':').map { it.toInt() }
            mark(s, e) ?: (key in fromCloud || key == past)
        }.toSet()
    }

    private val newEpisodeFinder = NewEpisodes(prefs)
    /** Episodes out since the profile last watched their show (Home's row), dismissed ones left out. */
    var newEpisodes by mutableStateOf<List<NewEpisode>>(emptyList())
        private set
    private var newEpisodesFound by mutableStateOf<List<NewEpisode>>(emptyList())

    /** Each watched or saved show's next episode due in the coming month, soonest first. */
    var comingSoon by mutableStateOf<List<NewEpisode>>(emptyList())
        private set

    /** How many new episodes a Continue Watching show has, for the count on its card. */
    fun newCount(id: String): Int = newEpisodesFound.count { it.seriesId == id }

    /** The shows the profile watched last, of all it watched: what New episodes looks at. */
    private var followed by mutableStateOf<List<LibItem>>(emptyList())
    /** Bumped when Home is read anew, and when a mark was changed: an episode may have come out, or been seen. */
    private var episodesTurn by mutableStateOf(0)

    /** Found again whenever what was watched changes: a show just watched has nothing new. */
    private fun followNewEpisodes() = viewModelScope.launch {
        androidx.compose.runtime.snapshotFlow { listOf(continueReady, continueWatching, followed, episodesTurn) }.collectLatest {
            kotlinx.coroutines.delay(800)
            if (continueReady && !kid) findNewEpisodes(continueWatching, followed)
        }
    }

    private suspend fun findNewEpisodes(going: List<LibItem>, shows: List<LibItem>) {
        val owner = active?.syncId ?: return
        val apart = privateWatching
        // What's coming: Continue Watching's shows and the library's, and those followed, whose pages are here anyway.
        val savedShows = saved.filter { it.type == "series" }.map { LibItem(_id = it.id, name = it.name, type = it.type, poster = it.poster) }
        val wanted = (going + savedShows).filter { it.type == "series" && it._id.startsWith("tt") }.distinctBy { it._id }.take(NewEpisodes.MAX_SERIES)
        val pages = showPages.of(shows, 30_000)
        val found = withContext(Dispatchers.Default) {
            val marks = vault.watchedMarks(owner)
            NewEpisodes.find(shows, pages, System.currentTimeMillis()) { item, videos ->
                episodesWatched(idForms(listOf(item._id)), item.takeUnless { apart }, videos, marks, item)
            }
        }
        if (active?.syncId != owner) return
        newEpisodesFound = found
        val gone = newEpisodeFinder.dismissed(owner)
        newEpisodes = found.filter { it.key !in gone }
        android.util.Log.i("HarborTV", "new episodes ${newEpisodes.size} of ${found.size}, ${pages.size} of ${shows.size} shows")
        val more = pages + showPages.of(wanted, 30_000)
        val soon = withContext(Dispatchers.Default) { NewEpisodes.upcoming(wanted + shows, more, System.currentTimeMillis()) }
        if (active?.syncId != owner) return
        comingSoon = soon
        android.util.Log.i("HarborTV", "coming soon ${soon.size}")
    }

    /** Takes an episode off the New episodes row for this profile. */
    fun dismissNewEpisode(ep: NewEpisode) {
        val owner = active?.syncId ?: return
        newEpisodeFinder.dismiss(owner, listOf(ep.key))
        newEpisodes = newEpisodes.filter { it.key != ep.key }
    }

    /** Continue Watching once more, from the stores as they are now. */
    private fun followContinue() { viewModelScope.launch { showContinue() } }

    /** Counts what Continue Watching was put together for: a slower one that was overtaken is not shown. */
    private var continueTurn = 0
    /** Changes on their way to the stores, by profile: the row shows them already, and reading it now would take them back. */
    private val continueHeld = HashMap<String?, Int>()

    /** `change` while the row is left alone; then it follows the stores. On the main thread. */
    private suspend fun holdingContinue(profile: String?, change: suspend () -> Unit) {
        continueHeld.merge(profile, 1, Int::plus)
        continueTurn++
        try { change() } finally {
            continueHeld.merge(profile, -1) { a, b -> (a + b).takeIf { it > 0 } }
            if (active?.syncId == profile) followContinue()
        }
    }

    /** `focused`: the card in focus, where this wasn't asked for: the row waits rather than take it away. */
    private suspend fun showContinue(focused: String? = null) {
        val p = active?.syncId
        if (continueReady && p in continueHeld) return
        val turn = ++continueTurn
        val (row, late, shows) = gatherContinue()
        if (turn != continueTurn || active?.syncId != p) return
        if (wouldLose(focused, continueWatching.map { it._id }, row.map { it._id })) {
            homeOwes = true
            // All but that card is this profile's as it is now: what waits for the row goes on.
            if (!continueReady) { followed = shows; continueReady = true }
            return
        }
        continueWatching = row
        followed = shows
        continueReady = true
        // A show whose page takes long joins the row when it is there, and holds nothing up.
        if (late.isNotEmpty()) viewModelScope.launch {
            showPages.settle(late)
            if (turn == continueTurn) showContinue(focused)
        }
    }

    /**
     * Continue Watching as the Mac shows it: the login's own titles in progress, plus the profile's
     * anime and local titles, which never reach the cloud and come only through the vault. Its tt/tmdb
     * entries stay out: the cloud already holds those, and its copy decides (the Mac hides some the
     * vault still lists). A profile keeping its watching apart has the vault's alone. What was left
     * part-way at Trakt, Simkl or PublicMetaDB joins where the profile asks for it (cwSources). A show
     * whose episode is finished goes on, waits or leaves by the profile's [ContinueRules]; a child's
     * row is what was left part-way here. Then the shows still being asked about, and the ones New
     * episodes looks at.
     */
    private suspend fun gatherContinue(): Triple<List<LibItem>, List<LibItem>, List<LibItem>> {
        val p = active
        val settings = macSettings()
        val rules = ContinueRules.of(settings, apart = settingOn("cwPerProfile", false))
        val theirs = if (kid || p == null) emptyList() else trackerPlaces(p, rules)
        val apart = privateWatching
        val from = libraryNow()
        val shown = continueWatching
        val gone = goneFromContinue(trackOwner)
        val ahead = !kid && rules.looksAhead
        val downloaded = downloadedTitle
        return withContext(Dispatchers.Default) {
            val now = System.currentTimeMillis()
            val pointOf = pointsOf(settings)
            val shelf = shelfFor(p)
            fun offCloud(id: String) = apart || !inCloud(id)
            fun going(i: LibItem) = stillGoing(i, inCloud = !offCloud(i._id), pointOf(i._id))
            val waiting = if (apart && p != null) WaitingPlaces.last(this@AppModel.waiting.ofProfile(p.syncId)).map { it.item } else emptyList()
            val own = p?.let { withPlaces(vault.privateContinue(it.syncId, finished = ahead, point = pointOf), waiting, ahead, pointOf) }.orEmpty().filter { offCloud(it._id) }
            val cloud = if (apart) emptyList() else from.filter { i ->
                shelf?.owns(i._id) != false && (going(i) || (ahead && i.type != "movie" && (!i.removed || i.temp) &&
                    ((i.state?.timeOffset ?: 0) > 0 || (rules.advances && i.finishedLately(now, pointOf(i._id))))))
            }
            val places = if (apart) waiting + p?.let { vault.privatePlaces(it.syncId) }.orEmpty() else from
            val here = oneOfEach((cloud + own).sortedByDescending { it.mtimeMs }.distinctBy { it._id }, places) { imdbOf(it) ?: it }
                .filter { rules.library || (rules.downloads && downloaded(it._id)) }
            val all = if (theirs.isEmpty()) here else TrackerPlaces.merged(here, theirs, TrackerDismissals(prefs, p!!.syncId).all) { !going(it) }
            val marks by lazy { p?.let { vault.watchedMarks(it.syncId) } ?: WatchedMarks(emptySet(), emptySet(), emptySet()) }
            val late = ArrayList<LibItem>()
            val until = now + PAGES_WAIT_MS
            val row = continueRow(all, ::going) { done ->
                val shows = done.filter { goneKey(it) !in gone }
                val pages = showPages.of(shows, (until - System.currentTimeMillis()).coerceAtLeast(0))
                shows.mapNotNull { i ->
                    val page = pages[i._id]
                    if (page == null) {
                        if (showPages.waitsFor(listOf(i))) late += i
                        // No answer: the card it had stays.
                        return@mapNotNull shown.firstOrNull { (it.upNext || it.airs != null) && it._id == i._id && it._mtime == i._mtime }
                    }
                    val seen = episodesWatched(idForms(listOf(i._id)), i.takeUnless { apart }, page.videos, marks, i)
                    val anime = i.anime || isAnime(i._id, page.genres) || i._id in animeTitles
                    rules.card(i, rules.after(i, page.videos, seen, now = now, anime = anime), now, pointOf(i._id))?.copy(anime = anime)
                }.associateBy { it._id }
            }.map { it.copy(anime = it.anime || animeId(it._id) || it._id in animeTitles) }
            Triple(row, late, NewEpisodes.followed(if (apart) places else places.filter { shelf?.owns(it._id) != false }))
        }
    }

    /** Continue Watching as a page shows it: anime apart on its own page where the profile keeps it there (animeOnlyInAnimeRoom). */
    fun continueWatching(kind: ContinueKind): List<LibItem> {
        if (kind == ContinueKind.All) return continueWatching
        if (kid || !settingOn("animeOnlyInAnimeRoom", true)) return if (kind == ContinueKind.Anime) emptyList() else continueWatching
        return continueWatching.filter { it.anime == (kind == ContinueKind.Anime) }
    }

    /** Home has neither rows nor anything to go on with; anime under way may stand on its own page. */
    val homeBare: Boolean get() = rows.isEmpty() && continueWatching(ContinueKind.Titles).isEmpty()

    /** What the episodes on these cards are called, by the show's id, where its page says. */
    suspend fun episodeNames(items: List<LibItem>): Map<String, String> {
        val shows = items.filter { it.type != "movie" }
        val pages = showPages.of(shows, 30_000)
        return shows.mapNotNull { i ->
            val videos = pages[i._id]?.videos ?: return@mapNotNull null
            val s = i.state
            val (season, episode) = if (s?.season != null && s.episode != null) s.season to s.episode else seasonEpisode(i._id, s?.video_id) ?: (null to null)
            val v = videos.firstOrNull { it.id == s?.video_id } ?: videos.firstOrNull { it.season == season && it.episode == episode }
            (v?.title ?: v?.name)?.trim()?.takeIf { it.isNotEmpty() }?.let { i._id to it }
        }.toMap()
    }

    /** The episode's own picture for a card: the next episode's always, another's where the profile prefers it (cwPreferEpisodeStill). One not out yet has none. */
    fun continuePicture(item: LibItem): String? = item.still?.takeIf { item.airs == null && (item.upNext || settingOn("cwPreferEpisodeStill", false)) }

    /** False for an episode that isn't out yet, where the profile waits for it (cwPlayUnreleased). */
    fun mayPlay(item: LibItem): Boolean {
        val at = airsAt(item) ?: return true
        return settingOn("cwPlayUnreleased", true) || at in 1..System.currentTimeMillis()
    }

    /** Whether a title is kept on this device; an app with downloads sets it, for the row that shows only those. */
    var downloadedTitle: (String) -> Boolean = { false }

    val publicMeta by lazy {
        PublicMetaDb(trackers, prefs, oneSeason = { show -> tmdbKey()?.let { Tmdb.oneSeason(it, show) } })
    }

    /** What each tracker last said, by profile and tracker ([PlacesElsewhere]). */
    internal val keptPlaces = java.util.concurrent.ConcurrentHashMap<Pair<String, String>, List<TrackerPlace>>()

    /** When each was last asked: the row is put together after every save, and the trackers needn't hear of each. */
    private val placesAskedAt = java.util.concurrent.ConcurrentHashMap<Pair<String, String>, Long>()
    private val elsewhere = PlacesElsewhere(
        viewModelScope, keptPlaces, placesAskedAt,
        ask = { profile, name ->
            withContext(Dispatchers.Default) {
                val t = Tracker.entries.firstOrNull { it.name.lowercase() == name }
                if (t != null) trackers.places(profile, t)
                else try { publicMetaPlaces(publicMeta.places(profile)) } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { null }
            }
        },
        news = { profile -> if (active?.syncId == profile) followContinue() },
    )

    /** What is known of the profile's places elsewhere. */
    private fun trackerPlaces(p: TvProfile, rules: ContinueRules): List<TrackerPlace> {
        val site = rules.publicMeta && publicMeta.session(p.syncId) != null
        return elsewhere.of(p.syncId, rules.trackers.map { it.name.lowercase() } + if (site) listOf(TrackerPlace.PUBLIC_META) else emptyList())
    }

    /** PublicMetaDB's places under the ids titles go by here, where TMDB can tell. */
    private suspend fun publicMetaPlaces(found: List<PmdbPlace>): List<TrackerPlace> {
        val key = tmdbKey()
        val names = HashMap<String, String?>()
        val gate = kotlinx.coroutines.sync.Semaphore(4)
        if (key != null) kotlinx.coroutines.coroutineScope {
            found.take(60).mapNotNull { p -> p.target.tmdb?.let(p::id) }.distinct().map { id ->
                async { id to (imdbOf(id) ?: gate.withPermit { Tmdb.imdbId(key, id) }) }
            }.forEach { val (id, tt) = it.await(); names[id] = tt }
        }
        return TrackerPlaces.publicMeta(found) { names[it] ?: imdbOf(it) }
    }

    /**
     * The trackers' part of taking a title off the row: its places stay away, and are forgotten there too
     * where the profile wants that. Nothing waits for a tracker to answer.
     */
    @OptIn(DelicateCoroutinesApi::class)
    private fun forgetAtTrackers(p: TvProfile, item: LibItem, rules: ContinueRules) {
        if (rules.trackers.isEmpty() && !rules.publicMeta) return
        val held = keptPlaces.entries.filter { it.key.first == p.syncId }.flatMap { it.value }.filter { it.item._id == item._id || item._id in it.alternates }
        TrackerDismissals(prefs, p.syncId).add(listOf(item._id) + held.flatMap { listOf(it.item._id) + it.alternates }, System.currentTimeMillis())
        if (!rules.clearsTrackers || held.isEmpty()) return
        keptPlaces.entries.filter { it.key.first == p.syncId }.forEach { e -> keptPlaces[e.key] = e.value - held.toSet() }
        GlobalScope.launch { for (h in held) if (h.tracker != null) trackers.forget(p.syncId, h) else h.place?.let { publicMeta.dismiss(p.syncId, it) } }
    }

    /** Tells PublicMetaDB how far this playback is, when the profile is connected there and has that on; null otherwise. */
    @OptIn(DelicateCoroutinesApi::class)
    fun placeKeeper(p: Screen.Play): PlaceKeeper? {
        val owner = active?.syncId ?: return null
        if (!settingOn("publicmetadbScrobbleEnabled", true) || publicMeta.session(owner) == null) return null
        val episode = if (p.type == "movie") null else seasonEpisode(p.id, p.videoId) ?: return null
        val target = GlobalScope.async { runCatching { publicMeta.target(p.id, p.type, metaFor(p.id)?.imdb_id, episode) }.getOrNull() }
        return PlaceKeeper(watchedPoint(p.id)) { pos, dur, watched ->
            GlobalScope.launch { target.await()?.let { publicMeta.left(owner, it, pos, dur, watched) } }
        }
    }

    private val caughtUp = HashSet<String>()

    /** What couldn't be sent when it was watched goes out once a launch. */
    @OptIn(DelicateCoroutinesApi::class)
    private fun catchUpPlaces() {
        val owner = active?.syncId ?: return
        if (publicMeta.session(owner) != null && caughtUp.add(owner)) GlobalScope.launch { publicMeta.catchUp(owner) }
    }

    private val showPages = ShowPages(viewModelScope) { detailsOf("series", it._id, it.name) }

    // A show taken off the row between two episodes has no place that could be forgotten, in Stremio
    // or anywhere: this TV remembers it, until the show is played again.
    private fun goneKey(i: LibItem) = "${i._id}|${NewEpisodes.lastWatchedMs(i) ?: 0L}"
    private fun goneName(owner: String) = "continueGone.$owner"
    private fun goneFromContinue(owner: String): Set<String> = prefs.getString(goneName(owner), null)?.split('\n')?.toSet().orEmpty()
    private fun leaveContinue(owner: String, i: LibItem) {
        val next = (goneFromContinue(owner) + goneKey(i)).toList().takeLast(200)
        prefs.edit().putString(goneName(owner), next.joinToString("\n")).apply()
    }

    /** Whether [continueWatching] is the active profile's, loaded: only then does the launcher's row follow it. */
    private var continueReady by mutableStateOf(false)

    /** The launcher's Play Next row follows Continue Watching; a profile with a PIN shows nothing there, as on the Mac's Dock menu. */
    private fun followContinueOnLauncher() = viewModelScope.launch {
        androidx.compose.runtime.snapshotFlow { continueWatching to (active?.let { pins.has(it.syncId) } == true) }.collectLatest { (list, pinned) ->
            kotlinx.coroutines.delay(1_500)
            if (!continueReady) return@collectLatest
            val locked = kid || pinned
            host.publishContinue(if (locked) emptyList() else list.outBy(System.currentTimeMillis()))
        }
    }

    init { followContinueOnLauncher(); followNewEpisodes(); followArt(); keepHome() }

    /**
     * A title the library keeps by another catalog's id gets its IMDb id (or its own pictures)
     * looked up once, so its card shows its logo and the stage its backdrop like any other.
     */
    private fun followArt() = viewModelScope.launch {
        androidx.compose.runtime.snapshotFlow {
            continueWatching.map { Triple(it.type, it._id, it.name) } +
                (newEpisodes + comingSoon).map { Triple("series", it.seriesId, it.seriesName) }
        }.collectLatest { titles ->
            for ((type, id, name) in titles.distinctBy { it.second }) {
                if (id.substringBefore(':').startsWith("tt") || id in Arts) continue
                withContext(Dispatchers.IO) { artOf(type, id, name) }?.let { Arts[id] = it }
            }
        }
    }

    private suspend fun artOf(type: String, id: String, name: String): Art? {
        tmdbKey()?.let { key -> runCatching { Tmdb.imdbId(key, id) }.getOrNull()?.let { return Art(it, null, null) } }
        val m = runCatching { detailsOf(type, id, name) }.getOrNull() ?: return null
        val tt = m.imdb_id?.takeIf { it.startsWith("tt") } ?: m.id.substringBefore(':').takeIf { it.startsWith("tt") }
        return Art(tt, m.background, m.logo).takeIf { tt != null || m.background != null }
    }

    /** A title the launcher's row asked for, held until a profile is in. */
    private var pendingLink: TitleLink? = null

    fun openLink(link: TitleLink?) {
        pendingLink = link ?: return
        takeLink()
    }

    /** Opens the held title's page over Home, once there is a profile and a Home to go back to. */
    private fun takeLink() {
        val l = pendingLink ?: return
        if (stack.firstOrNull() != Screen.Home) return
        pendingLink = null
        // A link from the TV's home screen may be any title: a kid profile opens none from outside.
        if (kid) return
        while (stack.size > 1) stack.removeAt(stack.lastIndex)
        openDetail(Screen.Detail(l.type, l.id, l.name, null, l.videoId))
    }

    /** The hold menu open over the page, if any. */
    var menu by mutableStateOf<OpenMenu?>(null)

    /** Whether a film counts as watched for this profile: its own mark, else Stremio's (as [refreshWatched]). */
    fun filmWatched(id: String): Boolean = filmsWatched()(id)

    /** [filmWatched] for many films, with the profile's marks and places opened once for all of them. */
    fun filmsWatched(): (String) -> Boolean {
        val me = active?.syncId
        val marks by lazy { me?.let { vault.watchedMarks(it).movies }.orEmpty() }
        val places by lazy { me?.let(vault::privatePlaces).orEmpty() }
        return { id ->
            id in marks || pastPoint((libraryItem("movie", id) ?: findItem(places, "movie", listOf(id)))?.state, watchedPoint(id)) ||
                !privateWatching && library.firstOrNull { it._id == id }?.state?.let { it.flaggedWatched > 0 || it.timesWatched > 0 } ?: false
        }
    }

    /**
     * Takes a title off Continue Watching, as the Mac's dismissal does: a profile keeping its
     * progress apart (and anime or local titles, which never reach the cloud) records a
     * dismissal in its vault; otherwise the cloud item forgets its place and keeps its history.
     */
    fun removeFromContinue(item: LibItem) {
        val write = leaving(item)
        viewModelScope.launch { write() }
    }

    /** [removeFromContinue] for a show by any of its ids; false when it couldn't be kept, or another profile is on. */
    suspend fun leaveContinue(by: TvProfile, ids: Set<String>): Boolean {
        if (active?.syncId != by.syncId) return false
        return continueWatching.filter { it._id in ids }.map(::leaving).map { it() }.all { it }
    }

    /** Whether the active profile's history is kept in Stremio; otherwise it is its own record. */
    val hasStremioLogin: Boolean get() = active != null && !privateWatching

    /**
     * Takes a title out of the active profile's history, with every place in it: from Stremio where the history is
     * kept there, from the account and from Continue Watching. `ids`: the others it is known by. False where it
     * couldn't be. On the main thread.
     */
    suspend fun forgetHistory(title: Meta, ids: List<String>): Boolean {
        val profile = active ?: return false
        val key = activeKey.takeIf { hasStremioLogin }
        val every = idForms((listOf(title.id) + ids + listOfNotNull(title.imdb_id, metaFor(title.id)?.imdb_id)).distinct())
        fun same(i: LibItem) = i._id in every && (i.type == "movie") == (title.type == "movie")
        val cards = continueWatching.filter(::same)
        val rules = ContinueRules.of(macSettings(), apart = settingOn("cwPerProfile", false))
        // One not sent yet would put the place back.
        val unsent = waiting.take(profile.syncId, key?.let { sourceOf(profile) }) { it.id in every && it.series == (title.type != "movie") }
        if (unsent.isNotEmpty()) saveSeq++
        var done = false
        holdingContinue(profile.syncId) {
            done = try {
                // It may be there under its other number too.
                if (key != null) for (id in listOf(title.id) + library.filter { it._id != title.id && same(it) && it.state != null }.map { it._id })
                    stremioWrites.withLock { changingLibrary { Stremio.clearHistory(key, id) } }
                // Places in anime and in episodes are on the account whichever way the history is kept.
                val sealed = try {
                    vaultWrites.withLock { vault.recordCleared(profile.syncId, every) }
                } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { false }
                sealed || key != null
            } catch (e: kotlinx.coroutines.CancellationException) {
                waiting.putBack(unsent)
                throw e
            } catch (e: Exception) {
                android.util.Log.w("HarborTV", "history not cleared: ${e.javaClass.simpleName}")
                false
            }
            if (!done) {
                waiting.putBack(unsent)
                return@holdingContinue
            }
            cards.forEach { forgetAtTrackers(profile, it, rules) }
            if (active?.syncId == profile.syncId) continueWatching = continueWatching.filterNot(::same)
            if (key != null && activeKey == key) readLibrary()
        }
        return done
    }

    private fun leaving(item: LibItem): suspend () -> Boolean {
        continueWatching = continueWatching.filter { it._id != item._id }
        // Who and what this is for are fixed now: the write suspends, and the profile may be switched meanwhile.
        val profile = active
        val key = activeKey
        val apart = privateWatching
        val owner = trackOwner
        val rules = ContinueRules.of(macSettings(), apart = settingOn("cwPerProfile", false))
        return {
            var kept = false
            holdingContinue(profile?.syncId) {
                if (profile != null) forgetAtTrackers(profile, item, rules)
                runCatching { kept = dropFromContinue(item, profile, key, apart, owner) }
                    .onFailure { android.util.Log.w("HarborTV", "continue watching removal failed: ${it.forLog()}") }
            }
            kept
        }
    }

    /** The write behind [removeFromContinue]: the vault's dismissal or the cloud item forgetting its place. */
    private suspend fun dropFromContinue(item: LibItem, profile: TvProfile?, key: String?, privateWatching: Boolean, owner: String): Boolean {
        val offCloud = !item._id.startsWith("tt") && !item._id.startsWith("tmdb:")
        if (profile != null && (privateWatching || offCloud)) {
            waiting.drop(profile.syncId, null, item._id)
            return vault.recordDismissed(profile.syncId, listOf(item._id), item.state?.video_id).also { if (!it) android.util.Log.w("HarborTV", "dismissal not sealed") }
        } else if (item.upNext || item.airs != null) {
            leaveContinue(owner, item)
        } else if (key != null) {
            profile?.let { waiting.drop(null, sourceOf(it), item._id) }
            stremioWrites.withLock { changingLibrary { Stremio.clearProgress(key, item._id) } }
            if (activeKey == key) readLibrary()
        }
        return true
    }

    /**
     * A film, or one episode, marked watched or not (the Mac's Mark as watched). The profile's
     * own marks, which win on every device, take it when the vault is open; the cloud's tick
     * follows unless the profile keeps its watching apart. Anime ids stay off the cloud, as on
     * the Mac.
     */
    fun setWatched(type: String, id: String, name: String, poster: String?, season: Int?, episode: Int?, on: Boolean) {
        val open = meta?.takeIf { it.id == id || it.imdb_id == id }
        val m = Meta(id = id, type = type, name = name, poster = poster, imdb_id = open?.imdb_id, videos = open?.videos.orEmpty())
        val write = marking(active, m, if (season != null && episode != null) listOf(season to episode) else emptyList(), on)
        viewModelScope.launch { write() }
    }

    /**
     * [setWatched] for a film (no episodes) or any number of a show's episodes: each place that keeps
     * the marks gets all of them in one write, under the title's own id. They are `by`'s, whoever is on
     * by now or by the time it is through. False when no place took them. On the main thread.
     */
    suspend fun keepWatched(by: TvProfile, m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): Boolean =
        m.type != "movie" && episodes.isEmpty() || marking(by, m, episodes, on)()

    /** What is on screen follows at once, and who and what it is for are fixed; the writes are handed back. */
    private fun marking(profile: TvProfile?, m: Meta, episodes: List<Pair<Int, Int>>, on: Boolean): suspend () -> Boolean {
        val id = m.id
        val here = active?.syncId == profile?.syncId
        if (here && meta?.let { it.id == id || it.imdb_id == id } == true) {
            val keys = episodes.map { (s, e) -> "$s:$e" }.toSet()
            if (episodes.isEmpty()) movieWatched = on else watchedEpisodes = if (on) watchedEpisodes + keys else watchedEpisodes - keys
        }
        // A card built from saved progress alone outlives the mark, so a title marked watched
        // leaves Continue Watching here, whichever menu marked it: a film always, a series when
        // the saved place is one of these episodes (another episode's place is still worth resuming).
        val row = if (!on) emptyList() else if (here) continueWatching else vault.privatePlaces(profile!!.syncId).filter { it.inProgress(null) }
        val card = row.firstOrNull { it._id == id && (episodes.isEmpty() || seasonEpisode(id, it.state?.video_id) in episodes) }
        if (here && card != null) continueWatching = continueWatching.filter { it._id != id }
        val key = if (here) activeKey else vault.stremioKey(sourceOf(profile!!))
        val apart = if (here) privateWatching else key == null || watchesApart(profile!!, profiles, settingsOf(profile.syncId))
        val owner = profile?.syncId ?: trackOwner
        val cloud = !apart && id.startsWith("tt") && key != null
        val rules = ContinueRules.of(macSettings(), apart = settingOn("cwPerProfile", false))
        // Made by hand, a mark is told whenever the profile is connected; the switch is about playback.
        if (profile != null && publicMeta.session(profile.syncId) != null) {
            @OptIn(DelicateCoroutinesApi::class)
            GlobalScope.launch { publicMeta.mark(profile.syncId, id, m.type, m.imdb_id, episodes, on) }
        }
        if (on && profile != null) ScrobbleTarget.marked(m, episodes).takeIf { it.isNotEmpty() }?.let { all ->
            @OptIn(DelicateCoroutinesApi::class)
            GlobalScope.launch { tellMarks(profile.syncId, all) }
        }
        return {
            var took = false
            // The list is rebuilt whether or not a write got through: the card already left it, and it follows the stores as they are.
            holdingContinue(profile?.syncId) { writeThenRefresh(
                write = {
                    // Its place at a tracker would put the card straight back.
                    if (here && profile != null && card?.from != null) forgetAtTrackers(profile, card, rules)
                    if (profile != null) {
                        took = try { vault.recordMarks(profile.syncId, id, episodes, on, listOfNotNull(m.imdb_id)) }
                        catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { false }
                        if (!took) android.util.Log.w("HarborTV", "watched mark not sealed")
                    }
                    if (cloud) {
                        changingLibrary {
                            if (episodes.isEmpty()) Stremio.setMovieWatched(key!!, id, m.name, m.poster, on)
                            else Stremio.setEpisodesWatched(key!!, id, m.name, m.poster, m.videos.ifEmpty { detailsOf(m.type, id, m.name).videos }, episodes, on)
                        }
                        took = true
                        if (activeKey == key) readLibrary()
                    } else if (card != null && !card.upNext) dropFromContinue(card, profile, key, apart, owner)
                },
                refresh = {
                    episodesTurn++
                    if (meta?.let { it.id == id || it.imdb_id == id } == true) refreshWatched()
                },
                onFailure = { android.util.Log.w("HarborTV", "watched mark failed: ${it.forLog()}") },
            ) }
            took
        }
    }

    /** Where playback resumes from: the profile's own progress when it keeps it apart. */
    fun libraryItem(type: String, vararg ids: String?): LibItem? {
        val known = ids.filterNotNull().distinct()
        val own = ownPlace(type, known)
        // A tracker's place is on the row only where it is newer; in the same video ours is still the one to the second.
        val there = trackerPlace(type, known) ?: return own
        return own?.takeIf { goesOn(it) && holdsPlaceIn(it, there._id, there.state?.video_id ?: there._id) } ?: there
    }

    private fun trackerPlace(type: String, known: List<String>): LibItem? =
        findItem(continueWatching.filter { it.from != null && !it.upNext && it.airs == null }, type, known)

    /** Where this profile left a title here or on another Loaf. A tracker knows only a share, of a length that is guessed. */
    private fun ownPlace(type: String, known: List<String>): LibItem? {
        val apart = privateWatching
        (if (apart) null else findItem(libraryNow(), type, known))?.let { return it }
        findItem(continueWatching.filter { it.from == null && !it.upNext && it.airs == null }, type, known)?.let { return it }
        // Off the row for a tracker's newer one, it is still where it was kept.
        val p = active?.syncId ?: return null
        // After a start without a connection the row isn't there yet.
        if (apart) findItem(WaitingPlaces.last(waiting.ofProfile(p)).map { it.item }, type, known)?.let { return it }
        if (trackerPlace(type, known) == null) return null
        val kept = WaitingPlaces.last(waiting.ofProfile(p)).map { it.item } + vault.privateContinue(p) { watchedPoint(it) }
        return findItem(kept.filter { apart || !inCloud(it._id) }, type, known)
    }

    private fun goesOn(i: LibItem): Boolean =
        (i.state?.timeOffset ?: 0) > 0 && !positionFinished(i.state?.timeOffset ?: 0, i.state?.duration ?: 0, watchedPoint(i._id))

    /** Where the profile last was in a title, finished or not: past the end of Continue Watching too. */
    fun lastPlace(type: String, vararg ids: String?): LibItem? = libraryItem(type, *ids)
        ?: active?.let { findItem(vault.privatePlaces(it.syncId), type, ids.filterNotNull().distinct()) }

    /** The title's saved place, while it is one to carry on from. */
    fun partWay(m: Meta): LibItem? = libraryItem(m.type, m.id, m.imdb_id)?.takeIf { it.inProgress(watchedPoint(it._id)) }

    /** The saved place in the video about to play, by any id its title goes by; 0 without one, or when that is past the chosen point. */
    fun placeIn(p: Screen.Play, m: Meta? = metaFor(p.id)): Long {
        val known = listOfNotNull(p.id, m?.id, m?.imdb_id).distinct()
        val own = ownPlace(p.type, known)
        val there = trackerPlace(p.type, known)
        val item = listOfNotNull(own, there).firstOrNull { goesOn(it) && holdsPlace(it, p, m) } ?: own ?: there ?: return 0L
        if (pastPoint(item.state, watchedPoint(item._id))) return 0L
        return item.state?.timeOffset?.takeIf { it > 0 && holdsPlace(item, p, m) } ?: 0L
    }

    private fun holdsPlace(item: LibItem, p: Screen.Play, m: Meta?): Boolean =
        m?.videos?.firstOrNull { it.id == p.videoId }?.let { holdsPlaceIn(item, p.id, it) } ?: holdsPlaceIn(item, p.id, p.videoId)

    /** The tracker's place in the video about to play, where it told only a share of it; playback begun there is put right by [GuessedStart]. */
    fun guessedPlace(p: Screen.Play, m: Meta? = metaFor(p.id)): GuessedPlace? {
        val item = trackerPlace(p.type, listOfNotNull(p.id, m?.id, m?.imdb_id).distinct())?.takeIf { goesOn(it) && holdsPlace(it, p, m) }
        return item?.let(GuessedPlace::of)
    }

    /** The id what plays from a title's page is kept under ([playId]). */
    fun playIdOf(d: Screen.Detail, videoId: String): String =
        playId(d.id, metaFor(d.id)?.let { m -> listOf(m.imdb_id, m.id).firstOrNull { it?.startsWith("tt") == true } } ?: videoId)

    /**
     * What a profile sharing a Stremio login sees of it (profile-library.ts on the Mac): its
     * own record for a title decides; without one, a title another sharer added is theirs and
     * an untagged one is the login holder's. Null for a profile with a login to itself. Without
     * the vault key there are no records, so the holder keeps the library and the others
     * start empty, until this TV is unlocked.
     */
    private class Shelf(val owns: (String) -> Boolean, val privateWatching: Boolean, val separate: Boolean = true)

    private fun shelfFor(p: TvProfile?): Shelf? {
        p ?: return null
        // Without a Stremio login everything is the profile's own, kept by Loaf.
        if (activeKey == null) return Shelf({ true }, true)
        val source = sourceOf(p)
        val sharers = profiles.filter { it.syncId != p.syncId && sourceOf(it) == source }
        if (sharers.isEmpty()) return null
        val settings = settingsOf(p.syncId)
        val apart = watchesApart(p, profiles, settings)
        // One library for everyone on the login, where the profile has it so (libraryPerProfile).
        if (!librariesSeparate(settings)) return Shelf({ true }, apart, separate = false)
        val mine = vault.owners(p.syncId)
        val theirs = sharers.map { vault.owners(it.syncId) }
        val owns = { id: String ->
            mine[id]?.on ?: if (theirs.any { it[id]?.on == true }) false else p.syncId == source
        }
        return Shelf(owns, apart)
    }

    companion object {
        /** How an app's activity makes its model. `host` is asked for once, with the model. */
        fun factory(app: Application, host: () -> AppHost): ViewModelProvider.Factory =
            viewModelFactory { initializer { AppModel(app, host()) } }
    }
}

/** The settings Continue Watching is put together by. */
private val CONTINUE_FIELDS = setOf(
    "cwSources", "cwAdvanceNext", "cwHideCaughtUp", "animeCwEnd", "cwPerProfile", "libraryPerProfile",
)

/** Episodes in a row, with no press of the remote, before the player asks whether anyone is still watching. */
const val STILL_WATCHING_AFTER = 3
