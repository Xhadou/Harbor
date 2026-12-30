package app.harbor.phone.pages.search

import app.harbor.core.browse.Awards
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
import app.harbor.phone.base.KindList
import app.harbor.phone.base.PrefsStore
import app.harbor.phone.base.ProfileParts
import app.harbor.phone.base.SagaRef
import app.harbor.phone.base.settingsNow
import app.harbor.phone.pages.library.AppLibraryDesk
import app.harbor.tv.Meta
import app.harbor.tv.Place
import app.harbor.tv.TitleSources

/** The Search pages joined to the model, for the profile that is on. */
class AppSearchDesk(private val parts: ProfileParts, private val library: AppLibraryDesk) : SearchDesk {
    private val app get() = parts.app
    private val key get() = app.keyInUse("tmdbKey")
    private val gate = KidsGate(app.keyInUse("tmdbKey"), if (parts.profile.kid) Viewer.Kid(parts.profile.age ?: 10) else Viewer.Everyone)
    private fun tmdb() = TmdbBrowse(key, BrowseOptions.from(app.settingsNow))

    private val store = PrefsStore(parts.all.context, "search")
    private val kept = object : PeopleStore {
        override fun string(key: String) = store.string(key)
        override fun set(value: String, key: String) = store.set(value, key)
    }

    override val model = SearchModel(
        parts.scope, TitleSources({ parts.all.addons }, { key }, { anime }), gate, RecentSearches(kept, parts.profile.syncId),
    )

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
    override val kidShelves: List<Pair<String, String>> get() = emptyList()
    override val mine: List<TitleCollection> get() { library.collectionsVersion; return library.collections.all }
    override suspend fun sagas(query: String): List<SagaRef> {
        if (kid || key == null || query.trim().length < 2) return emptyList()
        return library.series(query, null, 0)
    }
    override val pictures: KindPictures? get() = null

    override suspend fun kindTitles(list: KindList, page: Int): List<Meta> {
        val params = when (list) {
            KindList.Bollywood -> mapOf("with_original_language" to "hi", "sort_by" to "popularity.desc")
            KindList.RegionalIndian -> mapOf("with_original_language" to regionalLanguages, "sort_by" to "popularity.desc")
            is KindList.Decade -> mapOf(
                "primary_release_date.gte" to "${list.from}-01-01", "primary_release_date.lte" to "${list.from + 9}-12-31",
                "sort_by" to "vote_count.desc",
            )
            KindList.Awards -> return emptyList()
        }
        val titles = tmdb().discover("movie", params, page + 1).map { it.meta }
        return if (kid) gate.allowed(titles) else titles
    }

    override suspend fun prizes(): List<Pair<Award, List<Meta>>> {
        val awards = Awards(parts.all.lists)
        return awards.catalogue().map { a ->
            a to awards.summary(a).first.filter { !it.heldBy(held) }.take(20)
        }.filter { it.second.isNotEmpty() }
    }
}
