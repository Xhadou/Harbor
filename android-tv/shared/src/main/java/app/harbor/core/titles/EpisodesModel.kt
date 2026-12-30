package app.harbor.core.titles

import app.harbor.core.base.tr
import app.harbor.core.library.PageModel
import app.harbor.core.library.WatchingDesk
import app.harbor.tv.Video
import app.harbor.tv.isoMs
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** One line or card of a show's list. */
data class EpisodeItem(
    val video: Video, val note: EpisodeNote? = null, val score: Double? = null, val imdb: Boolean = false, val filler: Boolean = false,
    /** Its place in the whole count, where all episodes stand in one. */
    val counted: Int? = null,
) {
    val runtime: Int? get() = note?.runtime
    val number: Int get() = counted ?: video.episode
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
    /** The orders TheTVDB has of the show. */
    val kinds: List<TvdbOrder.Kind> = emptyList(),
    /** The one that was chosen. */
    val kind: TvdbOrder.Kind? = null,
    val order: TvdbOrder? = null,
    /** The season of it that is shown. */
    val ordered: Int? = null,
    val arcs: List<StoryArc> = emptyList(),
    val byArc: Boolean = false,
    val arc: String? = null,
    val hidden: Set<String> = emptySet(),
    val showsHidden: Boolean = false,
) {
    /** Not in the addon's own seasons: those are what is marked as a whole. */
    val isReordered: Boolean get() = byArc && arcs.isNotEmpty() || order != null
    internal val arcNow: StoryArc? get() = if (byArc) arcs.firstOrNull { it.id == arc } ?: arcs.firstOrNull() else null
    internal val seasonNow: TvdbOrder.Season? get() = order?.let { o -> o.seasons.firstOrNull { it.number == ordered } ?: o.seasons.firstOrNull() }
}

/**
 * What a show's list has besides its addon's episodes: better words and stills, scores, other orders
 * of the same episodes, the hidden ones, the search, and marking. The season shown is the title's.
 * An episode is known by its place at the addon in every order, so its mark and its sources stay the same.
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
    private val choices: EpisodeChoices = EpisodeChoices(),
    private val today: () -> String = { LocalDate.now().toString() },
) : PageModel<EpisodesState>(scope, EpisodesState()) {
    private val asked = HashSet<Int>()
    private var opened = false
    private var turn = 0

    val hides: Boolean get() = choices.hides
    /** TMDB may be asked, so its order can be gone back to. */
    val hasBook: Boolean get() = book?.hasKey == true

    private val imdb: String?
        get() = title.state.value.meta.let { it.imdb_id ?: it.id }.takeIf { it.startsWith("tt") }?.substringBefore(':')

    private var known: List<Video>? = null
    private var places = emptyMap<SeasonEpisode, Video>()
    private var entry = false

    /** Goes through the title's episodes once, however often they are asked for. */
    private fun look() {
        val all = title.state.value.meta.videos
        if (all === known) return
        entry = all.any { it.aired != null || it.place == null }
        places = all.asReversed().mapNotNull { v -> v.place?.let { it to v } }.toMap()
        known = all
    }

    /** An anime addon's entry: a part of a show, or all of it as one season. */
    private val isEntry: Boolean get() { look(); return entry }
    /** The episodes by where they aired. */
    private val placed: Map<SeasonEpisode, Video> get() { look(); return places }

    /** What TheTVDB and TMDB have of the show beyond its seasons, once its details are there. */
    fun open() {
        if (opened) return
        opened = true
        scope.launch {
            val m = title.state.first { it.arrived }.meta
            if (choices.hides) set { copy(hidden = choices.hidden(m.id)) }
            val id = attempt { show() }
            val remote = imdb ?: id
            if (remote != null) {
                launch { reorder(remote) }
                if (choices.offersOrders) launch { attempt { choices.tvdb?.kinds(remote) }?.let { all -> set { copy(kinds = all.map { it.first }) } } }
            }
            if (id != null && book != null && choices.offersArcs) launch { attempt { book.arcs(id) }?.let { all -> set { copy(arcs = all) } } }
        }
    }

    private suspend fun reorder(remote: String) {
        val mine = ++turn
        val kind = choices.order
        val tvdb = choices.tvdb
        set { copy(kind = kind) }
        if (tvdb == null || kind == null) { set { copy(order = null, ordered = null) }; return }
        val language = Tvdb.language(choices.language)
        val all = attempt { tvdb.order(remote, kind, language) }
        val found = all?.let(::own)
        if (mine != turn) return
        set { copy(order = found, ordered = found?.let(::beginning)) }
        if (all == null || found == null || all.named) return
        val named = attempt { tvdb.named(all, remote, language) } ?: return
        if (mine == turn) set { copy(order = own(named)) }
    }

    /** Of an entry's show, only what the entry has. */
    private fun own(o: TvdbOrder): TvdbOrder? = if (isEntry) o.of(title.state.value.meta.videos, tr("Extras")) else o

    /** The season of an order that has the episode the page stands on. */
    private fun beginning(o: TvdbOrder): Int? {
        val at = title.state.value.opening?.episode?.place
        return (o.seasons.firstOrNull { s -> at != null && s.episodes.any { it.season == at.season && it.episode == at.episode } } ?: o.seasons.firstOrNull())?.number
    }

    fun choose(kind: TvdbOrder.Kind?) {
        choices.choose(kind)
        set { copy(kind = kind) }
        scope.launch { (imdb ?: attempt { show() })?.let { reorder(it) } }
    }

    fun byArc(on: Boolean) = set { copy(byArc = on) }
    fun showHidden(on: Boolean) = set { copy(showsHidden = on) }

    fun hide(v: Video, on: Boolean) {
        choices.hide(title.state.value.meta.id, v, on)
        set { (if (on) hidden + v.key else hidden - v.key).let { copy(hidden = it, showsHidden = showsHidden && it.isNotEmpty()) } }
    }

    /** An episode's words and scores, once it is looked at: with those of its season. */
    fun need(v: Video) { v.place?.let { ask(it.season) } }

    /** Those of the addon's season. An entry's episodes say themselves where they aired. */
    fun need(season: Int) { if (!isEntry) ask(season) }

    private fun ask(season: Int) {
        val book = book ?: return
        if (!asked.add(season)) return
        scope.launch {
            val id = attempt { show() }
            if (id == null) { if (book.hasKey) asked.remove(season) } else {
                val notes = attempt { book.season(id, season) }.orEmpty()
                if (notes.isEmpty()) asked.remove(season) else set { copy(notes = this.notes + (season to notes)) }
                if (now.names.isEmpty()) attempt { book.seasonNames(id) }?.let { n -> set { copy(names = n) } }
            }
            attempt { book.scores(imdb, season, omdbKey) }?.let { s -> set { copy(scores = scores + s) } }
        }
    }

    private fun item(v: Video, over: EpisodeNote? = null, counted: Int? = null): EpisodeItem {
        val at = v.place
        val note = at?.let { now.notes[it.season]?.get(it.episode) }
        val score = at?.let { now.scores["${it.season}:${it.episode}"] }
        val shown = v.noted(note).noted(over).copy(thumbnail = note?.still ?: v.thumbnail ?: over?.still)
        return EpisodeItem(shown, EpisodeNote(runtime = over?.runtime ?: note?.runtime), score ?: note?.vote, imdb = score != null, counted = counted)
    }

    /** The group's list, or every episode that matches the search. */
    fun items(): List<EpisodeItem> {
        val t = title.state.value
        val q = now.query.trim().lowercase()
        if (q.isNotEmpty()) return t.meta.videos.map(::item).filter { (v) ->
            v.season > 0 && (q in v.label.lowercase() || q in v.overview.orEmpty().lowercase() || q in "${v.episode}" || q in "s${v.season}e${v.episode}")
        }.distinctBy { it.video.id }.sortedWith(compareBy({ it.video.season }, { it.video.episode }))
        fun video(season: Int, episode: Int) = placed[SeasonEpisode(season, episode)] ?: Video(id = "${imdb ?: t.meta.id}:$season:$episode", season = season, episode = episode)
        val arc = now.arcNow
        val part = now.seasonNow
        val list = when {
            arc != null -> arc.episodes.map { item(video(it.season, it.episode)) }
            // What TheTVDB hasn't got stands under the addon's own numbers.
            part?.number == TvdbOrder.REST -> t.meta.videos.associateBy { it.key }.let { all -> part.episodes.mapNotNull { e -> all["${e.season}:${e.episode}"]?.let { item(it) } } }
            part != null -> part.episodes.map { item(video(it.season, it.episode), it.note, it.absolute.takeIf { now.order?.kind?.isOneCount == true }) }
            else -> t.episodes.map { item(it) }.let { if (now.newestFirst) it.reversed() else it }
        }
        return list.distinctBy { it.video.id }.filter { now.showsHidden || it.video.key !in now.hidden }
    }

    fun search(words: String) = set { copy(query = words) }
    fun reverse() = set { copy(newestFirst = !newestFirst) }

    // Groups

    fun group(): EpisodeGroup.Key =
        now.arcNow?.let { EpisodeGroup.Key.Arc(it.id) } ?: now.seasonNow?.let { EpisodeGroup.Key.Ordered(it.number) } ?: EpisodeGroup.Key.Season(title.state.value.season)

    fun groups(): List<EpisodeGroup> {
        if (now.byArc && now.arcs.isNotEmpty()) return now.arcs.map { EpisodeGroup(EpisodeGroup.Key.Arc(it.id), it.name, null, count(it.episodes.size)) }
        val day = today()
        now.order?.let { o ->
            return o.seasons.map { s ->
                val key = EpisodeGroup.Key.Ordered(s.number)
                if (s.name == "All Episodes") return@map EpisodeGroup(key, tr("All Episodes"), null, count(s.episodes.size))
                val (name, pill) = named(s.number, if (s.isGeneric && o.kind == TvdbOrder.Kind.aired) now.names[s.number] ?: s.name else s.name)
                val runs = SeasonDays.isRunning(s.dates?.second, day)
                val months = EpisodeText.months(s.dates?.first, s.dates?.second, runs)
                EpisodeGroup(key, name, pill, listOfNotNull(count(s.episodes.size), months).joinToString(" · "), if (runs) tr("Ongoing") else null)
            }
        }
        val t = title.state.value
        val by = t.meta.videos.groupBy { it.season }
        return t.seasons.map { n ->
            val all = by[n].orEmpty()
            val (name, pill) = named(n, if (isEntry) null else now.names[n])
            val year = all.mapNotNull { it.released }.minOrNull()?.take(4)
            EpisodeGroup(
                EpisodeGroup.Key.Season(n), name, pill, listOfNotNull(count(all.size), year).joinToString(" · "),
                if (n > 0 && SeasonDays.isNew(n, t.meta.videos, day)) tr("New") else null,
            )
        }
    }

    private fun named(n: Int, name: String?): Pair<String, String?> {
        val plain = if (n == 0) tr("Specials") else tr("Season {n}", "n" to n)
        return if (name == null || isGenericSeason(name, n)) plain to null else name to plain.takeIf { n > 0 }
    }

    private fun count(n: Int) = if (n == 1) tr("{n} episode", "n" to 1) else tr("{n} episodes", "n" to n)

    fun pick(key: EpisodeGroup.Key) {
        when (key) {
            is EpisodeGroup.Key.Season -> title.pick(key.number)
            is EpisodeGroup.Key.Arc -> set { copy(arc = key.id) }
            is EpisodeGroup.Key.Ordered -> {
                set { copy(ordered = key.number) }
                if (!isEntry && key.number in title.state.value.seasons && now.order?.kind == TvdbOrder.Kind.aired) title.pick(key.number)
            }
        }
    }

    // Marks

    private fun write(on: Boolean, mark: suspend () -> Set<String>?) = scope.launch {
        set { copy(saving = true, unsaved = false) }
        val keys = attempt { mark() }
        if (keys != null) title.marked(keys, on)
        set { copy(saving = false, unsaved = keys == null) }
    }

    private val meta get() = title.state.value.meta

    fun mark(v: Video, on: Boolean) = write(on) { desk.episode(meta, v, on) }
    fun markSeason(on: Boolean) = write(on) { desk.season(meta, title.state.value.season, on) }
    fun markUpTo(v: Video) = write(true) { desk.upTo(meta, v) }
    fun markAllReleased(on: Boolean = true) = write(on) { desk.allReleased(meta, on) }

    fun isUpcoming(v: Video): Boolean = v.released?.let(::isoMs)?.let { it > System.currentTimeMillis() } == true
}

private val stands = Regex("(?i)(tba|tbd|tbc|n/?a|unknown|to be announced|to be determined)\\b")
private val nameless = Regex("(?i)(episode|ep\\.?|folge|épisode|episodio|episódio|#|第)\\s*\\d+(\\s*(話|集|回))?")

/** The first that says something; what stands in for a name only where nothing does. */
private fun best(all: List<String?>, name: Boolean = false): String? {
    val some = all.mapNotNull { it?.trim()?.ifEmpty { null } }
    return some.firstOrNull { !stands.matchesAt(it, 0) && !(name && nameless.matches(it)) } ?: some.firstOrNull()
}

/** The episode in the words of whoever knows it better. */
fun Video.noted(n: EpisodeNote?): Video = if (n == null) this else copy(
    title = best(listOf(n.name, title ?: name), name = true),
    overview = best(listOf(n.overview, overview)),
    thumbnail = n.still ?: thumbnail,
    // A day alone is no time to those who read one.
    released = released ?: n.aired?.let { if (it.length == 10) "${it}T00:00:00.000Z" else it },
)
