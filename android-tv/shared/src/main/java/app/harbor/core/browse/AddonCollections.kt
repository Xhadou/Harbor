package app.harbor.core.browse

import app.harbor.tv.Meta
import app.harbor.tv.Parser
import app.harbor.tv.Video
import app.harbor.tv.addonUrl
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonElement

/** An addon's own collections: cards of a catalogue that stand for several titles. */
object AddonCollections {
    data class Collection(val background: String? = null, val story: String? = null, val members: List<Meta> = emptyList())

    /** By the word in the catalogue's type, id or name. */
    fun isOne(type: String?, id: String?, name: String?): Boolean =
        Regex("\\bcollections\\b", RegexOption.IGNORE_CASE).containsMatchIn("${type.orEmpty()} ${id.orEmpty()} ${name.orEmpty()}")

    /** A member's kind by its id, or the collection's own. */
    fun type(id: String, own: String): String = when {
        id.startsWith("tmdb:tv:") -> "series"
        id.startsWith("tmdb:movie:") -> "movie"
        listOf("kitsu:", "mal:", "anilist:", "anidb:").any { id.startsWith(it) } -> "series"
        else -> if (own == "movie") "movie" else "series"
    }

    /** The addon lists a collection's titles as if they were its episodes. */
    fun members(videos: List<Video>, of: String): List<Meta> = videos.filter { it.id.isNotEmpty() }.map { v ->
        Meta(id = v.id, type = type(v.id, of), name = v.name ?: v.title ?: v.id, poster = v.thumbnail, releaseInfo = v.released?.take(4))
    }

    /** Each once, without the collection itself. */
    fun distinct(titles: List<Meta>, except: String): List<Meta> {
        val seen = hashSetOf(except)
        return titles.filter { it.id.isNotEmpty() && seen.add(it.id) }
    }

    /**
     * What is in an addon's collection: from its own page there, else from the catalogue of its
     * name. Empty when neither has a title, and it is an ordinary one after all.
     */
    suspend fun collection(base: String, type: String, id: String, fetch: Fetch = NetFetch, gate: suspend (List<Meta>) -> List<Meta>): Collection {
        val answer = try {
            fetch.get(addonUrl(base, "meta/$type/$id.json"), mapOf("Accept" to "application/json"))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }
        val m = answer?.takeIf { it.ok }?.json.obj()?.obj("meta")?.let { runCatching { Parser.decodeFromJsonElement(Meta.serializer(), it) }.getOrNull() }
        var members = m?.let { distinct(members(it.videos, type), id) }.orEmpty()
        if (members.isEmpty()) {
            members = try {
                distinct(CatalogueClient(fetch).titles(addonUrl(base, "catalog/$type/$id.json")), id)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                emptyList()
            }
        }
        return Collection(m?.background, m?.description, gate(members))
    }
}
