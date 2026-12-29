package app.harbor.tv

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withTimeoutOrNull

/** What Home needs of a show's page: its episodes, without their stories. */
internal class ShowPage(val videos: List<Video>, val poster: String?, val genres: List<String>)

/**
 * The pages of the shows the profile follows, for Continue Watching's next episode, New episodes and
 * Coming soon: each asked for once in six hours, as a show's schedule doesn't change by the minute.
 * The last one stands in for one that doesn't answer.
 */
internal class ShowPages(
    private val scope: CoroutineScope,
    private val on: CoroutineDispatcher = Dispatchers.Default,
    private val now: () -> Long = System::currentTimeMillis,
    private val ask: suspend (LibItem) -> Meta,
) {
    private class Kept(val page: ShowPage?, val askAgainAt: Long)
    private val kept = object : LinkedHashMap<String, Kept>(64, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Kept>?) = size > MAX
    }
    private val asking = HashMap<String, Deferred<Unit>>()
    // A few at a time: these are read while the rows of Home are still coming in.
    private val gate = Semaphore(3)

    /** The pages there are after `waitMs` at the most. One still on its way goes on coming ([settle]). */
    suspend fun of(shows: List<LibItem>, waitMs: Long): Map<String, ShowPage> {
        withTimeoutOrNull(waitMs) { settle(shows) }
        return synchronized(kept) { shows.mapNotNull { s -> kept[s._id]?.page?.let { s._id to it } }.toMap() }
    }

    /** Every page asked for that is due, and waited for. */
    suspend fun settle(shows: List<LibItem>) {
        synchronized(kept) {
            shows.distinctBy { it._id }.mapNotNull { s -> asking[s._id] ?: if (now() >= (kept[s._id]?.askAgainAt ?: 0L)) start(s) else null }
        }.awaitAll()
    }

    /** Whether any of them is still on its way. */
    fun waitsFor(shows: List<LibItem>): Boolean = synchronized(kept) { shows.any { it._id in asking } }

    /** Other addons, or another profile's: a page may come from elsewhere now. */
    fun forget() = synchronized(kept) { kept.clear() }

    private fun start(show: LibItem): Deferred<Unit> {
        val job = scope.async(on, start = kotlinx.coroutines.CoroutineStart.LAZY) {
            val meta = try { gate.withPermit { ask(show) } } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Throwable) { null }
            synchronized(kept) {
                asking.remove(show._id)
                val page = meta?.takeIf { it.videos.isNotEmpty() }?.let { m -> ShowPage(m.videos.map { it.copy(overview = null) }, m.poster, m.genres) }
                kept[show._id] = if (page != null) Kept(page, now() + LASTS_MS) else Kept(kept[show._id]?.page, now() + AGAIN_MS)
            }
        }
        asking[show._id] = job
        job.start()
        return job
    }

    private companion object {
        const val LASTS_MS = 6 * 60 * 60 * 1000L
        const val AGAIN_MS = 5 * 60 * 1000L
        const val MAX = 100
    }
}
