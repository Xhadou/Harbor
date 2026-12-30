package app.harbor.core.library

import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

data class PersonState(
    val loading: Boolean = true,
    val missing: Boolean = false,
    val failed: Boolean = false,
    val page: PersonPage? = null,
    val rank: Int? = null,
    val others: List<Collaborator> = emptyList(),
    val sort: FilmographySort = FilmographySort.popularity,
    val minRating: Double = 0.0,
    /** Films and shows seen, of how many. */
    val seen: Pair<Int, Int>? = null,
) {
    /** Sorted once for all who ask this state. */
    val filmography: Filmography? by lazy { page?.filmography(sort, minRating) }
}

/** A person's page. A child is given none: `People` answers nothing for it. */
class PersonModel(
    scope: CoroutineScope,
    private val id: Int,
    private val people: People,
    private val watched: (Meta) -> Boolean = { false },
) : PageModel<PersonState>(scope, PersonState()) {
    fun load() = scope.launch {
        if (now.page != null) return@launch
        set { copy(loading = true, failed = false, missing = false) }
        var reached = false
        val page = attempt { people.person(id).also { reached = true } }
        if (page == null) {
            set { copy(loading = false, failed = !reached, missing = reached) }
            return@launch
        }
        set { copy(loading = false, page = page, seen = page.completion(watched)) }
        attempt { people.place(page.id, page.department) }?.let { r -> set { copy(rank = r) } }
        attempt { people.collaborators(page) }?.let { c -> set { copy(others = c) } }
    }

    fun sort(by: FilmographySort) = set { copy(sort = by) }
    fun minRating(min: Double) = set { copy(minRating = min) }
}
