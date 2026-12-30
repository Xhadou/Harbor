package app.harbor.core.titles

import app.harbor.core.home.quietly
import app.harbor.core.base.looksLikeJson
import app.harbor.core.base.readJson
import app.harbor.core.base.reading
import app.harbor.tv.Net
import app.harbor.tv.Parser
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException

data class HttpAsk(val method: String, val url: String, val headers: Map<String, String> = emptyMap(), val body: String? = null)

data class HttpReply(val status: Int, val body: String) {
    val ok: Boolean get() = status in 200..299
    /** Read once; what comes from the network has it read already. */
    val json: JsonElement? by lazy { parsed(body) }
}

/** Null when nothing answered. */
typealias Send = suspend (HttpAsk) -> HttpReply?

/** Through `client`, asked for with each request: the app makes its own late. */
internal fun sending(client: () -> OkHttpClient): Send = { a ->
    try {
        val b = Request.Builder().url(a.url)
        a.headers.forEach { (k, v) -> b.header(k, v) }
        b.method(a.method, a.body?.toRequestBody((a.headers["Content-Type"] ?: "application/json").toMediaType()))
        client().newCall(b.build()).reading { r -> HttpReply(r.code, r.body?.string().orEmpty()).also { if (looksLikeJson(it.body)) it.json } }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }
}

val netSend: Send = sending { Net.client }

/** A JSON body's answer; throws where there is none. */
internal suspend fun Send.post(url: String, json: String): String =
    this(HttpAsk("POST", url, mapOf("Accept" to "application/json"), json))?.takeIf { it.ok }?.body ?: throw IOException("no answer")

/** What a title's parts keep between runs. */
interface TitleStore {
    fun get(key: String): String?
    fun set(key: String, value: String)
}

internal val JsonElement?.obj: JsonObject? get() = this as? JsonObject
internal val JsonElement?.list: List<JsonElement> get() = (this as? JsonArray) ?: emptyList()
internal operator fun JsonElement?.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)
internal val JsonElement?.text: String? get() = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
internal val JsonElement?.content: String? get() = text?.takeIf { it.isNotBlank() }
internal val JsonElement?.int: Int? get() = text?.toDoubleOrNull()?.toInt()
internal val JsonElement?.num: Double? get() = text?.toDoubleOrNull()
internal val JsonElement?.bool: Boolean? get() = text?.toBooleanStrictOrNull()
internal fun JsonElement?.objects(key: String): List<JsonObject> = this[key].list.mapNotNull { it.obj }

internal fun parsed(text: String?): JsonElement? = text?.let { runCatching { Parser.parseToJsonElement(it) }.getOrNull() }

/** Null when it didn't answer with JSON. */
internal suspend fun getJson(fetch: suspend (String) -> String, url: String): JsonElement? =
    quietly { readJson(fetch(url)) }

internal fun encoded(s: String): String = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")

internal fun oneDecimal(v: Double): String = String.format(java.util.Locale.US, "%.1f", v)

internal fun tmdbImage(path: String, width: String): String = "https://image.tmdb.org/t/p/$width$path"

/** "movie" or "tv" and the number, of a `tmdb:` id. */
internal fun tmdbId(id: String): Pair<String, String>? =
    Regex("^tmdb:(movie|tv):(\\d+)$").find(id)?.let { it.groupValues[1] to it.groupValues[2] }

/** TMDB with the profile's key; `path` without a leading slash. */
class TmdbAsk(private val key: String, private val fetch: suspend (String) -> String = Net::get) {
    val hasKey: Boolean get() = key.isNotBlank()

    suspend fun get(path: String, query: Map<String, String> = emptyMap()): JsonObject? {
        if (!hasKey) return null
        val more = query.entries.joinToString("") { "&${it.key}=${encoded(it.value)}" }
        return getJson(fetch, "https://api.themoviedb.org/3/$path?api_key=$key$more").obj
    }
}
