package app.harbor.phone.pages.search

import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.data.Award
import app.harbor.core.debrid.PastedLink
import app.harbor.core.debrid.TorrentSource
import app.harbor.core.library.SearchIntent
import app.harbor.core.library.SearchModel
import app.harbor.core.library.TitleCollection
import app.harbor.phone.base.SagaRef
import app.harbor.tv.Meta

/** A link that was pasted into the field: what it is, and Play. Its states are read as Compose state. */
interface LinkDesk {
    /** The field's words, at every change: a link among them is taken up. */
    fun typed(text: String)
    val link: PastedLink?
    val phase: Phase
    val match: LinkMatch?
    fun play()
    fun play(file: TorrentSource.File)

    sealed interface Phase {
        data object Idle : Phase
        data object Starting : Phase
        data class Failed(val words: String) : Phase
        data class Picking(val files: List<TorrentSource.File>) : Phase
    }

    fun cancel()
}

/** The title a torrent's name was read as. */
data class LinkMatch(val title: Meta, val season: Int? = null, val episode: Int? = null, val episodeName: String? = null)

/**
 * What the Search pages ask of the app, for the profile that is in. The app's own joins it to the model; what it
 * returns as a value is read as Compose state.
 */
interface SearchDesk {
    /** Kept while the profile is in use, so whoever comes back from a title finds the words. */
    val model: SearchModel
    val links: LinkDesk
    val kid: Boolean
    val hasKey: Boolean
    val movies: Boolean
    val shows: Boolean
    val anime: Boolean
    val collections: Boolean
    val catalogs: Boolean
    val held: Set<Held>
    /** False while a PIN's locks are lifted: what is looked for then isn't written down. */
    val keepsSearches: Boolean
    val canOpenSettings: Boolean
    fun openSettings()
    /** The child's shelves, key and title. */
    val kidShelves: List<Pair<String, String>>
    val mine: List<TitleCollection>
    /** The first result of these words, where the search names one. */
    fun top(query: String): Meta? = null
    fun tmdbDown(query: String): Boolean = false
    suspend fun sagas(query: String): List<SagaRef>
    /** Null where nothing may be pictured (no key and no picture of the title's own). */
    val pictures: KindPictures?
    /** Each prize with the first twenty of its titles that aren't held. Throws where it can't be had. */
    suspend fun prizes(): List<Pair<Award, List<Meta>>>
    /** What is watched this week, films and shows, as last asked; empty for a child and without a key. */
    val trending: Pair<List<Meta>, List<Meta>>
    /** Who looks, with what key, and what is locked or hidden: what was fetched under other rules isn't shown. */
    val rules: String get() = ""
    /** Asks again. What fails keeps what there was, where the rules are the same. */
    suspend fun lookTrending()
}

/** Null until the app has a profile in: the pages show their waiting shape. */
val LocalSearchDesk = staticCompositionLocalOf<SearchDesk?> { null }

/** "Movies from 1994", "All Comedy movies". */
fun SearchIntent.words(): String {
    val g = genre ?: return year?.let { app.harbor.core.base.tr("Movies from {year}", "year" to it) } ?: label
    val name = app.harbor.core.base.Words.current.text(label.removeSuffix(" movies").removeSuffix(" shows"))
    return if (kind == "movie") app.harbor.core.base.tr("All {name} movies", "name" to name) else app.harbor.core.base.tr("All {name} shows", "name" to name)
}
