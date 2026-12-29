package app.harbor.core.browse

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonObject

/** A studio, a network or a country: what has facts of its own. */
val TitleFilter.hasFacts: Boolean
    get() = this is TitleFilter.Studio || this is TitleFilter.Network || this is TitleFilter.Country

/** A studio's, a network's or a country's own look at the top of its page. */
data class BrandHead(
    val logo: String? = null,
    /** From the best known of its titles that has one. */
    val backdrop: String? = null,
    /** That title's number at TMDB. */
    val pictured: Int? = null,
    val count: Int = 0,
    /** The years of its best known titles, the first and the last. */
    val years: IntRange? = null,
) {
    val isEmpty: Boolean get() = logo == null && backdrop == null && count == 0

    companion object {
        fun read(images: JsonObject?, top: JsonObject?): BrandHead {
            val logo = images?.arr("logos").orEmpty().firstNotNullOfOrNull { it.obj()?.content("file_path") }
            val titles = top?.arr("results").orEmpty().mapNotNull { it.obj() }
            val best = titles.firstOrNull { it.bool("adult") != true && it.content("backdrop_path") != null }
            val whenOut = titles.mapNotNull { (it.content("release_date") ?: it.content("first_air_date"))?.take(4)?.toIntOrNull() }.filter { it > 1880 }
            return BrandHead(
                logo?.let { tmdbImage(it, "w500") }, best?.content("backdrop_path")?.let { tmdbImage(it, "w1280") }, best?.int("id"),
                top?.int("total_results") ?: 0, if (whenOut.isEmpty()) null else whenOut.min()..whenOut.max(),
            )
        }

        suspend fun of(tmdb: TmdbBrowse, f: TitleFilter, kind: String, isKid: Boolean = false): BrandHead? {
            if (isKid || !f.hasFacts || !tmdb.hasKey) return null
            val pictures = when (f) {
                is TitleFilter.Studio -> "company/${f.id}/images"
                is TitleFilter.Network -> "network/${f.id}/images"
                else -> null
            }
            val votes = if (pictures == null) "10" else "50"
            val head = coroutineScope {
                val images = async { pictures?.let { asked(tmdb, it) } }
                val top = async { asked(tmdb, "discover/$kind", f.params(kind) + mapOf("sort_by" to "popularity.desc", "vote_count.gte" to votes)) }
                read(images.await(), top.await())
            }
            return head.takeUnless { it.isEmpty }
        }

        /**
         * The films of a network. TMDB keeps networks for shows alone, so they are those of the company
         * with the network's name; null where there is none, or it made no film.
         */
        suspend fun films(tmdb: TmdbBrowse, network: String, isKid: Boolean = false): TitleFilter? {
            if (isKid || !tmdb.hasKey) return null
            val want = network.trim().lowercase()
            val found = asked(tmdb, "search/company", mapOf("query" to network))?.arr("results").orEmpty().mapNotNull { it.obj() }
                .filter { it.content("name")?.trim()?.lowercase() == want }
            val o = found.firstOrNull { it.content("logo_path") != null } ?: found.firstOrNull() ?: return null
            val id = o.int("id") ?: return null
            val studio = TitleFilter.Studio(id, network)
            return if ((of(tmdb, studio, "movie")?.count ?: 0) > 0) studio else null
        }

        private suspend fun asked(tmdb: TmdbBrowse, path: String, params: Map<String, String> = emptyMap()): JsonObject? =
            try {
                tmdb.get(path, params)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
    }
}

/** The search over a studio's or a country's whole list: by name, among what has come of it. */
object BrandSearch {
    fun <T> narrowed(all: List<T>, text: String, name: (T) -> String): List<T> {
        val q = text.trim().lowercase()
        return if (q.isEmpty()) all else all.filter { q in name(it).lowercase() }
    }

    /** Whether to go on reading: until a page of them is found, and not for ever. */
    fun goesOn(text: String, found: Int, read: Int): Boolean = text.isNotBlank() && found < 24 && read < 2_000
}
