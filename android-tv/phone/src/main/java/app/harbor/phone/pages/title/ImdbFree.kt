package app.harbor.phone.pages.title

import app.harbor.tv.CastMember
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * A title's cast from a free source of IMDb's lists (`imdbApiFallback`), asked where the profile has
 * no TMDB key, as the Mac's ImdbFree does. TMDB doesn't know these people, so they have no pages.
 */
internal object ImdbFree {
    private const val BASE = "https://api.imdbapi.dev/titles"
    private val imdbId = Regex("tt\\d+")

    suspend fun cast(fetch: suspend (String) -> String, imdb: String): List<CastMember> {
        if (!imdbId.matches(imdb)) return emptyList()
        val credits = withTimeoutOrNull(8_000) {
            try { Json.parseToJsonElement(fetch("$BASE/$imdb/credits")) as? JsonObject }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { null }
        }
        return credits?.let(::read).orEmpty()
    }

    fun read(credits: JsonObject): List<CastMember> {
        fun JsonObject.text(k: String) = (this[k] as? JsonPrimitive)?.contentOrNull
        val seen = HashSet<String>()
        return (credits["credits"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
            .filter { it.text("category")?.lowercase() in setOf("actor", "actress", "self") }
            .mapNotNull { c ->
                val person = c["name"] as? JsonObject ?: return@mapNotNull null
                val name = person.text("displayName")
                val id = person.text("id")
                if (name == null || id == null || !seen.add(id)) return@mapNotNull null
                val character = ((c["characters"] as? JsonArray)?.firstOrNull() as? JsonPrimitive)?.contentOrNull.orEmpty()
                CastMember(name, character, (person["primaryImage"] as? JsonObject)?.text("url"))
            }
    }
}
