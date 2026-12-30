package app.harbor.tv

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

/** A catalog that is a row on Movies or Shows, with the name it has there and the addon it is from; none for Harbor's own. */
internal data class CatalogRow(val title: String, val base: String, val id: String, val addon: String?) {
    val key: String get() = "$base|$id"
}

/** Addon catalogs shown as rows on Movies and Shows, unless there are more addons than this. */
internal const val MAX_ADDON_ROWS = 24

/** Titles kept of one catalog: a page of one is a hundred, and some addons send all they have. */
private const val MAX_ROW_TITLES = 100

/**
 * The addons' own catalogs of this type, as rows: what each addon chose to list (trending, new, a
 * provider's titles). Cinemeta's are the page's own already; ones that need a search or a list of
 * ids can't be a row. Every addon has its first before any has a second, so none is left out. One
 * whose name is on the page already, among `taken` or another addon's, has its addon's name too.
 */
internal fun addonRows(addons: List<Addon>, type: String, taken: List<String>, max: Int = MAX_ADDON_ROWS): List<CatalogRow> {
    val lists = addons.filter { !it.base.contains("cinemeta") }.distinctBy { it.base }
        .map { a -> a to a.catalogs.filter { it.type == type && it.browsable }.distinctBy { it.id } }.filter { it.second.isNotEmpty() }
    val room = maxOf(max, lists.size)
    val share = IntArray(lists.size)
    var left = room
    while (left > 0) {
        val before = left
        for (i in lists.indices) if (left > 0 && share[i] < lists[i].second.size) { share[i]++; left-- }
        if (left == before) break
    }
    val chosen = lists.flatMapIndexed { i, (a, catalogs) -> catalogs.take(share[i]).map { a to it } }
    fun nameOf(a: Addon, c: Catalog) = c.name.trim().ifEmpty { a.name }
    val often = chosen.groupingBy { (a, c) -> nameOf(a, c).lowercase() }.eachCount()
    val used = taken.mapTo(HashSet()) { it.lowercase() }
    return chosen.map { (a, c) ->
        val name = nameOf(a, c)
        val plain = if ((often[name.lowercase()] ?: 0) > 1 || name.lowercase() in used) "$name · ${a.name}" else name
        val title = generateSequence(1) { it + 1 }.map { if (it == 1) plain else "$plain $it" }.first { used.add(it.lowercase()) }
        CatalogRow(title, a.base, c.id, a.name)
    }
}

/**
 * Hands over what `loads` bring, in their order. One that is slow holds back the ones after it for
 * `patience` at the most, counted from when they were there; it comes after them then, since what
 * was handed over is on the screen and must not move.
 */
internal suspend fun <T> landing(loads: List<Deferred<T>>, patience: Long, land: (List<Pair<Int, T>>) -> Unit) = coroutineScope {
    // Its index when a load is there, and its index again, negative, once it has waited enough.
    val news = Channel<Int>(Channel.UNLIMITED)
    val here = BooleanArray(loads.size) { loads[it].isCompleted }
    val landed = BooleanArray(loads.size)
    val waited = BooleanArray(loads.size)
    val start = here.copyOf()
    loads.forEachIndexed { i, d ->
        launch {
            if (!start[i]) { d.join(); news.send(i) }
            delay(patience)
            news.send(-1 - i)
        }
    }
    while (true) {
        // As far as they go without a gap, and up to the last that has waited enough.
        val gap = loads.indices.firstOrNull { !here[it] && !landed[it] } ?: loads.size
        val due = loads.indices.lastOrNull { waited[it] } ?: -1
        val now = loads.indices.filter { here[it] && !landed[it] && (it < gap || it <= due) }
        now.forEach { landed[it] = true }
        if (now.isNotEmpty()) land(now.map { it to loads[it].await() })
        if (landed.all { it }) break
        var n: Int? = news.receive()
        while (n != null) {
            if (n >= 0) here[n] = true else waited[-1 - n] = true
            n = news.tryReceive().getOrNull()
        }
    }
    coroutineContext.cancelChildren()
}

/**
 * The rows of Movies or Shows. Each catalog is asked for once and kept; one that failed is asked
 * for again when the page is opened again. While the page is on screen its rows stay as they are
 * and new ones only join at the end; opened anew after the addons changed, it is put in order.
 * `show` has the rows, whether more are coming, and whether any of them failed.
 */
internal class PlaceRows(
    private val scope: CoroutineScope,
    private val on: CoroutineDispatcher = Dispatchers.Default,
    private val ask: suspend (CatalogRow) -> List<Meta>,
    private val show: (rows: List<Row>, busy: Boolean, failed: Boolean) -> Unit,
) {
    private var plan: List<CatalogRow> = emptyList()
    /** What came back, by catalog: an empty list for one that has nothing. */
    private val got = HashMap<String, List<Meta>>()
    private val shown = LinkedHashMap<String, Row>()
    private val asking = HashMap<String, Deferred<List<Meta>?>>()
    // One addon isn't asked for all its rows at once, and a slow one keeps only itself waiting.
    private val gates = HashMap<String, Semaphore>()
    private var job: Job? = null

    /** Shows the rows of `wanted`. True when the page was put in a new order. */
    fun follow(wanted: List<CatalogRow>, onScreen: Boolean): Boolean {
        val changed = wanted != plan
        if (!changed && job?.isActive == true) return false
        if (!changed && wanted.all { it.key in got }) { show(shown.values.toList(), false, false); return false }
        val anew = changed && !onScreen
        plan = wanted
        if (anew) {
            shown.clear()
            val keys = wanted.mapTo(HashSet()) { it.key }
            got.keys.retainAll(keys)
        }
        job?.cancel()
        job = scope.launch {
            val left = wanted.filter { it.key !in shown && got[it.key]?.isEmpty() != true }
            var failed = false
            show(shown.values.toList(), true, false)
            landing(left.map(::request), PATIENCE_MS) { landed ->
                for ((i, items) in landed) {
                    val c = left[i]
                    if (items == null) { failed = true; continue }
                    got[c.key] = items
                    if (items.isNotEmpty() && shown.values.none { it.title == c.title }) shown[c.key] = Row(c.title, items, c.addon)
                }
                show(shown.values.toList(), true, failed)
            }
            show(shown.values.toList(), false, failed)
        }
        return anew
    }

    /** Another profile, or another login: nothing of the last one stays. */
    fun forget() {
        job?.cancel()
        asking.values.forEach { it.cancel() }
        asking.clear(); shown.clear(); got.clear(); gates.clear()
        plan = emptyList()
    }

    /** null when it couldn't be read. */
    private fun request(c: CatalogRow): Deferred<List<Meta>?> {
        got[c.key]?.let { return CompletableDeferred(it) }
        asking[c.key]?.takeIf { it.isActive }?.let { return it }
        val gate = gates.getOrPut(c.base) { Semaphore(4) }
        return scope.async(on) {
            // The episodes some catalogs send along are nothing a row shows.
            try { gate.withPermit { ask(c) }.filter { it.id.isNotEmpty() }.take(MAX_ROW_TITLES).map { if (it.videos.isEmpty()) it else it.copy(videos = emptyList()) }.distinctBy { it.id } }
            catch (e: CancellationException) { throw e } catch (e: Throwable) { null }
        }.also { asking[c.key] = it }
    }

    private companion object {
        const val PATIENCE_MS = 2_500L
    }
}
