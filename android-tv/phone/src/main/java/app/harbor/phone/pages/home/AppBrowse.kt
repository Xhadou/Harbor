package app.harbor.phone.pages.home

import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.base.tr
import app.harbor.core.browse.SeenTitles
import app.harbor.core.browse.TasteBook
import app.harbor.core.browse.TasteDesk
import app.harbor.core.data.BundledLists
import app.harbor.core.home.KnownIds
import app.harbor.core.home.ProfileTrackers
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.KidsGate
import app.harbor.core.library.MyCollections
import app.harbor.core.library.OtherIds
import app.harbor.core.library.TitleCollection
import app.harbor.core.library.Viewer
import app.harbor.core.titles.releasedEpisodes
import app.harbor.phone.base.CollectionMark
import app.harbor.phone.base.Feed
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneStore
import app.harbor.phone.base.ProfileParts
import app.harbor.phone.base.Reach
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.base.settingsNow
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.PlayShown
import app.harbor.phone.look.Says
import app.harbor.phone.look.isMovie
import app.harbor.phone.look.titleMenu as menuOf
import app.harbor.phone.pages.discover.BrowseDesk
import app.harbor.phone.pages.library.CollectionKeeper
import app.harbor.phone.pages.title.SagaKeeper
import app.harbor.tv.AppModel
import app.harbor.tv.ContinueKind
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.NewEpisode
import app.harbor.tv.Place
import app.harbor.tv.Stremio
import app.harbor.tv.Tracker
import app.harbor.tv.Video
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * Home and Discover joined to the model, for the profile it is made for. Everything runs in the profile's own scope,
 * which ends as another comes in; what is asked of the model is checked against who is on.
 */
class AppBrowse(private val mine: ProfileParts) : BrowseHost {
    private val app: AppModel get() = mine.app
    private val way: Way get() = mine.all.way
    private val profile = mine.profile.syncId
    private val here: Boolean get() = app.active?.syncId == profile

    /** What stays on this phone; the pages of the library use the same. */
    val store = PhoneStore(File(mine.all.context.filesDir, "kept"))
    val kept = CollectionKeeper(store.local, profile) { ownChanged() }
    override val collections get() = kept.collections
    override val collectionRows get() = kept.rows
    override val access = ProfileTrackers(app.trackers, profile)
    override val taste = TasteDesk(store, mine.scope)
    override var ids = KnownIds(store, OtherIds(app.keyInUse(TMDB)))
        private set
    override val lists: BundledLists get() = mine.all.lists
    override val settings: JsonObject? get() = app.settingsNow

    private val doc = HomeDoc(mine.all.scope, { app.addonNames; app.vault.home(profile) }, { app.vault.writeHome(profile, it) }) {
        if (here) Says.say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
    }
    private var seen by mutableStateOf(SeenTitles())
    /** Goes up as a card marks something watched or not. */
    var marked by mutableIntStateOf(0)
        private set
    private val keeper = BrowseKeeper { BrowseSession(it, mine.scope, this, store, store.people) }
    val desk: BrowseDesk get() = keeper.session ?: none
    private val none = BrowseDesk()

    /** All that Home and Discover hang on. Null once another profile is on: nothing of that one gets in here. */
    private fun read(): BrowseInputs? {
        val p = app.active?.takeIf { it.syncId == profile } ?: return null
        return BrowseInputs(
            profile, Viewer.of(p).kidAge, app.keyInUse(TMDB), app.settingsNow, mine.all.collection.takeIf { mine.addonsRead }, doc.now,
            listOf(access.username(Tracker.Trakt), access.username(Tracker.Simkl)), mine.trackers.filmsFrom, mine.trackers.animeFrom, seen,
        )
    }

    private fun gate(): KidsGate? = keeper.session?.takeIf { it.kid }?.gate

    /** What was watched or begun, here or in the Stremio account, by every id known. */
    private fun whatWasSeen(): SeenTitles {
        val marks = app.vault.watchedMarks(profile)
        val kept = app.vault.privatePlaces(profile) + app.accountHistory
        val places = kept + app.continueWatching
        finished = finishedOf(kept, app::watchedPoint)
        watchedLast = historyOf(places)
        val all = marks.movies + marks.episodes.map { it.substringBefore('|') } + places.map { it._id }
        return SeenTitles(all + ids.others(all), places.map { it.name }.filterTo(HashSet()) { it.isNotBlank() })
    }

    @Volatile private var finished = emptyList<Meta>()
    override fun finished(): List<Meta> = if (here) finished else emptyList()

    @Volatile private var watchedLast = emptyList<Meta>()
    override fun history(): List<Meta> = if (here) watchedLast else emptyList()

    /** The model opens the profile's marks to answer: once for all films asked about together. What it said holds until something changes. */
    private inner class Films {
        private val said = HashMap<String, Boolean>()
        private var asks: (String) -> Boolean = { false }
        private var since = 0L
        fun seen(id: String): Boolean = said.getOrPut(id) {
            val now = System.nanoTime()
            if (since == 0L || now - since > 2_000_000_000) { asks = app.filmsWatched(); since = now }
            asks(id)
        }
    }
    private val films by derivedStateOf { app.active; app.continueWatching; app.saved; app.addonNames; marked; app.settingsNow; Films() }
    fun filmSeen(id: String): Boolean = here && films.seen(id)
    override fun watched(m: Meta): Boolean = m.isMovie && listOfNotNull(m.id, m.imdb_id, ids.of(m.id)).distinct().any(::filmSeen)

    override val held: Set<String> get() = listOf(Place.Movies, Place.Shows, Place.Anime).filter { !app.shown(it) }.mapNotNullTo(HashSet()) { it.lockKey }
    override fun change(key: String, value: JsonElement) { if (here) app.setSetting(key to value) }
    override fun arrangeHome(edit: (JsonObject) -> JsonObject) { if (here && !app.kid) doc.change(edit) }

    override suspend fun filmRows() = mine.trackers.filmRows()
    override suspend fun animeSession(t: Tracker) = mine.trackers.animeSession(t)

    override suspend fun again(): BrowseInputs? {
        mine.all.readAddons()
        return read()?.takeIf(keeper::had)
    }

    private fun ownChanged() { keeper.session?.ownChanged() }

    // ------------------------------------------------------------ what goes on

    /** The titles of a child's row that its age may see; null until that is known. */
    private var forChild by mutableStateOf<Set<String>?>(null)

    /** What the episodes on the cards are called, by show. */
    private var episodes by mutableStateOf(emptyMap<String, String>())

    private fun items(feed: Feed?): List<LibItem> = when {
        !here -> emptyList()
        app.kid -> app.continueWatching.filter { it._id in forChild.orEmpty() }
        feed == null -> app.continueWatching(ContinueKind.Titles)
        feed == Feed.Anime -> app.continueWatching(ContinueKind.Anime)
        feed == Feed.Shows -> app.continueWatching.filter { it.type != "movie" && !it.anime }.take(16)
        else -> emptyList()
    }

    override fun going(feed: Feed?): List<PlayShown> = System.currentTimeMillis().let { now -> items(feed).map { ContinueCards.shown(it, app.continuePicture(it), now, episodes[it._id]) } }
    override fun newEpisodes(): List<PlayShown> = if (here && !app.kid && app.settingOn("homeNewEpisodes", false)) app.newEpisodes.map(ContinueCards::shown) else emptyList()

    private fun item(p: PlayShown): LibItem? = if (here) app.continueWatching.firstOrNull { ContinueCards.source(it) == p.source } else null
    private fun episode(p: PlayShown): NewEpisode? = if (here) app.newEpisodes.firstOrNull { ContinueCards.source(it) == p.source } else null

    override fun resume(item: PlayShown) { item(item)?.let(deeds::resume) ?: episode(item)?.let(deeds::play) }
    override fun menu(item: PlayShown): List<MenuItem> =
        item(item)?.let { ContinueCards.menu(it, deeds) } ?: episode(item)?.let { ContinueCards.menu(it, app.newEpisodes, deeds) }.orEmpty()

    private val deeds = object : ContinueCards.Deeds {
        override fun mayPlay(item: LibItem) = app.mayPlay(item)

        private fun request(item: LibItem) =
            SourcesRequest(ContinueCards.title(item), ContinueCards.videoId(item), ContinueCards.episode(item), ContinueCards.startMs(item, app.settingOn("resumePlayback", true)))

        /** What waits for its day opens its page. */
        override fun resume(item: LibItem) { if (mayPlay(item)) way.launch(request(item)) else open(item) }
        override fun sources(item: LibItem) { way.sources = request(item) }
        override fun open(item: LibItem) = way.open(Page.Title(ContinueCards.title(item), ContinueCards.videoId(item).takeIf { it != item._id }), ContinueCards.source(item))
        override fun remove(item: LibItem) { if (here) app.removeFromContinue(item) }

        override fun play(e: NewEpisode) {
            way.launch(SourcesRequest(ContinueCards.title(e), e.videoId, Video(id = e.videoId, title = e.title, season = e.season, episode = e.episode, thumbnail = e.still)))
        }
        override fun open(e: NewEpisode) = way.open(Page.Title(ContinueCards.title(e), e.videoId), ContinueCards.source(e))
        override fun dismiss(all: List<NewEpisode>) { if (here) all.toList().forEach(app::dismissNewEpisode) }
        override fun titleMenu(title: Meta) = menuOf(title, mine.cards, plays = false)
        override fun trailer(title: Meta) = titleMenu(title).firstOrNull { it is MenuItem.Deed && it.symbol == "film" }
    }

    // ------------------------------------------------------------ what a card has done

    private val shows = mutableStateMapOf<String, Boolean>()
    private val askedAt = HashMap<String, Long>()

    private fun joinCards() {
        val cards = mine.cards
        cards.pictures = TitleLooks(store.local, mine.scope, { app.keyInUse(TMDB) }, { keeper.session }) { t -> quietly { whole(t) } }
        cards.filmSeen = ::filmSeen
        cards.otherId = { ids.of(it) }
        cards.resolved = { ids.resolved(it) }
        cards.saved = { t, on -> if (on) taste.note(t, TasteBook.Kind.WATCHLIST) }
        cards.marked = { marked++ }
        cards.marksShow = ::markShow
        cards.showSeen = { t -> askSeen(t); shows[t.id] == true }
        cards.marks = { t -> kept.version; collections.all.map { c -> CollectionMark(c.id, c.name, names(t).any(c::contains)) } }
        cards.puts = ::put
    }

    private fun names(t: Meta) = listOfNotNull(t.id, t.imdb_id, ids.of(t.id)).distinct()

    private suspend fun whole(t: Meta): Meta = ids.resolved(t).let { app.titleMeta(mine.all.addons, it.type, it.id, it.name) }

    /** Goes on when another profile comes in meanwhile: it is written for this one, and only said while this one is on. */
    private fun markShow(t: Meta, on: Boolean) {
        mine.all.scope.launch {
            val done = quietly { mine.titles.watching.allReleased(whole(t), on) }
            if (!here) return@launch
            if (done == null) return@launch Says.say(tr("Couldn't save. Check your internet connection and try again."), "exclamationmark.triangle")
            shows[t.id] = on
            Says.say(if (on) tr("Marked as watched") else tr("Marked as unwatched"), if (on) "eye" else "eye.slash")
        }
    }

    /** Whether all of a show that is out was watched, for its menu: found out while the menu is looked at, at most every 15 seconds. */
    private fun askSeen(t: Meta) {
        val now = System.currentTimeMillis()
        if (t.isMovie || now - (askedAt[t.id] ?: 0) < 15_000) return
        askedAt[t.id] = now
        mine.scope.launch {
            val all = quietly {
                val m = whole(t)
                val out = releasedEpisodes(m.videos, now)
                val seen = app.watchedOf(m).first
                out.isNotEmpty() && out.all { "${it.season}:${it.episode}" in seen }
            } ?: return@launch
            if (here) shows[t.id] = all
        }
    }

    private fun put(t: Meta, collection: String, on: Boolean) {
        val name = collections.collection(collection)?.name.orEmpty()
        try {
            if (on) collections.add(TitleCollection.Item.of(t), collection) else names(t).forEach { collections.remove(it, collection) }
            kept.changed()
            Says.say(if (on) tr("Added to \"{name}\"", "name" to name) else tr("Removed from \"{name}\"", "name" to name), "rectangle.stack")
        } catch (e: MyCollections.Refused) {
            Says.say(why(e.failure), "exclamationmark.triangle")
        }
    }

    /** A film series kept as a collection of its own, from its page. */
    val sagas = object : SagaKeeper {
        override fun has(name: String): Boolean { kept.version; return collections.all.any { it.name == name } }
        override fun keep(name: String, films: List<Meta>) = try {
            collections.create(name, films.map(TitleCollection.Item::of))
            kept.changed()
            Says.say(tr("Saved to your collections."), "rectangle.stack")
        } catch (e: MyCollections.Refused) {
            Says.say(why(e.failure), "exclamationmark.triangle")
        }
    }

    private fun why(f: MyCollections.Failure): String = when (f) {
        MyCollections.Failure.unreadable -> tr("Your collections couldn't be read, so nothing was changed.")
        MyCollections.Failure.missing -> tr("This collection is no longer here.")
        MyCollections.Failure.full -> tr("It is full. Take something out first.")
        MyCollections.Failure.invalid -> tr("Give it a name first.")
        MyCollections.Failure.pageFull -> tr("This page already has {n} collections as rows.", "n" to CollectionRows.most)
    }

    private suspend fun <T> quietly(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    // Last: its collectors begin at once, and need everything above.
    init {
        taste.enter(profile)
        joinCards()
        mine.scope.launch { snapshotFlow { read() }.collect { if (it != null) keeper.take(it) } }
        mine.scope.launch { snapshotFlow { app.keyInUse(TMDB) }.drop(1).collect { ids = KnownIds(store, OtherIds(it)) } }
        mine.scope.launch {
            snapshotFlow { listOf(app.continueWatching, app.saved, marked, app.accountHistory) }.collectLatest {
                delay(300)
                seen = withContext(Dispatchers.Default) { whatWasSeen() }
                // A title watched again changes what came last, though not what was seen.
                keeper.session?.readBecause()
            }
        }
        mine.scope.launch {
            snapshotFlow { app.continueWatching to gate() }.collectLatest { (all, gate) -> forChild = if (gate == null) emptySet() else gate.allowedItems(all).mapTo(HashSet()) { it._id } }
        }
        // A lock put on or lifted changes what the row may be about.
        mine.scope.launch { snapshotFlow { held }.drop(1).collect { keeper.session?.readBecause() } }
        // One that couldn't be read for want of a network is asked for again when it is back.
        mine.scope.launch { snapshotFlow { Reach.returns }.drop(1).collect { keeper.session?.readBecause() } }
        // The page comes first.
        mine.scope.launch { snapshotFlow { app.continueWatching }.collectLatest { delay(500); episodes = app.episodeNames(it) } }
        // The network is back: only what couldn't be had is asked for again.
        mine.scope.launch { snapshotFlow { Reach.returns }.drop(1).collect { if (keeper.session?.home?.state?.value?.let { it.failed || it.settled && it.content.isEmpty } == true) keeper.session?.reloadHome() } }
    }

    /** The profile leaves: what it liked is written down. */
    fun close() = taste.flush()

    private companion object { const val TMDB = "tmdbKey" }
}

/** What was seen to its end, the newest first. */
internal fun finishedOf(places: List<LibItem>, point: (String) -> Double?): List<Meta> =
    places.distinctBy { it._id }.filter { i ->
        val s = i.state ?: return@filter false
        s.flaggedWatched > 0 || s.timesWatched > 0 || s.duration > 0 && s.timeOffset.toDouble() / s.duration >= (point(i._id) ?: 0.9)
    }.sortedByDescending { it.state?.lastWatched?.ifBlank { null } ?: it._mtime }.map { Meta(id = it._id, type = it.type, name = it.name) }

/** What was watched or begun, the newest first. */
internal fun historyOf(places: List<LibItem>): List<Meta> =
    places.filter { i -> i.state?.let { it.timeOffset > 0 || it.flaggedWatched > 0 || it.timesWatched > 0 || !it.lastWatched.isNullOrBlank() } == true }
        .sortedByDescending { it.state?.lastWatched?.ifBlank { null } ?: it._mtime }.distinctBy { it._id }.map { Meta(id = it._id, type = it.type, name = it.name) }
