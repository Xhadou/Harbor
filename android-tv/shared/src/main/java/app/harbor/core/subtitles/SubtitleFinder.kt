package app.harbor.core.subtitles

import app.harbor.core.base.tr
import app.harbor.tv.Meta
import app.harbor.tv.Stremio
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.net.URLEncoder
import java.security.MessageDigest

/**
 * Subtitles from outside the film. They are listed as soon as they are found and only fetched when one is picked, so a
 * film with sixty of them costs nothing (use-track-autoload.ts). All of it is called from the `scope`'s one thread.
 */
class SubtitleFinder(
    private val searching: SubtitleSearching,
    private val scope: CoroutineScope,
    /** A folder of the app's cache. */
    private val folder: File,
    private val catalog: suspend (type: String, id: String) -> List<Meta> = { type, id -> Stremio.catalog(Stremio.CINEMETA, type, id) },
    private val numbersOf: suspend (videoId: String, episode: Int?) -> AnimeNumbers? = { v, e -> AnimeNumberBook.shared.find(v, e, searching.http) },
) {
    /** What became of asking for one. */
    sealed interface Fetched {
        data class Ready(val file: String) : Fetched
        data object Translating : Fetched
        data object Limited : Fetched
        data object Failed : Fetched
    }

    data class State(
        val found: List<RankedSubtitle> = emptyList(),
        val searching: Boolean = false,
        val searched: Boolean = false,
        /** Being fetched now, by address. */
        val fetching: String? = null,
        /** Being translated by its add-on, and those that didn't work out, by address. */
        val translating: Set<String> = emptySet(),
        val refused: Map<String, Fetched> = emptyMap(),
        /** What a search over again brought. */
        val note: String? = null,
        /** The file each fetched one became, so its track is known in the player's list. */
        val files: Map<String, String> = emptyMap(),
    )

    private val mutable = MutableStateFlow(State())
    val state: StateFlow<State> = mutable.asStateFlow()

    /** When the lines of a fetched one show, by address. */
    val cues = HashMap<String, List<SubCue>>()
    var playing: SyncFilm? = null
        private set
    var langs: List<String> = emptyList()
        private set
    private var work: Job? = null
    private val waiting = HashMap<String, Job>()

    /** The search by a title's name, kept with the film so the panel shows it as it was left. */
    val search: SubtitleSearch by lazy { SubtitleSearch(this, scope) }

    /** How the subtitle sites count this episode. */
    val numbers: AnimeNumbers? get() = playing?.numbers

    private val tags: ReleaseTags get() = playing?.tags ?: ReleaseTags("")

    /** Begins with a film. `ready` runs once everything has answered. */
    fun begin(film: SyncFilm?, langs: List<String>, ready: () -> Unit = {}) {
        work?.cancel()
        dropTranslations()
        mutable.value = State()
        cues.clear()
        this.langs = langs
        playing = film
        search.reset()
        if (film != null) run(everywhere = false, ready)
    }

    /** Asks every source once more, those without a key too. */
    fun again() {
        val before = state.value.found.size
        mutable.update { it.copy(note = null) }
        run(everywhere = true) {
            val more = state.value.found.size - before
            mutable.update { it.copy(note = if (more > 0) tr("Added {count} more subtitles.", "count" to more) else tr("No new subtitles found beyond what is already listed.")) }
        }
    }

    private fun run(everywhere: Boolean, ready: () -> Unit) {
        if (playing == null) return
        work?.cancel()
        mutable.update { it.copy(searching = true) }
        val had = state.value.found.map { it.subtitle }
        val langs = langs
        work = scope.launch {
            val first = playing ?: return@launch
            if (first.numbers == null) {
                numbersOf(first.videoId, first.episode)?.let { n -> playing = playing?.copy(numbers = n) }
            }
            val film = playing ?: return@launch
            val tags = film.tags
            searching.online.run(film.query(langs), searching.addons, tags, everywhere = everywhere, again = everywhere).collect { all ->
                val next = withContext(Dispatchers.Default) { SubtitleChoice.ranked(all + had, langs, tags) }
                ensureActive()
                mutable.update { it.copy(found = next) }
            }
            mutable.update { it.copy(searching = false, searched = true) }
            ready()
        }
    }

    /** One title's, each time a source answers, and how many are still out. `own`: the film on screen, by all that is known of it. */
    fun look(title: Meta, season: Int?, episode: Int?, own: Boolean): Flow<Pair<List<RankedSubtitle>?, Int>> = channelFlow {
        val show = title.type != "movie"
        val s = if (show) season ?: 1 else null
        val e = if (show) episode ?: 1 else null
        val other = SyncFilm("", title, if (title.id.isEmpty()) "" else if (show) "${title.id}:$s:$e" else title.id, s, e)
        val film = if (own) playing ?: other else other
        val tags = if (own) film.tags else tags(SubtitleSearch.Target(title, season, episode))
        val langs = langs
        var left = 0
        searching.online.run(film.query(langs), searching.addons, tags, everywhere = true, left = { n ->
            left = n
            trySend(null to n)
        }).collect { all -> send(withContext(Dispatchers.Default) { SubtitleChoice.ranked(all, langs, tags) } to left) }
    }

    /** What a subtitle's release is held against: the film's own, or only the name of another title. */
    fun tags(t: SubtitleSearch.Target?): ReleaseTags {
        val film = playing
        if (t == null || film == null || (t.title.id == film.title.id && t.season == film.countedSeason && t.episode == film.countedEpisode)) return tags
        return ReleaseTags(t.title.name, t.season, t.episode)
    }

    /** Titles by what was typed, the best first. */
    suspend fun titles(q: TitleQuery): List<Meta> = coroutineScope {
        if (!q.canSearch) return@coroutineScope emptyList()
        val id = "top/search=" + URLEncoder.encode(q.title, "UTF-8").replace("+", "%20")
        suspend fun of(type: String) = runCatchingSubtitle { catalog(type, id) } ?: emptyList()
        val films = async { of("movie") }
        val shows = async { of("series") }
        val all = (shows.await().take(12) + films.await().take(12)).filter { it.id.startsWith("tt") }.distinctBy { it.id }
        q.ranked(all, playing?.title?.id) { TitleQuery.Facts(it.id, it.name, it.type == "movie", it.releaseInfo?.take(4)) }.take(8)
    }

    /** Fetched before, wanted afresh: an add-on may have a better one by now. */
    fun forget(s: OnlineSubtitle) {
        cues.remove(s.url)
        mutable.update { it.copy(files = it.files - s.url, refused = it.refused - s.url) }
    }

    /** Those the player may start with by itself, best first. */
    val automatic: List<OnlineSubtitle>
        get() = SubtitleChoice.automatic(state.value.found.map { it.subtitle }, langs, tags, playing?.countedSeason, playing?.countedEpisode)

    /** How surely one fits this release. */
    fun sureness(s: OnlineSubtitle): Int = SubtitleChoice.sureness(s, tags)

    // Fetching

    /**
     * Fetches one to a file of our own. Not by the player: it would send the film's headers along, and those can hold
     * the viewer's sign-in to where the film is.
     */
    suspend fun fetch(s: OnlineSubtitle, duration: Double? = null): Fetched {
        state.value.files[s.url]?.let { return Fetched.Ready(it) }
        mutable.update { it.copy(fetching = s.url, refused = it.refused - s.url) }
        val film = playing
        val hints = SubtitleHints(
            format = SubtitleFile.Format.entries.firstOrNull { it.name == s.format }, encoding = s.encoding, lang = SubLang.offered(s.lang) ?: s.lang,
            season = film?.countedSeason ?: film?.season, episode = film?.countedEpisode ?: film?.episode, release = s.releaseName ?: film?.release,
            file = s.rawFilename ?: film?.release, duration = duration,
        )
        val out = try {
            val ready = searching.download.fetch(s.url, hints, trusted = s.localTrusted == true)
            if (film?.key == playing?.key) cues[s.url] = ready.cues
            withContext(Dispatchers.IO) { write(ready, s.url) }?.let(Fetched::Ready) ?: Fetched.Failed
        } catch (e: SubtitleProblem) {
            when (e) {
                is SubtitleProblem.Translating -> Fetched.Translating
                is SubtitleProblem.Limited -> Fetched.Limited
                else -> Fetched.Failed
            }
        } finally {
            // Called off as well; the mark of another film's is not this one's to take.
            if (film?.key == playing?.key) mutable.update { if (it.fetching == s.url) it.copy(fetching = null) else it }
        }
        if (film?.key != playing?.key) return Fetched.Failed
        mutable.update {
            when (out) {
                is Fetched.Ready -> it.copy(files = it.files + (s.url to out.file))
                Fetched.Translating -> it
                else -> it.copy(refused = it.refused + (s.url to out))
            }
        }
        return out
    }

    /** A file the viewer opens, as one of ours in `folder`; null where it is no subtitle. */
    suspend fun own(name: String, bytes: ByteArray, folder: File): String? = runCatchingSubtitle {
        val ready = searching.download.own(name, bytes)
        withContext(Dispatchers.IO) {
            folder.mkdirs()
            File(folder, "own-${bytes.contentHashCode().toUInt().toString(16)}.${ready.format.name}").apply { writeText(ready.text) }.path
        }
    }

    private fun write(s: ReadySubtitle, url: String): String? = runCatching {
        folder.mkdirs()
        val name = MessageDigest.getInstance("SHA-256").digest(url.toByteArray()).take(10).joinToString("") { "%02x".format(it) }
        File(folder, "$name.${s.format.name}").apply { writeText(s.text) }.path
    }.getOrNull()

    // Translations (translation-jobs.ts)

    /** The add-on is still translating: asked again every half minute, for ten at most. */
    fun wait(s: OnlineSubtitle, duration: Double?, every: Long = 30_000, atMost: Long = 600_000, done: (String) -> Unit) {
        if (s.url in waiting) return
        mutable.update { it.copy(translating = it.translating + s.url) }
        waiting[s.url] = scope.launch {
            var last: Fetched = Fetched.Translating
            var waited = 0L
            while (last == Fetched.Translating && waited < atMost) {
                delay(every)
                waited += every
                last = fetch(s, duration)
                ensureActive()
            }
            waiting.remove(s.url)
            mutable.update { it.copy(translating = it.translating - s.url) }
            val l = last
            if (l is Fetched.Ready) done(l.file)
            else if (l == Fetched.Translating) mutable.update { it.copy(refused = it.refused + (s.url to Fetched.Failed)) }
        }
    }

    /** The viewer picked something else, or the film is another. */
    fun dropTranslations() {
        for (job in waiting.values) job.cancel()
        waiting.clear()
        mutable.update { it.copy(translating = emptySet()) }
    }

    fun stop() {
        work?.cancel()
        dropTranslations()
    }
}
