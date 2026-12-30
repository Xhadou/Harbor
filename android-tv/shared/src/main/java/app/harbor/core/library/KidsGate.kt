package app.harbor.core.library

import app.harbor.tv.HttpError
import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.Net
import app.harbor.tv.Parser
import app.harbor.tv.TvProfile
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * Who a page is drawn for. A kid profile only ever gets the Kids page's shelves, and whatever
 * else reaches it goes through [KidsGate].
 */
sealed class Viewer {
    data object Everyone : Viewer()
    data class Kid(val age: Int) : Viewer()

    val kidAge: Int? get() = (this as? Kid)?.age
    val isKid: Boolean get() = this is Kid

    companion object {
        /** The Mac's age for a kid profile that says none. */
        const val defaultKidAge = 7

        /** No profile at all is held to the kids' rules, never to the grown-ups'. */
        fun of(profile: TvProfile?): Viewer = when {
            profile == null -> Kid(defaultKidAge)
            profile.kid -> Kid(profile.age ?: defaultKidAge)
            else -> Everyone
        }
    }
}

/** What a title is rated, as far as the kids' rules ask. `rating` is the US one: "PG", "TV-Y7". */
data class KidFacts(val kind: String, val adult: Boolean, val released: String?, val genres: List<Int>, val rating: String?)

/**
 * The Kids shelves' rules asked of one title: a film rated in the US for this age, out already,
 * neither horror nor thriller, and for the younger ones not an animated film that isn't a family
 * one. A show has to be rated for children, or be one of TMDB's kids' shows when it isn't rated
 * at all. What isn't known doesn't pass.
 */
fun suits(f: KidFacts, age: Int, today: String): Boolean {
    if (f.adult || 27 in f.genres || 53 in f.genres) return false
    val out = f.released ?: return false
    if (today < out.take(10)) return false
    val small = age <= 6
    if (f.kind == "movie") {
        val r = f.rating ?: return false
        if (r !in if (small) listOf("G") else listOf("G", "PG")) return false
        return !(age < 10 && 16 in f.genres && 10751 !in f.genres)
    }
    val r = f.rating
    if (r == null || r == "NR") return 10762 in f.genres
    return r in if (small) listOf("TV-Y", "TV-G") else listOf("TV-Y", "TV-G", "TV-Y7", "TV-Y7-FV", "TV-PG")
}

/**
 * Keeps a kid profile's pages to what its age may see, whatever the titles came from: the
 * library, a collection, the calendar, a link. Each title's US rating is asked of TMDB once; one
 * that can't be found out, or a profile without a key, is left out.
 */
class KidsGate(
    private val tmdbKey: String?,
    val viewer: Viewer,
    private val clock: BrowseClock = BrowseClock(),
    private val fetch: suspend (String) -> String = Net::get,
) {
    private class Known(val facts: KidFacts?)

    private val known = ConcurrentHashMap<String, Known>()
    private val turns = Semaphore(6)

    /** Without a key no rating can ever be asked for. */
    val asks: Boolean get() = !tmdbKey.isNullOrBlank()

    suspend fun allowed(metas: List<Meta>): List<Meta> = filter(metas) { it.id to it.type }

    suspend fun allowedItems(items: List<LibItem>): List<LibItem> = filter(items) { it._id to it.type }

    suspend fun allows(id: String, type: String): Boolean = try {
        knows(id, type)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        false
    }

    /** As [allows], and throws where TMDB couldn't be asked. */
    suspend fun knows(id: String, type: String): Boolean {
        val age = viewer.kidAge ?: return true
        val f = facts(id, type) ?: return false
        return suits(f, age, clock.utcDate())
    }

    /** The items whose title may be seen; `title` gives its id and type. */
    suspend fun <T> filter(items: List<T>, title: (T) -> Pair<String, String>): List<T> {
        if (!viewer.isKid) return items
        return coroutineScope {
            items.map { item -> async { turns.withPermit { val (id, type) = title(item); item.takeIf { allows(id, type) } } } }
                .awaitAll().filterNotNull()
        }
    }

    /** Null when TMDB doesn't know it; throws when it couldn't be asked, so it is asked again. */
    private suspend fun facts(id: String, type: String): KidFacts? {
        val kind = if (type == "movie") "movie" else "tv"
        known["$kind:$id"]?.let { return it.facts }
        return ask(id, kind).also { known["$kind:$id"] = Known(it) }
    }

    private suspend fun json(path: String, query: String = ""): JsonObject =
        Parser.parseToJsonElement(fetch("https://api.themoviedb.org/3/$path?api_key=$tmdbKey$query")) as JsonObject

    private fun JsonObject.text(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
    private fun JsonObject.list(k: String) = (this[k] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }

    private suspend fun ask(id: String, kind: String): KidFacts? {
        check(asks) { "no TMDB key" }
        val typed = Regex("^tmdb:(movie|tv):(\\d+)$").find(id)
        val number = when {
            typed != null -> typed.groupValues[2].takeIf { typed.groupValues[1] == kind }
            id.startsWith("tmdb:") -> id.drop(5).takeIf { it.toIntOrNull() != null }
            id.startsWith("tt") -> json("find/${id.substringBefore(':')}", "&external_source=imdb_id").list("${kind}_results").firstOrNull()?.text("id")
            else -> null
        } ?: return null
        val ratings = if (kind == "movie") "release_dates" else "content_ratings"
        val o = try {
            json("$kind/$number", "&append_to_response=$ratings")
        } catch (e: HttpError) {
            if (e.code == 404) return null
            throw e
        }
        val us = (o[ratings] as? JsonObject)?.list("results")?.firstOrNull { it.text("iso_3166_1") == "US" }
        val rating = if (kind == "tv") us?.text("rating") else us?.list("release_dates")
            ?.sortedBy { if (it.text("type") == "3") 0 else 1 }?.firstNotNullOfOrNull { it.text("certification")?.trim() }
        return KidFacts(
            kind, o.text("adult") == "true", o.text(if (kind == "movie") "release_date" else "first_air_date"),
            o.list("genres").mapNotNull { it.text("id")?.toIntOrNull() }, rating,
        )
    }
}
