package app.harbor.core.library

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

data class PeopleState(
    val sources: List<PeopleSource> = emptyList(),
    val source: PeopleSource? = null,
    val department: PeopleDepartment = PeopleDepartment.acting,
    val list: PeopleList? = null,
    /** Those the lists can be cut down to. */
    val countries: List<PeopleManifest.Country> = emptyList(),
    val failed: Boolean = false,
)

/** The People page: who is ranked where. */
class PeopleModel(scope: CoroutineScope, private val people: People) : PageModel<PeopleState>(scope, PeopleState()) {
    /** [trade]: whose hundred the page was opened for. */
    fun load(trade: PeopleDepartment? = null) = scope.launch {
        if (trade != null && now.list == null) set { copy(department = trade) }
        val all = attempt { people.sources() }.orEmpty()
        set { copy(sources = all, source = source ?: all.firstOrNull()) }
        attempt { people.countries() }?.let { c -> set { copy(countries = c) } }
        read()
    }

    fun pick(source: PeopleSource) {
        set { copy(source = source, list = null) }
        scope.launch { read() }
    }

    fun pick(department: PeopleDepartment) {
        set { copy(department = department, list = null) }
        scope.launch { read() }
    }

    private suspend fun read() {
        val source = now.source ?: return
        val department = now.department
        set { copy(failed = false) }
        val found = attempt { people.list(source, department) }
        if (now.source == source && now.department == department) set { copy(list = found ?: list, failed = found == null && list == null) }
    }
}
