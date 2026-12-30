package app.harbor.core.browse

import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/**
 * "Top Picks for You" on Anime: others on each visit. What the next visit shows is made during this
 * one, so the row stands at once and doesn't change under who is looking at it.
 */
class AnimePicksModel(
    private val picker: AnimePicker,
    private val store: KeyStore,
    profile: String,
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
    watched: (Meta) -> Boolean = { false },
) {
    @Serializable
    private data class Card(val id: String, val type: String, val name: String, val poster: String? = null, val background: String? = null) {
        constructor(m: Meta) : this(m.id, m.type, m.name, m.poster, m.background)
        fun meta() = Meta(id = id, type = type, name = name, poster = poster, background = background)
    }

    @Serializable
    private data class Kept(
        val now: List<Card> = emptyList(), val next: List<Card> = emptyList(), val shown: ShownPicks = ShownPicks(),
        /** What [next] was made for, and when. */
        val tuning: String = "", val made: Long = 0,
    )

    private val key = "anime.picks.$profile"
    private var kept = store.string(key)?.let { runCatching { json.decodeFromString<Kept>(it) }.getOrNull() } ?: Kept()
    private val shown = MutableStateFlow(kept.next.ifEmpty { kept.now }.map(Card::meta).filterNot(watched))
    val items: StateFlow<List<Meta>> = shown.asStateFlow()
    private var making: Pair<String, Job>? = null
    /** What the row was filled for: the page as it was opened, and its tuning. */
    private var stands: Pair<String, String>? = null

    /**
     * The page was opened, or tuned. Asked for once the page's own rows are there: MyAnimeList answers one question at a
     * time. [visit] is the opening of the page: back on it from a title, the row stays as it was.
     */
    fun load(tuning: AnimeTuning, visit: String, watching: List<Meta>, finished: List<Meta>, hero: List<Meta>, seen: (Meta) -> Boolean) {
        val mark = "${tuning.genres.take(3)}|${tuning.hiddenOrigins.sorted()}|${tuning.hideWatched}"
        if (stands == visit to mark || making?.let { it.first == mark && it.second.isActive } == true) return
        val gone = if (tuning.hideWatched) seen else { _ -> false }
        val taken = (hero + watching).mapTo(HashSet()) { it.id }
        val ready = if (kept.tuning == mark && now() - kept.made < DAY_MS) kept.next.map(Card::meta).filter { !gone(it) && it.id !in taken } else emptyList()
        if (ready.isNotEmpty()) { show(ready); stands = visit to mark }
        making?.second?.cancel()
        making = mark to scope.launch {
            suspend fun make() = picker.picks(tuning, watching, finished, hero, seen = gone, shown = kept.shown).filter { it.id !in taken }
            if (ready.isEmpty()) {
                val first = make()
                // Nothing came: the page opened again asks again.
                if (first.isEmpty()) return@launch
                show(first)
                stands = visit to mark
            }
            keep(kept.copy(next = make().map(::Card), tuning = mark, made = now()))
        }
    }

    private fun show(picks: List<Meta>) {
        shown.value = picks
        keep(kept.copy(now = picks.map(::Card), next = emptyList(), shown = kept.shown.show(picks.map { it.name }, now())))
    }

    private fun keep(k: Kept) {
        kept = k
        store.set(key, json.encodeToString(k))
    }

    private companion object { val json = Json { ignoreUnknownKeys = true } }
}
