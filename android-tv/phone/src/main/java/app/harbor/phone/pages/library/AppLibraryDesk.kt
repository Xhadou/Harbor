package app.harbor.phone.pages.library

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.browse.AddonCollections
import app.harbor.core.browse.BrowseOptions
import app.harbor.core.browse.SagaFeed
import app.harbor.core.browse.SagaView
import app.harbor.core.browse.Sagas
import app.harbor.core.browse.TmdbBrowse
import app.harbor.core.library.CalendarModel
import app.harbor.core.library.CalendarOptions
import app.harbor.core.library.CalendarSource
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.CustomCalendar
import app.harbor.core.library.KidsGate
import app.harbor.core.library.LibraryAccount
import app.harbor.core.library.LibraryEntry
import app.harbor.core.library.LibraryLine
import app.harbor.core.library.LibraryMarks
import app.harbor.core.library.LibraryModel
import app.harbor.core.library.LibraryShare
import app.harbor.core.library.MyCollections
import app.harbor.core.library.ProfileLibrary
import app.harbor.core.library.ReleaseCalendar
import app.harbor.core.library.ReminderDesk
import app.harbor.core.library.ReminderStore
import app.harbor.core.library.TitleLibrary
import app.harbor.core.library.TrackerCalendar
import app.harbor.core.library.Viewer
import app.harbor.phone.base.AlarmNotices
import app.harbor.phone.base.PrefsStore
import app.harbor.phone.base.ProfileParts
import app.harbor.phone.base.RemindersAhead
import app.harbor.phone.base.SagaRef
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.loginOf
import app.harbor.phone.base.settingsNow
import app.harbor.phone.look.Says
import app.harbor.phone.pages.search.Held
import app.harbor.tv.Meta
import app.harbor.tv.Place
import app.harbor.tv.Stremio
import app.harbor.tv.TitleSources
import app.harbor.tv.Tracker
import app.harbor.tv.Video
import app.harbor.tv.keptTitles
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** The Library's pages joined to the model, for the profile that is on. */
class AppLibraryDesk(private val mine: ProfileParts) : LibraryDesk {
    private val app get() = mine.app
    private val who = mine.profile.syncId
    private val store = PrefsStore(mine.all.context, "library")

    private val gate = KidsGate(app.keyInUse("tmdbKey"), if (mine.profile.kid) Viewer.Kid(mine.profile.age ?: 10) else Viewer.Everyone)
    private fun tmdb() = TmdbBrowse(app.keyInUse("tmdbKey"), BrowseOptions.from(settings))

    private val account = object : LibraryAccount {
        override suspend fun stremioKey(): String? = app.vault.stremioKey(app.loginOf(who))
        override suspend fun share(): LibraryShare? = LibraryShare.of(who, app.profiles, app.settingsNow)
        override fun watchesApart(): Boolean = LibraryShare.of(who, app.profiles, app.settingsNow)?.let { it.holder != who } == true
        override suspend fun privatePlaces() = app.vault.privatePlaces(who)
        override suspend fun watchedMarks() = LibraryMarks(app.vault.watchedMarks(who).movies)
        override suspend fun titles() = app.vault.keptTitles(who)
        override suspend fun recordTitle(meta: Meta, forms: List<String>, on: Boolean) = app.vault.recordTitle(who, meta, forms, on)
        override suspend fun recordOwnership(profile: String, ids: List<String>, on: Boolean, t: Long) = app.vault.recordOwnership(profile, ids, on, t)
        override suspend fun library(key: String) = Stremio.library(key)
        override suspend fun setInLibrary(key: String, id: String, type: String, name: String, poster: String?, on: Boolean) =
            Stremio.setInLibrary(key, id, type, name, poster, on)
        override suspend fun clearHistory(key: String, id: String) { Stremio.clearProgress(key, id) }
    }

    private val titles = TitleLibrary(
        account, app.settingsNow, mine.profile.kid,
        allowed = { id, type -> gate.allows(id, type) }, point = { app.watchedPoint(it) },
    )
    override val model = LibraryModel(mine.scope, titles)

    override val held: Set<Held>
        get() = setOfNotNull(
            Held.movies.takeUnless { app.shown(Place.Movies) },
            Held.shows.takeUnless { app.shown(Place.Shows) },
            Held.anime.takeUnless { app.shown(Place.Anime) },
        )
    override val places: Set<LibraryLine.Part>
        get() = if (kid) setOf(LibraryLine.Part.watchlist, LibraryLine.Part.history) else LibraryLine.Part.entries.toSet()
    override val kid: Boolean get() = mine.profile.kid
    override val hasKey: Boolean get() = app.keyInUse("tmdbKey") != null
    override val downloads: Int get() = 0

    override val collections = MyCollections(store, who)
    override val collectionRows = CollectionRows(store)
    override var collectionsVersion by mutableIntStateOf(0)
        private set
    override fun collectionsChanged() { collectionsVersion++ }

    private val ahead = RemindersAhead(mine.scope, AlarmNotices(mine.all.context)) { episodes(it.type, it.id, it.name) }
    private fun plan() {
        ahead.plan(who, kid || mine.profile.lockedTabs.isNotEmpty(), reminders.state.value.all.values.toList())
    }
    override val reminders: ReminderDesk = ReminderDesk(
        mine.scope, ReminderStore(store),
        meta = { r -> Meta(id = r.id, type = r.type, name = r.name, videos = episodes(r.type, r.id, r.name).orEmpty()) },
        tell = { r, _ -> Says.say(r.name, "bell") },
        changed = { plan() },
    )

    private suspend fun episodes(type: String, id: String, name: String): List<Video>? =
        runCatching { Stremio.meta(mine.all.addons, type, id, name)?.videos }.getOrNull()

    init {
        reminders.turn(who)
        mine.scope.launch { reminders.look() }
    }

    override val calendar = CalendarModel(
        mine.scope,
        ReleaseCalendar(
            CalendarOptions(app.keyInUse("tmdbKey"), BrowseOptions.from(app.settingsNow).region, BrowseOptions.from(app.settingsNow).language.ifEmpty { "en" }, BrowseOptions.from(app.settingsNow).hideAnime),
            CustomCalendar.from(app.settingsNow),
            TrackerCalendar(session(Tracker.Trakt), session(Tracker.Simkl)),
            allowed = { id, type -> !mine.profile.kid || gate.allows(id, type) },
        ),
        library = { titles.load() },
        source = CalendarSource.from(app.settingsNow),
    )

    private fun session(t: Tracker) = if (mine.profile.kid) null else app.trackers.session(who, t)

    override val settings: JsonObject? get() = app.settingsNow
    override fun change(key: String, value: JsonElement) = app.setSetting(key to value)
    override val canOpenSettings: Boolean get() = !kid
    override fun openSettings(page: String) { mine.all.way.settings = SettingsOpening(page) }
    override val hasTrakt: Boolean get() = session(Tracker.Trakt) != null

    override fun canRemove(entry: LibraryEntry, library: ProfileLibrary): Boolean = true
    override fun removeHistory(entry: LibraryEntry) { model.clearHistory(entry.id) }

    private val sources = TitleSources({ mine.all.addons }, { app.keyInUse("tmdbKey") }, { app.shown(Place.Anime) })

    override suspend fun find(query: String): List<Meta> {
        var found = emptyList<Meta>()
        var failed = false
        sources.titles(query) { rows, f -> found = rows.flatMap { it.items }; failed = f }
        check(!failed || found.isNotEmpty())
        val open = found.filter { it.type == "movie" || it.type == "series" }.distinctBy { it.id }
        return if (kid) gate.allowed(open) else open
    }

    private val feeds = HashMap<String, SagaFeed>()

    override suspend fun series(query: String, category: String?, page: Int): List<SagaRef> {
        val view = when {
            query.isNotBlank() -> SagaView.Search(query)
            category != null -> SagaView.Category(category)
            else -> SagaView.All
        }
        val key = "$query|$category"
        if (page == 0) feeds.remove(key)
        val feed = feeds.getOrPut(key) { Sagas(tmdb(), kid) { it }.feed(emptyList(), view) }
        val had = feed.shown.found.size
        val now = feed.more()
        now.failure?.let { if (now.found.isEmpty()) throw it }
        return now.found.drop(had).map { SagaRef(it.id.toLong(), it.name, it.backdrop, it.count) }
    }

    override suspend fun members(title: Meta): AddonMembers? {
        for (addon in mine.all.addons) {
            val found = AddonCollections.collection(addon.base, title.type, title.id) { if (kid) gate.allowed(it) else it }
            if (found.members.isNotEmpty()) return AddonMembers(found.members, found.background, found.story)
        }
        return null
    }
}
