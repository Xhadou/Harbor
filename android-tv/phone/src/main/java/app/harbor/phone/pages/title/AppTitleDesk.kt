package app.harbor.phone.pages.title

import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.base.tr
import app.harbor.core.browse.Awards
import app.harbor.core.browse.BrowseOptions
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.NetFetch
import app.harbor.core.browse.Sagas
import app.harbor.core.browse.TmdbBrowse
import app.harbor.core.data.Award
import app.harbor.core.data.BundledLists
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.SeasonPack
import app.harbor.core.library.KidsGate
import app.harbor.core.library.OtherIds
import app.harbor.core.library.People
import app.harbor.core.library.PeopleModel
import app.harbor.core.library.PeopleOptions
import app.harbor.core.library.PersonModel
import app.harbor.core.library.Viewer
import app.harbor.core.library.WatchingDesk
import app.harbor.core.titles.Fanart
import app.harbor.core.titles.fanartOf
import app.harbor.core.titles.Adaptation
import app.harbor.core.titles.AnimeDetails
import app.harbor.core.titles.CommentsModel
import app.harbor.core.titles.EpisodeBook
import app.harbor.core.titles.EpisodeChoices
import app.harbor.core.titles.EpisodeReviews
import app.harbor.core.titles.EpisodesModel
import app.harbor.core.titles.FactLink
import app.harbor.core.titles.HiddenEpisodes
import app.harbor.core.titles.ReviewsModel
import app.harbor.core.titles.Send
import app.harbor.core.titles.TitleAward
import app.harbor.core.titles.TitleBook
import app.harbor.core.titles.TitleBackgrounds
import app.harbor.core.titles.TitleFacts
import app.harbor.core.titles.TitleModel
import app.harbor.core.titles.TitleScore
import app.harbor.core.titles.TitleSource
import app.harbor.core.titles.TitleState
import app.harbor.core.titles.TitleStore
import app.harbor.core.titles.TmdbAsk
import app.harbor.core.titles.TrackedIds
import app.harbor.core.titles.TraktComments
import app.harbor.core.titles.TraktSend
import app.harbor.core.titles.Tvdb
import app.harbor.core.titles.TvdbOrder
import app.harbor.core.titles.WikidataAwards
import app.harbor.core.titles.animeDetails
import app.harbor.core.titles.animeIds
import app.harbor.core.titles.netSend
import app.harbor.core.titles.place
import app.harbor.core.titles.releasedEpisodes
import app.harbor.core.titles.trackedIds
import app.harbor.core.titles.simklRating
import app.harbor.phone.base.AutoPick
import app.harbor.phone.base.ListPage
import app.harbor.phone.BuildConfig
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneStore
import app.harbor.phone.base.ProfileParts
import app.harbor.phone.base.SourcesRequest
import app.harbor.phone.base.Way
import app.harbor.phone.base.settingsNow
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.MenuItem
import app.harbor.tv.Addon
import app.harbor.tv.AppModel
import app.harbor.tv.AppWatchedWriter
import app.harbor.tv.CastMember
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.Place
import app.harbor.tv.Ratings
import app.harbor.tv.Stremio
import app.harbor.tv.TitleExtras
import app.harbor.tv.TitleRatings
import app.harbor.tv.Tmdb
import app.harbor.tv.TmdbCollection
import app.harbor.tv.Tracker
import app.harbor.tv.TvProfile
import app.harbor.tv.Video
import app.harbor.tv.flag
import app.harbor.tv.harborService
import app.harbor.tv.headScores
import app.harbor.tv.isAnime
import app.harbor.tv.placeOf
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** What `AppTitleDesk` asks the network with; a test gives its own. */
class TitleWeb(val fetch: suspend (String) -> String = Net::get, val browse: Fetch = NetFetch, val send: Send = netSend)

/**
 * The title and people pages joined to the model, for the one profile it was made for. With another
 * profile it is made anew, so nothing one was told is there for the next, and an answer that comes
 * after the switch is dropped.
 */
class AppTitleDesk(
    private val app: AppModel,
    private val profile: TvProfile,
    /** Ends with the profile's turn. */
    private val scope: CoroutineScope,
    /** Lasts as long as the app: a mark arrives though its page is left. */
    private val life: CoroutineScope,
    private val way: Way,
    private val store: PhoneStore,
    private val lists: BundledLists?,
    private val addons: () -> List<Addon>,
    private val web: TitleWeb = TitleWeb(),
    private val downloads: () -> Saves? = { null },
) : TitleDesk() {
    /** The phone's downloads, while the profile may have any. */
    class Saves(val center: DownloadCenter, val play: (DownloadItem) -> Unit)

    constructor(mine: ProfileParts) : this(
        mine.app, mine.profile, mine.scope, mine.all.scope, mine.all.way,
        PhoneStore(File(mine.all.context.filesDir, "titles")), mine.all.lists, { mine.all.addons },
        downloads = { PhoneDownloads.get(mine.all.context).let { d -> if (d.owner == mine.profile.syncId) Saves(d.center) { item -> d.play?.invoke(item, false) } else null } },
    ) {
        marked = { mine.cards.marked() }
        watched = { mine.cards.isWatched(it) }
        collections = mine.browse.sagas
        trakt = mine.trackers.lists.traktSend
        opened = mine.trackers::follow
        elsewhere = mine.trackers::items
        talks = mine.trackers::talk
        ticked = mine.trackers::ticked
    }

    // Filled in by whoever has them.
    var history: PlayedSources? = null
    /** Looks for the sources of what Play would start. */
    var looksAhead: ((SourcesRequest) -> Unit)? = null
    /** Told of a title's details, by the id it was asked for: the search for its sources needn't ask again. */
    var reads: ((Meta, String) -> Unit)? = null
    /** The trackers, at the end of More. */
    var elsewhere: (TitleState) -> List<MenuItem> = { emptyList() }
    /** A title's page was opened, and lasts as long as the scope. */
    var opened: (CoroutineScope, TitleModel, suspend (Meta) -> TrackedIds) -> Unit = { _, _, _ -> }
    /** What AniList and Letterboxd have to say of a title. */
    var talks: (CoroutineScope, TrackedIds) -> List<ElsewhereTalk> = { _, _ -> emptyList() }
    /** Asks Trakt as the profile, for the comments. */
    var trakt: TraktSend? = null
    var collections: SagaKeeper? = null
    /** The cards look again at what was watched. */
    private var marked: () -> Unit = {}
    /** As the cards say it: by every id known of the film, and remembered. */
    internal var watched: (Meta) -> Boolean = { m -> listOfNotNull(m.id, m.imdb_id).any(app::filmWatched) }
    /** Told of every mark made by hand, for the trackers' histories. */
    var ticked: ((title: Meta, episodes: List<Pair<Int, Int>>, on: Boolean) -> Unit)? = null

    private fun here() = app.active?.syncId == profile.syncId
    /** What was asked for this profile, once it is there: nothing if another is on by then. */
    private suspend fun <T> mine(ask: suspend () -> T): T {
        val got = ask()
        if (!here()) throw CancellationException("another profile")
        return got
    }

    override val kid: Boolean get() = profile.kid || app.kid
    override val hasKey get() = !books.tmdbKey.isNullOrEmpty()
    override fun flag(key: String): Boolean = app.flag(key)

    // What is asked with the profile's keys and languages, made anew when one of them changes.

    private inner class Books(val tmdbKey: String?, val tvdbKey: String?, val fanartKey: String?, val options: BrowseOptions, val viewer: Viewer) {
        val tmdb = TmdbAsk(tmdbKey.orEmpty(), web.fetch)
        val fanart = fanartKey?.let { Fanart(it, web.send) }
        val gate = KidsGate(tmdbKey, viewer, fetch = web.fetch)
        val ids = OtherIds(tmdbKey, web.fetch, web.send)
        val sagas = Sagas(TmdbBrowse(tmdbKey, options, fetch = web.browse), viewer.isKid, gate::allowed)
        val titles = TitleBook(tmdb, options.language, options.region.ifEmpty { "US" })
        val episodes = EpisodeBook(tmdb, app.harborService, options.language, options.translateTitles, options.translateOverviews, web.fetch)
        val tvdb = Tvdb(tvdbKey, app.harborService, kept("tvdb"), web.send)
        val people = People(PeopleOptions(tmdbKey, options.language.ifEmpty { "en" }, options.hideAdult, viewer.isKid), app.harborService, store.people, fetch = web.fetch)
    }

    private var made: Books? = null
    private val books: Books
        get() {
            val tmdb = app.keyInUse("tmdbKey")
            val tvdb = app.keyInUse("tvdbKey")
            val fanart = app.keyInUse("fanartKey")
            val options = BrowseOptions.from(app.settingsNow)
            // The roster may have a child's new age already.
            val viewer = Viewer.of(app.profiles.firstOrNull { it.syncId == profile.syncId } ?: profile)
            return made?.takeIf { it.tmdbKey == tmdb && it.tvdbKey == tvdb && it.fanartKey == fanart && it.options == options && it.viewer == viewer }
                ?: Books(tmdb, tvdb, fanart, options, viewer).also { made = it }
        }

    private fun kept(name: String) = object : TitleStore {
        override fun get(key: String): String? = store.string("$name.$key")
        override fun set(key: String, value: String) = store.set("$name.$key", value)
    }
    private val awards = WikidataAwards(kept("awards"), web.send)
    private val backgrounds = TitleBackgrounds(kept("adaptations"), BuildConfig.VERSION_NAME, web.send)
    private val prizes = lists?.let(::Awards)
    private val hidden = HiddenEpisodes(store.local, profile.syncId)

    // Titles

    private val details = ConcurrentHashMap<String, Pair<Long, Meta>>()

    private suspend fun meta(m: Meta): Meta {
        // Another metadata setting is another answer.
        val key = "${flag("addonOnlyMetadata")} ${flag("cinemetaEnabled")} ${books.fanartKey.hashCode()} ${m.id}"
        val had = details[key]
        if (had != null && System.currentTimeMillis() - had.first < DETAILS_MS) return had.second
        return try {
            val id = if (m.id.startsWith("tt")) m.id else books.ids.addonId(m.id) ?: m.id
            // Opened as the app starts, a title only an addon knows waits for the addons to be read.
            if (!id.startsWith("tt") && addons().isEmpty()) withTimeoutOrNull(ADDONS_MS) { snapshotFlow { addons().isNotEmpty() }.first { it } }
            mine { pictured(app.titleMeta(addons(), m.type, id, m.name)) }.also { details[key] = System.currentTimeMillis() to it; reads?.invoke(it, m.id) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            had?.second ?: app.metaFor(m.id)?.takeIf { here() } ?: throw e
        }
    }

    /** fanart.tv's logo and picture, where nobody else had one. */
    private suspend fun pictured(m: Meta): Meta {
        val b = books
        val fanart = b.fanart ?: return m
        if (flag("addonOnlyMetadata") || m.logo != null && m.background != null) return m
        val art = try { fanartOf(m, null, fanart, b.tmdb, web.fetch) } catch (e: CancellationException) { throw e } catch (_: Exception) { null } ?: return m
        return m.copy(logo = m.logo ?: art.logo, background = m.background ?: art.backdrop)
    }

    private val source = object : TitleSource {
        override suspend fun meta(m: Meta) = this@AppTitleDesk.meta(m)
        override suspend fun place(m: Meta): LibItem? = mine { app.placeOf(m) }
        override suspend fun watched(m: Meta, place: LibItem?) = mine { app.watchedOf(m) }

        override suspend fun extras(m: Meta): TitleExtras? {
            val b = books
            val named = TitleExtras(m.cast.map { CastMember(it, "", null) }, emptyList())
            val key = b.tmdbKey ?: run {
                val free = !b.viewer.isKid && !m.id.startsWith("kitsu:") && flag("imdbApiFallback") && !flag("addonOnlyMetadata")
                val cast = imdb(m)?.takeIf { free }?.let { tt -> mine { ImdbFree.cast(web.fetch, tt) } }.orEmpty()
                return if (cast.isEmpty()) named else TitleExtras(cast, emptyList())
            }
            return mine { quietly { Tmdb.extras(key, m, b.options.region.ifEmpty { "US" }, if (b.viewer.isKid) today() else null) } ?: named }
        }

        override suspend fun ahead(m: Meta): TitleExtras? {
            val b = books
            val key = b.tmdbKey?.ifEmpty { null } ?: return null
            if (!m.id.startsWith("tmdb:") && !(m.tmdb != null && imdb(m) != null)) return null
            return mine { quietly { Tmdb.extras(key, m, b.options.region.ifEmpty { "US" }, if (b.viewer.isKid) today() else null) } }
        }

        override suspend fun ratings(m: Meta): TitleRatings? {
            val tt = imdb(m) ?: return null
            scope.launch { if (flag("showSimklDetail")) simklRating(tt, app.harborService, web.fetch)?.let { simkl[tt] = it } }
            scope.launch { facts(m)?.vote?.let { votes[m.id] = it } }
            return mine { Ratings.fetch(app.keyInUse("omdbKey"), app.keyInUse("mdblistKey"), tt, m.type) }
        }

        override suspend fun series(m: Meta): TmdbCollection? = mine { books.ids.series(m) }
            ?.let { s -> TmdbCollection(s.id, s.name, s.overview, s.poster, s.backdrop, s.parts.filter { it.id != m.id && it.name != m.name }) }
    }

    private fun imdb(m: Meta) = (m.imdb_id ?: m.id).takeIf { it.startsWith("tt") }?.substringBefore(':')

    /** Lasts as long as the page, and no longer than the profile is on. */
    private fun within(page: CoroutineScope): CoroutineScope {
        val job = Job(page.coroutineContext.job)
        val ends = scope.coroutineContext.job.invokeOnCompletion { job.cancel() }
        job.invokeOnCompletion { ends.dispose() }
        return CoroutineScope(page.coroutineContext + job)
    }

    override fun title(scope: CoroutineScope, title: Meta, videoId: String?): TitleModel {
        val page = within(scope)
        return TitleModel(page, title, source, books.gate, videoId).also { model ->
            // The library is read as the app starts, and changes under an open page.
            if (!kid) opened(page, model, ::tracked)
            page.launch { snapshotFlow { app.libraryState to app.continueWatching }.drop(1).collect { if (model.state.value.loaded) model.refresh() } }
        }
    }

    /** Marks from the title's pages and from any card, for this profile whoever is on by then. */
    val watching = WatchingDesk(AppWatchedWriter(app, profile, life) { m, episodes, on ->
        marked()
        ticked?.invoke(m, episodes, on)
    })

    override suspend fun markFilm(title: Meta, on: Boolean): Boolean = watching.film(title, on)

    private val anime = ConcurrentHashMap.newKeySet<String>()
    private fun knownAnime(m: Meta) = isAnime(m.id, m.genres) || m.id in anime

    override fun episodes(scope: CoroutineScope, title: TitleModel): EpisodesModel {
        val b = books
        if (kid) return EpisodesModel(within(scope), title, watching)
        val choices = object : EpisodeChoices() {
            // Without a key of the profile's own Loaf's service asks for anime only.
            override val tvdb get() = b.tvdb.takeIf { it.hasKey || knownAnime(title.state.value.meta) && !flag("addonOnlyMetadata") }
            override val language get() = b.options.language.ifEmpty { "en" }
            override val order: TvdbOrder.Kind?
                get() = if (said("episodeOrderProvider") == "tmdb") null else TvdbOrder.Kind.setting(said("tvdbSeasonType") ?: "aired")
            override val offersOrders get() = said("episodeOrderProvider") != "tmdb" && flag("tvdbOrderPanel")
            override val offersArcs get() = flag("episodeArcGroups")
            override val hides get() = flag("episodeHiding")
            override fun choose(order: TvdbOrder.Kind?) = app.setSetting("tvdbSeasonType" to JsonPrimitive(order?.name ?: "tmdb"))
            override fun hidden(show: String) = hidden.of(show)
            override fun hide(show: String, v: Video, on: Boolean) = hidden.set(show, v, on)
        }
        val show: suspend () -> String? = {
            val m = title.state.value.meta
            facts(m)
            mine { b.titles.number(m)?.second }
        }
        return EpisodesModel(within(scope), title, watching, b.episodes, show, app.keyInUse("omdbKey"), choices, ::today)
    }

    private fun said(field: String) = (app.setting(field) as? JsonPrimitive)?.contentOrNull

    override suspend fun facts(title: Meta): TitleFacts? = mine { books.titles.facts(title) }?.also { if (it.isAnime) anime += title.id }

    override suspend fun anime(title: Meta, facts: TitleFacts?): AnimeDetails? {
        val naming = books.options.animeNaming.name.lowercase()
        return mine { animeDetails(title, facts?.isAnime == true, kid, naming, web.fetch, web.send) }
    }

    override suspend fun adaptation(title: Meta): Adaptation? = if (kid) null else imdb(title)?.let { mine { backgrounds.adaptation(it) } }

    override suspend fun awards(title: Meta): List<TitleAward> {
        val year = title.releaseInfo?.take(4)?.toIntOrNull()
        val own = prizes?.bundled(title.name, year).orEmpty().mapValues { (_, all) -> all.map { TitleAward.Entry(it.category, it.year, it.won, it.people) } }
        val names = prizes?.catalogue().orEmpty().associate { it.type to it.title }
        return mine { awards.titleAwards(imdb(title), title.type != "movie", own, names) }
    }

    private val simkl = mutableStateMapOf<String, Double>()
    private val votes = mutableStateMapOf<String, Double>()

    override fun scores(state: TitleState): List<TitleScore> {
        if (kid) return emptyList()
        val m = state.meta
        val r = state.ratings
        val head = headScores(m.id, m.imdbRating, app.animeScores[m.id], r?.imdb, r?.rtCritics)
        return TitleScore.line(
            head.mal, head.imdb, head.rt, r, simkl[imdb(m)], tmdb = votes[m.id], imdb = imdb(m),
            movie = state.isMovie, anime = knownAnime(m), settings = app.settingsNow,
        )
    }

    override suspend fun episodePage(title: Meta, video: Video): EpisodeExtra? {
        if (kid) return null
        // An anime's whose addon doesn't say where it aired is no other episode's either.
        val at = video.place ?: return EpisodeExtra(null, null, emptyList(), emptyList())
        val b = books
        val score = b.episodes.scores(imdb(title), at.season, app.keyInUse("omdbKey"))["${at.season}:${at.episode}"]
        val page = b.titles.number(title)?.let { b.episodes.page(it.second, at) }
        return mine { EpisodeExtra(page?.note, score, page?.people.orEmpty(), page?.stills.orEmpty()) }
    }

    private fun talk(m: Meta, episode: Video?): TraktComments? {
        val send = trakt ?: return null
        // Trakt files an anime's entries differently.
        if (kid || knownAnime(m) || episode != null && episode.place == null) return null
        val number = m.id.takeIf { it.startsWith("tmdb:") }?.substringAfterLast(':')?.toIntOrNull()
        if (imdb(m) == null && number == null) return null
        val ids = TrackedIds(imdb = imdb(m), tmdb = number, isMovie = m.type == "movie", isAnime = false)
        return TraktComments(send, ids, episode?.place, app.trackers.session(profile.syncId, Tracker.Trakt)?.username)
    }

    /** The numbers a title goes by at the trackers. TMDB is asked first whether it is an anime. */
    private suspend fun tracked(m: Meta): TrackedIds {
        facts(m)
        return mine { trackedIds(m, animeIds(m, knownAnime(m), web.fetch, web.send)) }
    }

    override suspend fun talkElsewhere(scope: CoroutineScope, title: Meta): List<ElsewhereTalk> = when {
        kid -> emptyList()
        else -> try {
            talks(within(scope), tracked(title))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }
    }

    override fun comments(scope: CoroutineScope, title: Meta, episode: Video?): CommentsModel? =
        if (flag("showTraktComments")) talk(title, episode)?.let { CommentsModel(within(scope), it) } else null

    override fun reviews(scope: CoroutineScope, title: Meta, video: Video): ReviewsModel? {
        val show = imdb(title)?.takeUnless { kid } ?: return null
        val all = EpisodeReviews(show, video.place ?: return null, talk(title, video), send = web.send)
        return if (all.usable) ReviewsModel(within(scope), all) else null
    }

    // Playing

    override fun plays(request: SourcesRequest): AutoPick? {
        val h = history ?: return super.plays(request)
        return AutoPick(
            last = flag("rememberLastStream") && h.played(request),
            season = flag("seasonSourceLock") && request.title.type != "movie" && h.season(request),
            best = flag("instantPlay"),
        ).takeIf { it.last || it.season || it.best }
    }

    override fun lookAhead(request: SourcesRequest) {
        if (!here() || way.film != null || !flag("instantPlaybackPreparation")) return
        val here = downloads()?.center?.item(request.title.id, request.videoId)?.status == DownloadItem.Status.done
        if (here && said("playbackSourcePreference").let { it != null && it != "online" }) return
        looksAhead?.invoke(request)
    }

    // People and film series

    override fun person(scope: CoroutineScope, id: Int): PersonModel? =
        if (kid) null else PersonModel(within(scope), id, books.people, ::imdbScore) { watched(it) }

    /** For one card on a person's page. */
    private suspend fun imdbScore(m: Meta): Double? {
        if (app.settingOn("addonOnlyMetadata", false)) return null
        val tt = imdb(m) ?: books.ids.addonId(m.id)?.takeIf { it.startsWith("tt") } ?: return null
        return mine { Stremio.cardScore(m.type, tt) }
    }

    override fun people(scope: CoroutineScope): PeopleModel? = if (kid) null else PeopleModel(within(scope), books.people)

    override val holdsFilms: Boolean get() = !app.shown(Place.Movies)

    override suspend fun saga(id: Long, name: String?): TmdbCollection? {
        if (holdsFilms) return null
        val b = books
        if (b.tmdbKey == null) return null
        return mine { b.sagas.saga(id.toInt(), name) }
    }

    override fun hasCollection(name: String): Boolean = kid || collections?.has(name) ?: true
    override fun keepCollection(name: String, parts: List<Meta>) { collections?.keep(name, parts) }

    override fun openFact(link: FactLink, kind: String) {
        if (kid) return
        val n = link.id.toIntOrNull()
        val list = when (link.kind) {
            FactLink.Kind.network -> ListPage.Network(n ?: return, link.name)
            FactLink.Kind.studio -> ListPage.Studio(n ?: return, link.name)
            FactLink.Kind.genre -> ListPage.Genre(n ?: return, link.name, kind)
            FactLink.Kind.country -> ListPage.Filter(mapOf("with_origin_country" to link.id), link.name, kind)
            FactLink.Kind.language -> ListPage.Filter(mapOf("with_original_language" to link.id), link.name, kind)
        }
        way.open(Page.Grid(list), null)
    }

    override suspend fun prize(award: TitleAward): Award? = prizes?.catalogue()?.firstOrNull { it.type == award.id }

    override fun openAward(award: TitleAward) {
        if (kid) return
        scope.launch { prize(award)?.let { if (here()) way.open(Page.Prize(it), null) } }
    }

    // Menus

    override fun more(state: TitleState): List<MenuItem> = elsewhere(state)

    override fun downloads(title: Meta, video: Video?): List<MenuItem> {
        val saves = downloads()?.takeUnless { kid } ?: return emptyList()
        val request = SourcesRequest(title, video?.id ?: title.id, video, download = true)
        return listOfNotNull(offer(saves, request, tr("Download")))
            .ifEmpty { deeds(saves, saves.center.item(title.id, request.videoId)!!, request) }
    }

    override val saving: StateFlow<List<DownloadItem>>? get() = if (kid) null else downloads()?.center?.all
    override fun saved(title: Meta, videoId: String): DownloadItem? = if (kid) null else downloads()?.center?.item(title.id, videoId)

    override fun seasonDownload(title: Meta, season: List<Video>): MenuItem? {
        val center = downloads()?.takeUnless { kid }?.center ?: return null
        val out = releasedEpisodes(season, System.currentTimeMillis()).map { "${it.season}:${it.episode}" }.toSet()
        if (season.isEmpty()) return null
        val left = SeasonPack.pending(season.filter { it.key in out }, title.id, center.items())
        val first = left.firstOrNull()
            ?: return MenuItem.Words(if (season.any { center.item(title.id, it.id)?.active == true }) tr("Downloading") else tr("Season saved offline"))
        return MenuItem.Deed(tr("Download this season"), "square.stack.3d.down.right") { way.sources = SourcesRequest(title, first.id, first, download = true, season = left) }
    }

    /** The offer to save it; null where it is here or on its way. */
    private fun offer(saves: Saves, r: SourcesRequest, words: String): MenuItem? =
        if (saves.center.item(r.title.id, r.videoId) != null) null else MenuItem.Deed(words, "arrow.down") { way.sources = r }

    private fun deeds(saves: Saves, item: DownloadItem, r: SourcesRequest): List<MenuItem> = buildList {
        val center = saves.center
        val can = center.can(item)
        if (can.play) add(MenuItem.Deed(tr("Play"), "play") { saves.play(item) })
        if (can.pause) add(MenuItem.Deed(tr("Pause"), "pause") { center.pause(item.id) })
        if (can.resume) add(MenuItem.Deed(tr("Resume"), "arrow.down") { center.resume(item.id) })
        if (item.status == DownloadItem.Status.error || item.status == DownloadItem.Status.interrupted)
            add(MenuItem.Deed(tr("Retry download"), "arrow.clockwise") { if (can.retry) center.retry(item.id) else way.sources = r })
        fun gone() = life.launch { runCatching { center.delete(item.id) } }
        if (can.cancel) add(MenuItem.Deed(tr("Cancel download"), "xmark", danger = true) { gone() })
        else if (can.delete) add(MenuItem.Deed(tr("Delete"), "trash", danger = true) { gone() })
    }

    private companion object {
        const val DETAILS_MS = 10 * 60_000L
        const val ADDONS_MS = 8_000L
    }
}
