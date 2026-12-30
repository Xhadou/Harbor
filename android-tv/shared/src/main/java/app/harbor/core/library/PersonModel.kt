package app.harbor.core.library

import app.harbor.core.titles.CardScore
import app.harbor.tv.Meta
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** Credits as a row of cards: each title once, with everything they did on it under it. */
data class Credits(val items: List<Meta> = emptyList(), val roles: Map<String, String> = emptyMap()) {
    companion object {
        fun of(credits: List<PersonCredit>): Credits {
            val items = LinkedHashMap<String, Meta>()
            val roles = HashMap<String, List<String>>()
            for (c in credits) {
                items.putIfAbsent(c.meta.id, c.meta)
                val role = c.role.orEmpty().trim()
                val had = roles[c.meta.id].orEmpty()
                roles[c.meta.id] = if (role.isEmpty() || role in had) had else had + role
            }
            return Credits(items.values.toList(), items.mapValues { (id, m) -> roles[id].orEmpty().joinToString(", ").ifEmpty { m.releaseInfo.orEmpty() } })
        }
    }
}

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
    /** What IMDb gives the titles of their best, by their ids. */
    val scores: Map<String, Double> = emptyMap(),
) {
    val knownFor: Credits by lazy { Credits.of(page?.knownFor.orEmpty()) }
    private val top: Credits by lazy { Credits.of(page?.topPerformances.orEmpty()) }
    /** Under each of their best: its score at IMDb, else TMDB's, and the part. */
    val best: Credits by lazy {
        val listed = page?.topPerformances.orEmpty().filter { it.title.score > 0 }.associate { it.meta.id to it.title.score }
        top.copy(roles = top.roles.mapValues { (id, role) ->
            val score = scores[id]?.let { CardScore(CardScore.Source.imdb, it) } ?: listed[id]?.let { CardScore(CardScore.Source.tmdb, it) }
            listOfNotNull(score?.caption, role.ifEmpty { null }).joinToString(" · ")
        })
    }
    val work: List<Pair<FilmographyGroup, Credits>> by lazy { filmography?.sections.orEmpty().map { it.group to Credits.of(it.credits) } }
    /** Sorted once for all who ask this state. */
    val filmography: Filmography? by lazy { page?.filmography(sort, minRating) }
}

/** A person's page. A child is given none: `People` answers nothing for it. */
class PersonModel(
    scope: CoroutineScope,
    private val id: Int,
    private val people: People,
    private val score: suspend (Meta) -> Double? = { null },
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
        // Four at a time (use-credit-imdb-ratings.ts).
        val left = ArrayDeque(page.topPerformances.map { it.meta }.distinctBy { it.id })
        repeat(4) {
            scope.launch {
                while (true) {
                    val m = synchronized(left) { left.removeFirstOrNull() } ?: break
                    attempt { score(m) }?.let { n -> set { copy(scores = scores + (m.id to n)) } }
                }
            }
        }
        attempt { people.place(page.id, page.department) }?.let { r -> set { copy(rank = r) } }
        attempt { people.collaborators(page) }?.let { c -> set { copy(others = c) } }
    }

    fun sort(by: FilmographySort) = set { copy(sort = by) }
    fun minRating(min: Double) = set { copy(minRating = min) }
}
