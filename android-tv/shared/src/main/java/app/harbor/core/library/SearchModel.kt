package app.harbor.core.library

import app.harbor.tv.Meta
import app.harbor.tv.Row
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** One way of asking: the rows of titles, growing as answers arrive, and the people. */
interface SearchSources {
    suspend fun titles(query: String, show: (List<Row>, failed: Boolean) -> Unit)
    suspend fun people(query: String): List<PersonHit> = emptyList()
}

data class SearchState(
    val text: String = "",
    val asking: Boolean = false,
    /** The words the rows are for. */
    val query: String = "",
    val rows: List<Row> = emptyList(),
    val people: List<PersonHit> = emptyList(),
    /** The person the words name. */
    val person: PersonHit? = null,
    val nothing: Boolean = false,
    val failed: Boolean = false,
    val recent: List<String> = emptyList(),
)

/** A child finds only what its age may see, and nobody by name. */
class SearchModel(
    scope: CoroutineScope,
    private val sources: SearchSources,
    private val gate: KidsGate,
    private val kept: RecentSearches,
) : PageModel<SearchState>(scope, SearchState(recent = kept.list)) {
    private var asking: Job? = null

    fun type(text: String) {
        if (text == now.text) return
        set { copy(text = text) }
        ask()
    }

    fun retry() = ask()

    private fun ask() {
        asking?.cancel()
        val q = now.text.trim()
        if (q.isEmpty()) {
            set { SearchState(recent = recent) }
            return
        }
        set { copy(asking = true, failed = false, nothing = false) }
        asking = scope.launch {
            delay(250)
            val people = async { if (gate.viewer.isKid) emptyList() else attempt { sources.people(q) }.orEmpty() }
            var rows = emptyList<Row>()
            var failed = false
            val allowed = Job(coroutineContext[Job])
            var last: Job? = null
            val found = attempt {
                sources.titles(q) { r, f ->
                    rows = r
                    failed = f
                    // Each batch passes the gate, in the order they came.
                    val before = last
                    last = launch(allowed) {
                        before?.join()
                        val open = r.map { it.copy(items = gate.allowed(it.items)) }.filter { it.items.isNotEmpty() }
                        if (open.isNotEmpty()) set { copy(query = q, rows = open) }
                    }
                }
            }
            last?.join()
            allowed.cancel()
            val p = people.await()
            set {
                val shown = if (query == q) this.rows else emptyList()
                copy(
                    asking = false, query = q, rows = shown, people = p, person = p.named(q),
                    failed = found == null || failed, nothing = shown.isEmpty() && p.isEmpty() && found != null && !failed,
                )
            }
        }
    }

    fun remember() {
        kept.add(now.text)
        set { copy(recent = kept.list) }
    }

    fun forget(q: String?) {
        if (q != null) kept.remove(q) else kept.clear()
        set { copy(recent = kept.list) }
    }

    fun count(): Int = now.rows.sumOf { it.items.size } + now.people.size
    fun titles(): List<Meta> = now.rows.flatMap { it.items }
}
