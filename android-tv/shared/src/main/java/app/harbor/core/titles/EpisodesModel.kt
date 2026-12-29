package app.harbor.core.titles

import app.harbor.core.library.PageModel
import app.harbor.core.library.WatchingDesk
import app.harbor.tv.Video
import app.harbor.tv.isoMs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** One line or card of a show's list. */
data class EpisodeItem(val video: Video, val note: EpisodeNote? = null, val score: Double? = null, val imdb: Boolean = false, val filler: Boolean = false) {
    val runtime: Int? get() = note?.runtime
}

data class EpisodesState(
    val notes: Map<Int, Map<Int, EpisodeNote>> = emptyMap(),
    val scores: Map<String, Double> = emptyMap(),
    val names: Map<Int, String> = emptyMap(),
    val query: String = "",
    val newestFirst: Boolean = false,
    /** A mark is being written. */
    val saving: Boolean = false,
    /** The last mark didn't arrive. */
    val unsaved: Boolean = false,
)

/**
 * What a show's list has besides its addon's episodes: better words and stills, scores, the
 * search, and marking. The season shown is the title's.
 */
class EpisodesModel(
    scope: CoroutineScope,
    private val title: TitleModel,
    private val desk: WatchingDesk,
    /** Null without a TMDB key, or for a child. */
    private val book: EpisodeBook? = null,
    /** TMDB's number of the show. */
    private val show: suspend () -> String? = { null },
    private val omdbKey: String? = null,
) : PageModel<EpisodesState>(scope, EpisodesState()) {
    private val asked = HashSet<Int>()

    /** A season's words and scores, once it is looked at. */
    fun need(season: Int) {
        val book = book ?: return
        if (!asked.add(season)) return
        scope.launch {
            val id = attempt { show() } ?: return@launch
            val notes = attempt { book.season(id, season) }.orEmpty()
            if (notes.isEmpty()) asked.remove(season) else set { copy(notes = this.notes + (season to notes)) }
            if (names.isEmpty()) attempt { book.seasonNames(id) }?.let { n -> set { copy(names = n) } }
            val imdb = title.state.value.meta.let { it.imdb_id ?: it.id }.takeIf { it.startsWith("tt") }?.substringBefore(':')
            attempt { book.scores(imdb, season, omdbKey) }?.let { s -> set { copy(scores = scores + s) } }
        }
    }

    private val names get() = now.names

    private fun item(v: Video): EpisodeItem {
        val note = now.notes[v.season]?.get(v.episode)
        return EpisodeItem(v, note, now.scores["${v.season}:${v.episode}"])
    }

    /** The season's list, or every episode that matches the search. */
    fun items(): List<EpisodeItem> {
        val t = title.state.value
        val q = now.query.trim().lowercase()
        val list = if (q.isEmpty()) t.episodes else t.meta.videos.filter {
            q in it.label.lowercase() || q in it.overview.orEmpty().lowercase() || q == "${it.episode}" || q == "s${it.season}e${it.episode}"
        }
        return (if (now.newestFirst) list.reversed() else list).map(::item)
    }

    fun search(words: String) = set { copy(query = words) }
    fun reverse() = set { copy(newestFirst = !newestFirst) }

    private fun write(on: Boolean, mark: suspend () -> Set<String>?) = scope.launch {
        set { copy(saving = true, unsaved = false) }
        val keys = attempt { mark() }
        if (keys != null) title.marked(keys, on)
        set { copy(saving = false, unsaved = keys == null) }
    }

    fun mark(v: Video, on: Boolean) = write(on) { desk.episode(title.state.value.meta, v, on) }
    fun markSeason(on: Boolean) = write(on) { desk.season(title.state.value.meta, title.state.value.season, on) }
    fun markUpTo(v: Video) = write(true) { desk.upTo(title.state.value.meta, v) }
    fun markAllReleased() = write(true) { desk.allReleased(title.state.value.meta) }

    fun isUpcoming(v: Video): Boolean = v.released?.let(::isoMs)?.let { it > System.currentTimeMillis() } == true
}
