package app.harbor.core.titles

import app.harbor.core.library.KidsGate
import app.harbor.core.library.PageModel
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Opening
import app.harbor.tv.TitleExtras
import app.harbor.tv.TitleRatings
import app.harbor.tv.TmdbCollection
import app.harbor.tv.Video
import app.harbor.tv.openingEpisode
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.launch

/** What a title page asks of the app. */
interface TitleSource {
    suspend fun meta(m: Meta): Meta
    /** Where the profile left it. */
    suspend fun place(m: Meta): LibItem?
    /** The episodes ticked, as "season:episode", and whether a film was watched. */
    suspend fun watched(m: Meta, place: LibItem?): Pair<Set<String>, Boolean>
    suspend fun extras(m: Meta): TitleExtras? = null
    /** The same from the card alone, before the details; null where the card doesn't say enough. */
    suspend fun ahead(m: Meta): TitleExtras? = null
    suspend fun ratings(m: Meta): TitleRatings? = null
    suspend fun series(m: Meta): TmdbCollection? = null
}

data class TitleState(
    val meta: Meta,
    val failed: Boolean = false,
    /** A child's profile, and the title is over its age, or nobody could say (then [failed] too): nothing of it is shown. */
    val refused: Boolean = false,
    /** The page has its episodes and what was watched of them. */
    val arrived: Boolean = false,
    /** The details are there, a film's as well. */
    val loaded: Boolean = false,
    val place: LibItem? = null,
    val watched: Set<String> = emptySet(),
    val filmWatched: Boolean = false,
    val season: Int = 1,
    val opening: Opening? = null,
    val extras: TitleExtras? = null,
    val ratings: TitleRatings? = null,
    /** The film series it is part of. */
    val series: TmdbCollection? = null,
) {
    val isMovie: Boolean get() = meta.type == "movie"
    val seasons: List<Int>
        get() {
            val all = meta.videos.map { it.season }.toSet()
            return all.filter { it > 0 }.sorted() + if (0 in all) listOf(0) else emptyList()
        }
    val episodes: List<Video> get() = meta.videos.filter { it.season == season }.sortedBy { it.episode }
}

/**
 * What a title page loads, in the TV's order: the details, then where the profile left it and
 * what it has seen, then the episode the page opens on.
 */
class TitleModel(
    scope: CoroutineScope,
    private val asked: Meta,
    private val source: TitleSource,
    private val gate: KidsGate,
    /** The episode a link or a notice asked for. */
    private val videoId: String? = null,
    private val clock: () -> Long = System::currentTimeMillis,
) : PageModel<TitleState>(scope, TitleState(asked)) {
    /** Whoever chose a season keeps it. */
    private var seasonPicked = false

    fun start() = scope.launch { load() }

    suspend fun load() {
        set { copy(failed = false) }
        val may = try {
            gate.knows(asked.imdb_id ?: asked.id, asked.type)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            set { copy(refused = true, failed = gate.asks) }
            return
        }
        set { copy(refused = !may) }
        if (!may) return
        val early = scope.async { attempt { source.ahead(asked) } }
        val m = attempt { source.meta(asked) }
        if (m == null) set { copy(failed = true) } else set { copy(meta = merged(m)) }
        refresh()
        set { copy(arrived = !isMovie && m != null, loaded = m != null) }
        val shown = now.meta
        // Asked for as another title than the details say this is: asked again.
        val number = asked.tmdb ?: asked.id.takeIf { it.startsWith("tmdb:") }?.substringAfterLast(':')?.toLongOrNull()
        val same = shown.type == asked.type && (shown.tmdb == null || shown.tmdb == number)
        val extras = early.await()?.takeIf { same } ?: attempt { source.extras(shown) }
        val related = extras?.related?.let { gate.allowed(it) }
        set { copy(extras = extras?.let { TitleExtras(if (gate.viewer.isKid) emptyList() else it.cast, related.orEmpty(), it.clips, it.rating) }) }
        if (!gate.viewer.isKid) scope.launch { attempt { source.ratings(shown) }?.let { r -> set { copy(ratings = r) } } }
        val series = attempt { source.series(shown) } ?: return
        val parts = gate.allowed(series.parts)
        if (parts.size > 1) set { copy(series = TmdbCollection(series.id, series.name, series.overview, series.poster, series.backdrop, parts)) }
    }

    /** Details that arrived win; what the card already had fills what they lack. The pictures stay the card's. */
    private fun merged(m: Meta) = m.copy(
        poster = asked.poster ?: m.poster, background = asked.background ?: m.background, logo = m.logo ?: asked.logo,
        origin = asked.origin ?: m.origin,
    )

    suspend fun refresh() {
        val m = now.meta
        val place = attempt { source.place(m) }
        val (episodes, film) = attempt { source.watched(m, place) } ?: (now.watched to now.filmWatched)
        set { copy(place = place, watched = episodes, filmWatched = film) }
        if (now.isMovie) return
        open()
    }

    private fun open() {
        val partWay = now.place?.takeIf { (it.state?.timeOffset ?: 0) > 0 }
        // Specials are only opened when one was asked for.
        val special = videoId != null && now.meta.videos.any { it.id == videoId && it.season == 0 }
        val listed = now.meta.videos.filter { it.season > 0 || special }.sortedWith(compareBy({ it.season }, { it.episode }))
        val opening = openingEpisode(listed.ifEmpty { now.meta.videos }, now.watched, videoId, partWay, now.place, clock())
        set { copy(opening = opening, season = if (seasonPicked) season else opening?.episode?.season ?: seasons.firstOrNull() ?: 1) }
    }

    fun pick(season: Int) {
        seasonPicked = true
        set { copy(season = season) }
    }

    /** After a mark was written. */
    fun marked(keys: Set<String>, on: Boolean) {
        set { copy(watched = if (on) watched + keys else watched - keys) }
        if (!now.isMovie) open()
    }

    fun filmMarked(on: Boolean) = set { copy(filmWatched = on) }

    /** Where a film or this episode was left, when it isn't finished. */
    fun resumeMs(videoId: String): Long? {
        val s = now.place?.state ?: return null
        return s.timeOffset.takeIf { it > 5_000 && (now.isMovie || s.video_id == null || s.video_id == videoId) }
    }
}
