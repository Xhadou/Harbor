package app.harbor.phone.pages.search

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import app.harbor.core.base.Words
import app.harbor.core.browse.AnimeCatalogs
import app.harbor.core.browse.Awards
import app.harbor.core.browse.KindFaces
import app.harbor.core.browse.TitleKind
import app.harbor.core.titles.TmdbAsk
import app.harbor.core.titles.textless
import app.harbor.core.browse.BrowseOptions
import app.harbor.core.browse.TmdbBrowse
import app.harbor.core.data.Award
import app.harbor.core.debrid.PastedLink
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.library.KidsGate
import app.harbor.core.library.PeopleStore
import app.harbor.core.library.RecentSearches
import app.harbor.core.library.SearchModel
import app.harbor.core.library.TitleCollection
import app.harbor.core.library.Viewer
import app.harbor.phone.base.Feed
import app.harbor.phone.base.KindList
import app.harbor.phone.base.Page
import app.harbor.phone.base.PrefsStore
import app.harbor.phone.base.ProfileParts
import app.harbor.phone.base.SagaRef
import app.harbor.phone.base.settingsNow
import app.harbor.phone.pages.library.AppLibraryDesk
import app.harbor.phone.pages.library.LibraryInputs
import app.harbor.tv.Meta
import app.harbor.tv.Place
import app.harbor.tv.TitleSources
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Request

/** The Search pages joined to the model, for the profile that is on. */
class AppSearchDesk(private val parts: ProfileParts, private val library: AppLibraryDesk) : SearchDesk {
    private val app get() = parts.app
    private val key get() = app.keyInUse("tmdbKey")
    private val viewer = Viewer.of(parts.profile)
    private fun tmdb() = TmdbBrowse(key, BrowseOptions.from(app.settingsNow))

    private val store = PrefsStore(parts.all.context, "search")
    private val kept = object : PeopleStore {
        override fun string(key: String) = store.string(key)
        override fun set(value: String, key: String) = store.set(value, key)
    }

    /** The model's work, ended with it: what an old one is told late goes nowhere. */
    private var asking = child()
    private fun child() = CoroutineScope(parts.scope.coroutineContext + SupervisorJob(parts.scope.coroutineContext[Job]))
    private fun make(scope: CoroutineScope) = SearchModel(
        scope, TitleSources({ parts.all.addons }, { key }, { anime }), KidsGate(key, viewer), RecentSearches(kept, parts.profile.syncId),
    )

    override var model by mutableStateOf(make(asking))
        private set

    /** What may be seen is decided otherwise: a new model, asked with the same words. */
    private fun anew() {
        val words = model.state.value.text
        asking.cancel()
        asking = child()
        model = make(asking).also { it.type(words) }
    }

    /** A pasted link is taken up by whoever opens sources; till then it is searched for as words. */
    override val links: LinkDesk = object : LinkDesk {
        override fun typed(text: String) {}
        override val link: PastedLink? get() = null
        override val phase: LinkDesk.Phase get() = LinkDesk.Phase.Idle
        override val match: LinkMatch? get() = null
        override fun play() {}
        override fun play(file: TorrentSource.File) {}
        override fun cancel() {}
    }

    override val kid: Boolean get() = parts.profile.kid
    override val hasKey: Boolean get() = key != null
    override val movies: Boolean get() = app.shown(Place.Movies)
    override val shows: Boolean get() = app.shown(Place.Shows)
    override val anime: Boolean get() = app.shown(Place.Anime)
    override val collections: Boolean get() = !kid
    override val catalogs: Boolean get() = !kid && app.shown(Place.Discover)
    override val held: Set<Held> get() = library.held
    override val keepsSearches: Boolean get() = true
    override val canOpenSettings: Boolean get() = !kid
    override fun openSettings() = library.openSettings("advanced")
    override var kidShelves by mutableStateOf<List<Pair<String, String>>>(emptyList())
        private set
    override val mine: List<TitleCollection> get() { library.collectionsVersion; return library.collections.all }
    override suspend fun sagas(query: String): List<SagaRef> {
        if (kid || key == null || query.trim().length < 2) return emptyList()
        return library.series(query, null, 0)
    }
    private var made: KindPictures? = null
    /** Kept by what may be seen, so another age, key or lock has pictures of its own. */
    override val pictures: KindPictures?
        get() {
            val o = BrowseOptions.from(app.settingsNow)
            val rules = listOf(viewer, hasKey, o.hideAnime, o.hideAdult).plus(held.map { it.name }.sorted()).joinToString("|")
            return made?.takeIf { it.rules == rules } ?: KindPictures(
                rules, PrefsStore(parts.all.context, "kinds"), File(parts.all.context.cacheDir, "kind-pictures"), ::kindFaces, ::kindArt, ::kindImage,
            ).also { made = it }
        }

    /** The titles a tile's picture is chosen among, from the list the tile leads to. */
    private suspend fun kindFaces(k: SearchKind): List<Meta> {
        val o = BrowseOptions.from(app.settingsNow)
        val kind = when (val s = k.shows) {
            is KindShows.Genre -> TitleKind.Genre(s.name)
            is KindShows.Languages -> TitleKind.Languages(s.iso)
            is KindShows.Decade -> TitleKind.Decade(s.from)
            KindShows.Anime -> TitleKind.Anime
            KindShows.BlackAndWhite -> TitleKind.BlackAndWhiteFilms
            null -> null
        }
        if (kind != null) {
            val tmdb = tmdb().let { if (Held.anime in held) it.withoutAnime else it }
            return KindFaces(tmdb, false, AnimeCatalogs(o.hideAdult, o.animeNaming)).known(kind, k.of)
        }
        val page = k.goes
        return when {
            page is Page.Kind && page.list == KindList.Awards -> prizes().firstOrNull()?.second.orEmpty()
            else -> parts.browse.desk.feed(Feed.Kids)?.state?.value?.rows?.firstOrNull { it.key == k.id }?.row?.items.orEmpty()
        }
    }

    private suspend fun kindArt(t: Meta): KindPictures.Art? {
        val key = key ?: return t.background?.let { KindPictures.Art(it, true) }
        val a = textless(TmdbAsk(key), t.id, t.type) ?: throw IOException()
        return when {
            a.isEmpty -> null
            a.tall.isEmpty() -> KindPictures.Art(a.wide, false)
            else -> KindPictures.Art(a.tall.replace("/w1280/", "/w500/"), true)
        }
    }

    private suspend fun kindImage(url: String): Pixels? = withContext(Dispatchers.IO) {
        parts.all.net.newCall(Request.Builder().url(url).build()).execute().use { r ->
            if (!r.isSuccessful) throw IOException()
            r.body?.bytes()?.let(KindPictures::pixels)
        }
    }

    override suspend fun prizes(): List<Pair<Award, List<Meta>>> {
        val awards = Awards(parts.all.lists)
        return awards.catalogue().map { a ->
            a to awards.summary(a).first.filter { !it.heldBy(held) }.take(20)
        }.filter { it.second.isNotEmpty() }
    }

    // Last: its collectors begin at once, and need everything above.
    init {
        library.follows = { changes ->
            if (LibraryInputs.Change.rules in changes) anew()
            else if (LibraryInputs.Change.addons in changes && model.state.value.text.isNotBlank()) model.retry()
        }
        // A child's tiles are its page's shelves, as they come.
        if (parts.profile.kid) parts.scope.launch {
            snapshotFlow { parts.browse.desk }.collectLatest { desk ->
                val feed = desk.feed(Feed.Kids) ?: return@collectLatest
                feed.start()
                feed.state.collect { s -> kidShelves = s.rows.map { it.key to Words.current.text(it.row.title) } }
            }
        }
    }
}
