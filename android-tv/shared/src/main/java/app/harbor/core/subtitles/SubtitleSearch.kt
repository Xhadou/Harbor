package app.harbor.core.subtitles

import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.Locale

/** Looking for a subtitle by a title's name (subtitle-menu/search-section.tsx). */
class SubtitleSearch(private val finder: SubtitleFinder, private val scope: CoroutineScope) {
    data class Target(val title: Meta, val season: Int?, val episode: Int?) {
        val isShow: Boolean get() = title.type != "movie"
    }

    data class Group(val id: String, val items: List<RankedSubtitle>)

    data class State(
        val query: String = "",
        val target: Target? = null,
        /** Another title than the one on screen, or another of its episodes. */
        val isOther: Boolean = false,
        val suggestions: List<Meta> = emptyList(),
        val suggesting: Boolean = false,
        val found: List<RankedSubtitle>? = null,
        val asked: Int = 0,
        val left: Int = 0,
        val busy: Boolean = false,
        val hidesHI: Boolean = false,
        val forcedOnly: Boolean = false,
        val bySource: Boolean = false,
    ) {
        val filters: Int get() = listOf(hidesHI, forcedOnly, bySource).count { it }
        val shown: List<RankedSubtitle>
            get() = found.orEmpty().filter { r -> !(hidesHI && r.subtitle.hearingImpaired == true) && !(forcedOnly && r.subtitle.forced != true) }

        /** By language: those wanted first, then what an add-on would translate, then the rest. */
        fun groups(langs: List<String>): List<Group> {
            val by = LinkedHashMap<String, MutableList<RankedSubtitle>>()
            for (r in shown) {
                val k = if (SubLang.isOffer(r.subtitle.lang)) r.subtitle.lang else SubtitleLine.key(r.subtitle.lang)
                by.getOrPut(k) { mutableListOf() }.add(r)
            }
            fun tier(l: String) = if (SubLang.isOffer(l)) 1 else if (SubLang.score(l, langs) >= 0 && langs.isNotEmpty()) 0 else 2
            return by.keys.sortedBy(::tier).map { l ->
                val items = by.getValue(l)
                Group(l, if (bySource) items.sortedBy { it.subtitle.source.name } else items)
            }
        }
    }

    private val mutable = MutableStateFlow(State())
    val state: StateFlow<State> = mutable.asStateFlow()
    private var playing: Target? = null
    private var work: Job? = null
    private var typing: Job? = null

    private fun aimed(t: Target?) = mutable.update { it.copy(target = t, isOther = t != playing) }

    /** Another film: nothing of the last one's search stays. */
    fun reset() {
        work?.cancel()
        typing?.cancel()
        playing = null
        mutable.value = State()
    }

    /** Opened: with what the player already found for its film, as long as nothing else was looked for. */
    fun open() {
        val film = finder.playing ?: return
        if (state.value.target != null) return
        val show = film.title.type != "movie"
        val t = Target(film.title, if (show) film.countedSeason ?: film.season else null, if (show) film.countedEpisode ?: film.episode else null)
        playing = t
        aimed(t)
        mutable.update { it.copy(query = named(t)) }
        if (finder.state.value.searched) mutable.update { it.copy(found = finder.state.value.found) } else run()
    }

    private fun named(t: Target): String {
        val s = t.season ?: return t.title.name
        val e = t.episode ?: return t.title.name
        return t.title.name + String.format(Locale.ROOT, " S%02dE%02d", s, e)
    }

    fun filter(hidesHI: Boolean = state.value.hidesHI, forcedOnly: Boolean = state.value.forcedOnly, bySource: Boolean = state.value.bySource) =
        mutable.update { it.copy(hidesHI = hidesHI, forcedOnly = forcedOnly, bySource = bySource) }

    // Which title

    fun typed(text: String) {
        mutable.update { it.copy(query = text) }
        typing?.cancel()
        val q = TitleQuery.of(text)
        if (!q.canSearch) return mutable.update { it.copy(suggestions = emptyList(), suggesting = false) }
        mutable.update { it.copy(suggesting = true) }
        typing = scope.launch {
            delay(250)
            val all = finder.titles(q)
            mutable.update { it.copy(suggestions = all, suggesting = false) }
        }
    }

    fun dropSuggestions() {
        typing?.cancel()
        mutable.update { it.copy(suggestions = emptyList(), suggesting = false) }
    }

    fun pick(t: Meta) {
        val q = TitleQuery.of(state.value.query)
        val show = t.type != "movie"
        val now = state.value.target
        aim(Target(t, if (show) q.season ?: now?.season ?: 1 else null, if (show) q.episode ?: now?.episode ?: 1 else null))
    }

    /** Return, or the button: the title that fits best what was typed. */
    fun enter() {
        val text = state.value.query
        val q = TitleQuery.of(text)
        dropSuggestions()
        val p = state.value.target
        if (p != null && (text == named(p) || !q.canSearch)) return run()
        work?.cancel()
        mutable.update { it.copy(busy = true, found = null) }
        work = scope.launch {
            // Nobody knows it: looked for by the bare name.
            val t = finder.titles(q).firstOrNull() ?: Meta(id = "", type = if (q.season == null) "movie" else "series", name = q.title, releaseInfo = q.year)
            val show = t.type != "movie"
            aim(Target(t, if (show) q.season ?: 1 else null, if (show) q.episode ?: 1 else null))
        }
    }

    fun back() {
        playing?.let(::aim)
    }

    fun step(season: Int = 0, episode: Int = 0) {
        val t = state.value.target ?: return
        aim(t.copy(season = maxOf(1, (t.season ?: 1) + season), episode = maxOf(1, (t.episode ?: 1) + episode)))
    }

    private fun aim(t: Target) {
        typing?.cancel()
        aimed(t)
        mutable.update { it.copy(query = named(t), suggestions = emptyList(), suggesting = false) }
        run()
    }

    // Looking

    private fun run() {
        val target = state.value.target ?: return
        work?.cancel()
        mutable.update { it.copy(busy = true, found = null, asked = 0, left = 0) }
        val own = target == playing
        work = scope.launch {
            // Pressed a few times over, an episode's number is asked for once.
            if (!own) delay(350)
            finder.look(target.title, target.season, target.episode, own).collect { (found, left) ->
                mutable.update { it.copy(found = found ?: it.found, left = left, asked = maxOf(it.asked, left)) }
            }
            mutable.update { it.copy(found = it.found ?: emptyList(), left = 0, busy = false) }
        }
    }

    companion object {
        /** Out for less than two weeks: there may be none yet. */
        fun tooNew(released: String?, now: Long = System.currentTimeMillis()): Boolean {
            val s = released ?: return false
            val at = runCatching { Instant.parse(s).toEpochMilli() }.getOrNull()
                ?: runCatching { LocalDate.parse(s.take(10)).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull() ?: return false
            return now - at < 14 * 86_400_000L
        }
    }
}
