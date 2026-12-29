package app.harbor.phone.pages.search

import app.harbor.core.base.tr
import app.harbor.core.library.PersonHit
import app.harbor.core.library.TitleCollection
import app.harbor.phone.base.SagaRef
import app.harbor.tv.Meta
import app.harbor.tv.Row

/** The kinds of title a PIN can hold. */
enum class Held { movies, shows, anime }

private val animeIds = listOf("kitsu:", "mal:", "anilist:", "anidb:")

val Meta.isAnimeEntry: Boolean get() = type == "anime" || animeIds.any { id.startsWith(it) }

/** Channels and matches aren't anywhere on the phone. */
private val Meta.listed: Boolean get() = type == "movie" || type == "series" || type == "anime"

fun Meta.heldBy(held: Set<Held>): Boolean =
    (isAnimeEntry && Held.anime in held) || (if (type == "movie") Held.movies in held else Held.shows in held)

/** Of "movie" and "tv", what isn't held. */
fun Set<Held>.leaves(kinds: List<String>): List<String> = kinds.filter { (if (it == "movie") Held.movies else Held.shows) !in this }

/** What of it isn't held. */
fun TitleCollection.open(held: Set<Held>): TitleCollection = copy(items = items.filter { it.isOpen(held) })
fun TitleCollection.Item.isOpen(held: Set<Held>): Boolean = meta?.heldBy(held) != true

/**
 * What a search is narrowed to. Four words fit across a phone: anime is a film or a show here, and collections, of which
 * there are few, stand in the whole list alone.
 */
enum class SearchScope {
    all, movies, shows, people;

    val title: String get() = when (this) { all -> tr("All"); movies -> tr("Movies"); shows -> tr("Shows"); people -> tr("People") }

    companion object {
        /** A child finds films and shows, and nothing else. */
        fun offered(movies: Boolean, shows: Boolean, kid: Boolean, people: Boolean): List<SearchScope> =
            if (kid) listOf(all, SearchScope.movies, SearchScope.shows)
            else entries.filter { when (it) { all -> true; SearchScope.people -> people; SearchScope.movies -> movies; SearchScope.shows -> shows } }
    }
}

sealed interface Found {
    val id: String
    data class Title(val title: Meta) : Found { override val id get() = title.id }
    data class Person(val person: PersonHit) : Found { override val id get() = "person${person.id}" }
    data class Saga(val saga: SagaRef) : Found { override val id get() = "saga${saga.id}" }
    data class Own(val collection: TitleCollection) : Found { override val id get() = "own${collection.id}" }
}

/** `scope`: what all of it is found under; null for collections and an addon's, which are all there. */
data class Part(val id: String, val scope: SearchScope?, val name: String?, val items: List<Found>, val more: Boolean = false)

/** One list of it: the best match, then films, shows, anime, people, collections and what else the addons have. */
data class SearchList(val best: Found? = null, val parts: List<Part> = emptyList()) {
    val isEmpty: Boolean get() = best == null && parts.isEmpty()

    companion object {
        private const val MOST = 4

        /** [held]: what a PIN holds, whose titles aren't found either. [top]: the first result, where the search says. */
        fun of(
            rows: List<Row>, people: List<PersonHit>, person: PersonHit?, sagas: List<SagaRef>, own: List<TitleCollection>,
            scope: SearchScope, held: Set<Held> = emptySet(), top: Meta? = null,
        ): SearchList {
            fun may(t: Meta) = t.listed && !t.heldBy(held)
            val ours = rows.filter { it.addon == null }.flatMap { it.items }.distinctBy { it.id }.filter { it.listed }
            val anime = if (Held.anime in held) emptyList() else ours.filter { it.isAnimeEntry }
            fun group(film: Boolean) = ours.filter { !it.isAnimeEntry && (it.type == "movie") == film }.filter(::may)
            val addons = rows.filter { it.addon != null }
            // One's own shows what isn't held of it, and isn't there where that is nothing; a series is films.
            val mine = own.mapNotNull { c -> c.open(held).takeUnless { it.items.isEmpty() && c.items.isNotEmpty() } }
            val collections = mine.map { Found.Own(it) } + if (Held.movies in held) emptyList() else sagas.map { Found.Saga(it) }

            if (scope != SearchScope.all) {
                fun whole(films: Boolean) = (group(films) + (anime + addons.flatMap { it.items }.filter(::may)).filter { (it.type == "movie") == films && may(it) })
                    .distinctBy { it.id }.map { Found.Title(it) }
                val items: List<Found> = when (scope) {
                    SearchScope.movies -> whole(true)
                    SearchScope.shows -> whole(false)
                    SearchScope.people -> people.map { Found.Person(it) }
                    SearchScope.all -> emptyList()
                }
                return SearchList(parts = if (items.isEmpty()) emptyList() else listOf(Part(scope.name, scope, null, items)))
            }

            val first = top ?: rows.firstNotNullOfOrNull { r -> r.items.firstOrNull { it.listed } }
            val best: Found? = person?.let { Found.Person(it) } ?: first?.takeIf(::may)?.let { Found.Title(it) }
            fun part(scope: SearchScope, all: List<Found>, id: String = scope.name, name: String? = null): Part? {
                val rest = all.filter { it.id != best?.id }
                return if (rest.isEmpty()) null else Part(id, scope, name, rest.take(MOST), rest.size > MOST)
            }
            val parts = listOfNotNull(
                part(SearchScope.movies, group(true).map { Found.Title(it) }),
                part(SearchScope.shows, group(false).map { Found.Title(it) }),
                part(SearchScope.shows, anime.filter(::may).map { Found.Title(it) }, "anime", tr("Anime")),
                part(SearchScope.people, people.map { Found.Person(it) }),
                if (collections.isEmpty()) null else Part("collections", null, tr("Collections"), collections.take(12)),
            )
            val rest = addons.mapNotNull { r ->
                val items = r.items.filter { may(it) && it.id != best?.id }.map { Found.Title(it) }
                if (items.isEmpty()) null else Part("addon ${r.addon} ${r.title}", null, r.title, items)
            }
            return SearchList(best, parts + rest)
        }
    }
}
