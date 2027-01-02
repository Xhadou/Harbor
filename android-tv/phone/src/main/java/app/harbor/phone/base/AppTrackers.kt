package app.harbor.phone.base

import android.content.SharedPreferences
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.browse.BrowseOptions
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleState
import app.harbor.core.titles.TrackedIds
import app.harbor.core.titles.animeIds
import app.harbor.core.titles.trackedIds
import app.harbor.core.tracking.Letterboxd
import app.harbor.core.tracking.LetterboxdChoice
import app.harbor.core.tracking.PublicMetaLists
import app.harbor.core.tracking.TitleStanding
import app.harbor.core.tracking.TrackerLists
import app.harbor.core.tracking.TrackerSignins
import app.harbor.phone.look.MenuItem
import app.harbor.phone.pages.library.TrackerListModel
import app.harbor.phone.pages.settings.TrackersModel
import app.harbor.phone.pages.settings.Watchlist
import app.harbor.phone.pages.settings.Wearing
import app.harbor.phone.pages.settings.wear
import app.harbor.phone.pages.settings.wears
import app.harbor.phone.pages.title.ElsewhereTalk
import app.harbor.phone.pages.title.LetterboxdTalkModel
import app.harbor.phone.pages.title.ThreadsModel
import app.harbor.phone.pages.title.TrackingModel
import app.harbor.shared.BuildConfig
import app.harbor.tv.Addon
import app.harbor.tv.AddonManager
import app.harbor.tv.AppModel
import app.harbor.tv.Meta
import app.harbor.tv.SettingsTopic
import app.harbor.tv.Stremio
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import app.harbor.tv.TvProfile
import app.harbor.tv.flag
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** The profile's trackers, for its title pages, its library and Settings. */
class AppTrackers(
    private val app: AppModel,
    private val profile: TvProfile,
    /** Ends with the profile's turn. */
    scope: CoroutineScope,
    private val telling: Telling,
    kept: SharedPreferences,
    /** Goes on when the profile is left: a picture isn't half put on. */
    lasts: CoroutineScope = scope,
) {
    constructor(mine: ProfileParts) : this(mine.app, mine.profile, mine.scope, mine.all.telling, Secrets.preferences(mine.app.getApplication()), mine.all.scope)

    private val who = profile.syncId
    val lists = TrackerLists(telling.calls, who, kept) { english, romaji, native -> BrowseOptions.from(app.settingsNow).animeNaming.pick(english, romaji, native) }
    val publicMeta = PublicMetaLists(app.publicMeta, app.trackers, kept)
    private val reviews = Letterboxd(TrackerSignins(app.trackers), telling.calls.send)
    private fun choice() = LetterboxdChoice(app.settingsNow)

    /** The Stremboxd addon as Home asks it: one that is switched off here isn't there. Nothing of Letterboxd's is rated for a child. */
    private fun films(): Addon? = if (profile.kid) null else app.addonDesk.run {
        all.firstOrNull { AddonManager.idOf(it) == Letterboxd.ADDON && isOn(AddonManager.urlOf(it).orEmpty()) }
    }?.let(Stremio::addonOf)

    /** Letterboxd is connected, with its watchlist and reviews. */
    val letterboxd: Boolean get() = films() != null

    /** Settings' pages of them. */
    val settings = TrackersModel(
        app.trackers, telling.calls, lists, app.publicMeta, who,
        mainName = if (profile.isPrimary) null else app.profiles.firstOrNull { it.isPrimary }?.name,
        malClientId = BuildConfig.MAL_CLIENT_ID,
        scope = scope,
        addons = app.addonDesk,
        child = profile.kid,
        onNow = { app.active?.syncId == who },
        mayManage = { app.accountEdits.topicShown(SettingsTopic.Addons) },
        readChoice = ::choice,
        writeChoice = { app.setSetting("letterboxd" to it.stored) },
        watchlist = Watchlist(
            read = { if (app.libraryState == AppModel.LibraryState.Read) app.saved.map { it.id to it.type } else null },
            add = { all, step -> app.addToWatchlist(profile, all) { step(it, all.size) } },
        ),
        wearing = Wearing(app::wears) { t, on -> lasts.launch { app.wear(who, t, on, telling.calls) } },
        cut = { telling.waiting.clear(who, it) },
        changed = {},
    )

    init { telling.follow(who, scope) }

    // ------------------------------------------------------------ rows on Home and Discover

    /** Whose lists Anime has over its own rows. */
    val animeFrom: List<String?> get() = listOf(Tracker.Mal, Tracker.AniList).map { t -> app.trackers.session(who, t)?.let { it.username.orEmpty() } }
    suspend fun animeSession(t: Tracker): TrackerSession? = if (profile.kid) null else telling.calls.live(who, t)

    // ------------------------------------------------------------ My Library

    private val tabs = HashMap<Pair<LibraryTab, Any?>, TrackerListModel>()

    /** One of the library's trackers; another account there is another list. Null for the profile's own. */
    fun list(tab: LibraryTab): TrackerListModel? {
        val account: Any? = when (tab) {
            LibraryTab.Saved, LibraryTab.History -> return null
            LibraryTab.Trakt -> account(Tracker.Trakt)
            LibraryTab.Simkl -> account(Tracker.Simkl)
            LibraryTab.Mal -> account(Tracker.Mal)
            LibraryTab.AniList -> account(Tracker.AniList)
            LibraryTab.PublicMeta -> app.publicMeta.session(who)
            LibraryTab.Letterboxd -> films()?.base
        }
        return tabs.getOrPut(tab to account) {
            TrackerListModel(tab, who, lists, publicMeta.takeIf { app.publicMeta.session(who) != null }, ::films)
        }
    }

    /** Saved or taken out here. `forms`: every id the title goes by. */
    fun saved(title: Meta, forms: List<String>, on: Boolean) = telling.saved(lists, on) {
        fun number(scheme: String) = forms.firstNotNullOfOrNull { f -> f.takeIf { it.startsWith("$scheme:") }?.substringAfterLast(':')?.toIntOrNull() }
        val mal = number("mal")
        val kitsu = number("kitsu")
        val known = TrackedIds(
            forms.firstOrNull { it.startsWith("tt") }?.substringBefore(':'), number("tmdb"), mal, null, kitsu, title.type == "movie", mal != null || kitsu != null,
        )
        // Simkl has an anime by MyAnimeList's number.
        if (known.trakt == null && known.simkl == null) trackedIds(title, animeIds(title, false)) else known
    }

    /** Ticked by hand here, or taken back. */
    fun ticked(title: Meta, episodes: List<Pair<Int, Int>>, on: Boolean) = telling.ticked(who, title, episodes, on)

    private fun account(t: Tracker): Pair<Boolean, String?> = app.trackers.session(who, t).let { (it != null) to it?.username }

    // ------------------------------------------------------------ title pages

    private val open = mutableStateMapOf<String, TrackingModel>()

    /** Looks where a title stands once its page is there, and again when a tracker is connected or cut under it. */
    fun follow(page: CoroutineScope, model: TitleModel, ids: suspend (Meta) -> TrackedIds) {
        page.launch {
            val m = model.state.first { it.loaded }.meta
            val own = TrackingModel(lists, publicMeta, who, m, page, { ids(m) }) { app.leaveContinue(profile, names(m, it)) }
            open[m.id] = own
            try {
                snapshotFlow { Tracker.entries.map(::account) to app.publicMeta.session(who) }.collect { own.look() }
            } finally {
                if (open[m.id] === own) open.remove(m.id)
            }
        }
    }

    private fun names(m: Meta, s: TitleStanding): Set<String> = setOfNotNull(
        m.id, m.imdb_id, s.ids.imdb, s.ids.kitsu?.let { "kitsu:$it" }, s.ids.mal?.let { "mal:$it" }, s.ids.aniList?.let { "anilist:$it" },
    )

    /** The end of a title's More. */
    fun items(state: TitleState): List<MenuItem> = open[state.meta.id]?.items().orEmpty()

    fun talk(page: CoroutineScope, ids: TrackedIds): List<ElsewhereTalk> {
        if (ids.isAnime) {
            if (!app.flag("showAnilistComments")) return emptyList()
            return listOfNotNull(lists.aniListThreads(ids)?.let { ElsewhereTalk.Threads(ThreadsModel(it, page)) })
        }
        val film = ids.imdb?.takeIf { ids.isMovie && letterboxd } ?: return emptyList()
        return listOf(ElsewhereTalk.Letterboxd(LetterboxdTalkModel(reviews, film, page)))
    }
}
