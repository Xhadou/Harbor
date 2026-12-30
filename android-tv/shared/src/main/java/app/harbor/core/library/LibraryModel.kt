package app.harbor.core.library

import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

data class LibraryState(
    val library: ProfileLibrary = ProfileLibrary(),
    val loading: Boolean = true,
    /** It couldn't be read; what was there stays. */
    val failed: Boolean = false,
    /** The last change didn't arrive. */
    val unsaved: Boolean = false,
    val view: LibraryView = LibraryView(),
) {
    fun groups(history: Boolean): List<LibraryGroup> = view.groups(if (history) library.history else library.saved)
}

/** My Library: the watchlist and the history of the profile. */
class LibraryModel(
    scope: CoroutineScope,
    private val source: TitleLibrary,
    view: LibraryView = LibraryView(),
) : PageModel<LibraryState>(scope, LibraryState(view = view)) {
    private var asking: Job? = null

    /** An asking still on its way is dropped: its answer would be of how things were. */
    fun load(): Job {
        asking?.cancel()
        return scope.launch {
            set { copy(failed = false, loading = true) }
            val l = attempt { source.load() }
            // An answer that came all the same, after a newer asking began.
            ensureActive()
            set { copy(library = l ?: library, loading = false, failed = l == null) }
        }.also { asking = it }
    }

    /** Something the library hangs on changed: read again, if it was ever asked for. */
    fun reload() { if (asking != null) load() }

    fun show(view: LibraryView) = set { copy(view = view) }

    fun contains(m: Meta): Boolean = now.library.contains(m)

    fun save(m: Meta, on: Boolean) = scope.launch {
        set { copy(unsaved = false) }
        val l = attempt { source.set(m, on) }
        set { copy(library = l ?: library, unsaved = l == null) }
    }

    fun clearHistory(id: String) = scope.launch {
        if (attempt { source.clearHistory(id) } == true) load()
    }
}
