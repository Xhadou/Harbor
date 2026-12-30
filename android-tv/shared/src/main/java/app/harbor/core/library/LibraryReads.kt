package app.harbor.core.library

import app.harbor.tv.LibItem
import app.harbor.tv.LibraryRead
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * One reading of a login's library for all who ask at nearly the same time. `read` is told the mark of the
 * one held, and gives null where nothing in it changed since.
 */
class LibraryReads(
    private val clock: () -> Long = { System.nanoTime() / 1_000_000 },
    private val read: suspend (key: String, seen: String?) -> LibraryRead?,
) {
    private class Held(val key: String, val read: LibraryRead)

    private val turn = Mutex()
    private var held: Held? = null
    /** When the held one was asked for; null once something changed since. */
    private var at: Long? = null
    private var changes = 0

    /** Its titles, asked for no longer than [within] milliseconds ago. */
    suspend fun items(key: String, within: Long = 2_000): List<LibItem> = turn.withLock {
        val had = held?.takeIf { it.key == key }?.read
        val last = at
        if (had != null && last != null && clock() - last < within) return@withLock had.items
        val began = clock()
        val before = changes
        val now = read(key, had?.mark) ?: checkNotNull(had)
        held = Held(key, now)
        at = began.takeIf { changes == before }
        now.items
    }

    /** What is held no longer counts. */
    fun changed() {
        changes++
        at = null
    }
}
