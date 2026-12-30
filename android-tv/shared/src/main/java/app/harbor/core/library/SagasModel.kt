package app.harbor.core.library

import app.harbor.tv.TmdbCollection
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

data class SagasState(val sagas: List<TmdbCollection> = emptyList(), val loading: Boolean = false, val failed: Boolean = false)

/** Film series, a few at a time as the page is gone down; a child sees only the films of its age. */
class SagasModel(
    scope: CoroutineScope,
    private val ids: List<Long>,
    private val saga: suspend (Long) -> TmdbCollection?,
    private val gate: KidsGate,
) : PageModel<SagasState>(scope, SagasState()) {
    private var next = 0

    val more: Boolean get() = next < ids.size

    fun load() = scope.launch {
        if (now.loading || !more) return@launch
        set { copy(loading = true, failed = false) }
        val wanted = ids.drop(next).take(8)
        val got = coroutineScope { wanted.map { async { attempt { saga(it) } } }.awaitAll() }
        if (got.all { it == null }) {
            set { copy(loading = false, failed = sagas.isEmpty()) }
            return@launch
        }
        next += wanted.size
        val open = got.filterNotNull().mapNotNull { c ->
            val parts = gate.allowed(c.parts)
            if (parts.isEmpty()) null else TmdbCollection(c.id, c.name, c.overview, c.poster, c.backdrop, parts)
        }
        set { copy(sagas = sagas + open, loading = false) }
    }
}
