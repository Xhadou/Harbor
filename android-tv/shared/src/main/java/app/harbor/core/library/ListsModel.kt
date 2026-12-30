package app.harbor.core.library

import app.harbor.tv.Tracker
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

data class ListsState(
    val loading: Set<Tracker> = emptySet(),
    val failed: Set<Tracker> = emptySet(),
    val watchlist: List<LibraryEntry> = emptyList(),
    val history: List<LibraryEntry> = emptyList(),
    val simkl: SimklLists? = null,
    val anime: Map<Tracker, List<TrackedList>> = emptyMap(),
)

/** What a profile has with the services it is connected to. A child has none of it. */
class ListsModel(
    scope: CoroutineScope,
    private val lists: TrackerLists,
    private val kid: Boolean,
) : PageModel<ListsState>(scope, ListsState()) {
    /** The changes on their way, by the anime's number: quick presses go out as one. */
    private val sending = HashMap<Int, Job>()

    fun load(t: Tracker) = scope.launch {
        if (kid) return@launch
        set { copy(loading = loading + t, failed = failed - t) }
        val done = attempt {
            when (t) {
                Tracker.Trakt -> {
                    val (w, h) = lists.trakt()
                    set { copy(watchlist = w.map { it.saved }, history = h.map { it.saved }) }
                }
                Tracker.Simkl -> {
                    if (now.simkl == null) lists.simklKept()?.let { k -> set { copy(simkl = k) } }
                    val found = lists.simkl()
                    set { copy(simkl = found) }
                    lists.simklJoined()?.let { a -> set { copy(simkl = simkl?.copy(anime = a)) } }
                }
                else -> {
                    val found = lists.anime(t)
                    if (sending.isEmpty()) set { copy(anime = anime + (t to found)) }
                }
            }
        }
        set { copy(loading = loading - t, failed = if (done == null) failed + t else failed) }
    }

    /** Puts the entry as it now is in every list it stands in, and in the section of its status. */
    private fun put(t: Tracker, x: TrackedTitle) = set {
        val next = anime[t]?.map { list ->
            val at = list.items.indexOfFirst { it.media == x.media }
            val items = list.items.toMutableList()
            if (list.status != null && list.status != x.status) {
                if (at >= 0) items.removeAt(at)
            } else if (at >= 0) items[at] = x else if (list.status != null) items.add(0, x)
            list.copy(items = items)
        } ?: return@set this
        copy(anime = anime + (t to next))
    }

    fun change(x: TrackedTitle, t: Tracker, status: TrackedStatus? = null, progress: Int? = null, isPrivate: Boolean? = null, failed: () -> Unit = {}) {
        val before = now.anime[t]?.flatMap { it.items }?.firstOrNull { it.media == x.media } ?: x
        val done = if (status == TrackedStatus.entries.firstOrNull { it.name.equals("completed", true) } && status != null) before.total else null
        put(t, before.copy(status = status ?: before.status, progress = progress ?: done ?: before.progress, isPrivate = isPrivate ?: before.isPrivate))
        val earlier = sending[x.media]
        if (progress != null) earlier?.cancel()
        sending[x.media] = scope.launch {
            if (progress != null) delay(600) else earlier?.join()
            val saved = attempt { lists.set(x, t, status, progress, isPrivate) }
            if (saved == null) {
                put(t, before)
                failed()
            } else put(t, saved)
            sending.remove(x.media)
        }
    }

    fun remove(x: TrackedTitle, t: Tracker, failed: () -> Unit = {}) = scope.launch {
        val before = now.anime[t] ?: return@launch
        set { copy(anime = anime + (t to before.map { l -> l.copy(items = l.items.filter { it.media != x.media }) })) }
        if (attempt { lists.remove(x, t) } == null) {
            set { copy(anime = anime + (t to before)) }
            failed()
        }
    }
}
