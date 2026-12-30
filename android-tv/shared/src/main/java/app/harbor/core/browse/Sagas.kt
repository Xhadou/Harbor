package app.harbor.core.browse

import app.harbor.tv.Meta
import app.harbor.tv.TmdbCollection
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.serialization.json.JsonObject

/** A film collection of TMDB's, as a card. */
data class Saga(val id: Int, val name: String, val backdrop: String? = null, val count: Int? = null)

/** What the page of TMDB's collections shows (collections.tsx). */
sealed class SagaView {
    data object All : SagaView()
    /** One of `collectionCategories`. */
    data class Category(val name: String) : SagaView()
    /** Two letters or more; fewer is [All]. */
    data class Search(val query: String) : SagaView()
}

/** A collection of Harbor's own choice (`collectionsCatalog`). */
data class PickedSaga(val id: Int, val name: String, val categories: List<String>)

/**
 * The film collections TMDB knows, more at a time as the page is scrolled. Make another for another
 * category or query, and cancel the job that waits for this one: a search asks nothing until the
 * typing has paused.
 */
class SagaFeed(
    private val sagas: Sagas,
    view: SagaView,
    catalog: List<PickedSaga>,
    isKid: Boolean,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    data class Shown(
        /** Harbor's own choice, first on the page; none in a search. */
        val picked: List<Saga> = emptyList(),
        val found: List<Saga> = emptyList(),
        val loading: Boolean = false,
        val done: Boolean = false,
        /** The last pull didn't come; [more] asks for it again. */
        val failure: BrowseFailure? = null,
    )

    private val typed = (view as? SagaView.Search)?.query?.trim()?.takeIf { it.length >= 2 }
    private val category = (view as? SagaView.Category)?.name
    private val query = typed ?: "collection"
    private val search = typed != null
    private val picked = catalog.map { it.name.lowercase() }.toSet()
    private var page = 0
    private val seen = HashSet<Int>()
    private val turn = Mutex()

    @Volatile
    var shown: Shown = Shown(
        done = isKid,
        picked = if (typed == null && !isKid) {
            catalog.filter { c -> category?.let { it in c.categories } ?: true }.map { Saga(it.id, it.name) }
        } else {
            emptyList()
        },
    )
        private set

    /** The next ones. One call at a time does the work. */
    suspend fun more(): Shown {
        if (shown.done || !turn.tryLock()) return shown
        shown = shown.copy(loading = true)
        try {
            if (search && page == 0) sleep(350)
            if (category != null) pull(category) else next { add(it) }
            shown = shown.copy(failure = null)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            shown = shown.copy(failure = BrowseFailure.of(e))
        } finally {
            shown = shown.copy(loading = false)
            turn.unlock()
        }
        return shown
    }

    /** One page of the search, given to [take]; false at the end. */
    private suspend fun next(take: suspend (List<Saga>) -> Unit): Boolean {
        val o = sagas.tmdb.get("search/collection", mapOf("query" to query, "page" to (page + 1).toString()))
        val hits = o.arr("results").orEmpty().mapNotNull { e ->
            val r = e.obj() ?: return@mapNotNull null
            val id = r.int("id") ?: return@mapNotNull null
            val name = r.content("name") ?: return@mapNotNull null
            Saga(id, Sagas.plain(name), Sagas.backdrop(r))
        }
        take(hits)
        page++
        if (hits.isEmpty() || page >= minOf(o.int("total_pages") ?: 0, 500)) shown = shown.copy(done = true)
        return !shown.done
    }

    private fun add(hits: List<Saga>) {
        val new = hits.filter { seen.add(it.id) && (search || it.name.lowercase() !in picked) }
        shown = shown.copy(found = shown.found + new)
    }

    /** A category is found by looking into each collection: pages are read until there are enough. */
    private suspend fun pull(category: String) {
        var got = 0
        var pulls = 0
        while (pulls < 4 && got < 6) {
            pulls++
            val again = next { hits ->
                val fresh = hits.filter { it.id !in seen }
                val whole = coroutineScope {
                    fresh.map { h ->
                        async {
                            try {
                                sagas.facts(h.id)
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                null
                            }
                        }
                    }.awaitAll()
                }
                for ((h, f) in fresh.zip(whole)) {
                    if (f == null) continue
                    seen.add(h.id)
                    if (h.name.lowercase() in picked || !f.fits(category)) continue
                    shown = shown.copy(found = shown.found + Saga(h.id, h.name, f.backdrop ?: h.backdrop, f.saga.parts.size))
                    got++
                }
            }
            if (!again) return
        }
    }
}

/** A collection with what its films are, for telling its category (use-category-feed.ts). */
class SagaFacts(val saga: TmdbCollection, val genres: Map<Int, Int>) {
    val backdrop: String? get() = saga.backdrop

    fun fits(category: String): Boolean {
        val total = saga.parts.size
        if (total < 2) return false
        fun n(id: Int) = genres[id] ?: 0
        return when (category) {
            "Sagas" -> total >= 4
            "Superheroes" -> n(28) + n(878) + n(14) >= (total + 1) / 2 && heroes.containsMatchIn("${saga.name} ${saga.overview ?: ""}")
            else -> categoryGenres[category]?.let { n(it) >= maxOf(2, Math.ceil(total * 0.4).toInt()) } ?: false
        }
    }

    private companion object {
        val categoryGenres = mapOf("Action" to 28, "Adventure" to 12, "Sci-Fi" to 878, "Fantasy" to 14, "Animation" to 16, "Horror" to 27, "Comedy" to 35, "Crime" to 80)
        val heroes = Regex("(marvel|dc\\b|batman|superman|spider|x-men|avengers|hulk|thor|captain america|justice league|super.?hero)", RegexOption.IGNORE_CASE)
    }
}

/** TMDB's collections. A kid profile has no such page. */
class Sagas(val tmdb: TmdbBrowse, private val isKid: Boolean, private val gate: suspend (List<Meta>) -> List<Meta>) {
    fun feed(catalog: List<PickedSaga>, view: SagaView = SagaView.All): SagaFeed = SagaFeed(this, view, catalog, isKid)

    /** A collection's films, oldest first. [name] finds the one a card means when TMDB moved it to another number, or none (0) is known. */
    suspend fun saga(id: Int, name: String? = null): TmdbCollection? {
        var found: TmdbCollection? = null
        try {
            if (id > 0) found = facts(id).saga
        } catch (e: BrowseFailure.Refused) {
            if (e.status != 404) throw e
        }
        if (found == null && name != null) {
            val other = sagaId(name)
            if (other != null && other != id) found = facts(other).saga
        }
        val c = found ?: return null
        val parts = gate(c.parts)
        if (isKid && parts.isEmpty()) return null
        return TmdbCollection(c.id, c.name, c.overview, c.poster, c.backdrop, parts)
    }

    /** The collection a name means: the same name, one that goes on from it, or the first found. */
    suspend fun sagaId(name: String): Int? {
        val hits = tmdb.get("search/collection", mapOf("query" to name)).arr("results").orEmpty().mapNotNull { it.obj() }
        val want = sagaName(name)
        val hit = hits.firstOrNull { sagaName(it.content("name") ?: "") == want }
            ?: hits.firstOrNull { sameSaga(it.content("name") ?: "", name) } ?: hits.firstOrNull()
        return hit?.int("id")
    }

    suspend fun facts(id: Int): SagaFacts {
        val params = if (tmdb.options.translateTitles) emptyMap() else mapOf("language" to "en-US")
        val o = tmdb.get("collection/$id", params)
        val parts = tmdb.read(o.arr("parts").orEmpty(), "collection/$id", { "movie" }, params, "parts")
            .filterNot { it.adult && tmdb.options.hideAdult }
        val genres = parts.flatMap { it.genreIds }.groupingBy { it }.eachCount()
        return SagaFacts(
            TmdbCollection(
                id.toLong(), o.content("name") ?: "", o.content("overview"), o.content("poster_path")?.let { tmdbImage(it, "w342") },
                backdrop(o), parts.sortedBy { it.releaseDate ?: "zzz" }.map { it.meta },
            ),
            genres,
        )
    }

    companion object {
        fun backdrop(o: JsonObject): String? = o.content("backdrop_path")?.let { tmdbImage(it, "w1280") }

        /** "Alien Collection" is "Alien" on its card. */
        fun plain(name: String): String =
            name.replace(Regex("\\s*(?:-|:)?\\s*(?:the\\s+)?collection$", RegexOption.IGNORE_CASE), "").trim().ifEmpty { name }

        fun sagaName(s: String): String =
            s.lowercase().replace(Regex("\\b(?:collection|trilogy|saga|series|anthology|the|007)\\b"), " ").replace(Regex("[^a-z0-9]+"), " ").trim()

        fun sameSaga(a: String, b: String): Boolean {
            val x = sagaName(a)
            val y = sagaName(b)
            if (x.isEmpty() || y.isEmpty()) return false
            return x == y || x.startsWith("$y ") || y.startsWith("$x ")
        }
    }
}
