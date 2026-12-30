package app.harbor.core.picker

import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Where small settings are kept between launches: text under a key. The app puts its preferences behind it. */
interface Store {
    fun string(key: String): String?
    fun set(key: String, value: String)
    fun remove(key: String)
}

/** A store that forgets when it goes, for tests and for what need not outlive the run. */
class MemoryStore : Store {
    private val values = ConcurrentHashMap<String, String>()

    override fun string(key: String): String? = values[key]
    override fun set(key: String, value: String) { values[key] = value }
    override fun remove(key: String) { values.remove(key) }
}

/** The object kept under `key`; an empty one where there is none, or what is there can't be read. */
internal fun Store.objectAt(key: String): JsonObject = parsed(string(key)) as? JsonObject ?: JsonObject(emptyMap())

private val bareWord = Regex("true|false|null|-?[0-9]+(\\.[0-9]+)?([eE][+-]?[0-9]+)?")

/** Null when it is no JSON; the parser itself takes a bare word like an error page's for a string. */
internal fun parsed(text: String?): JsonElement? = try {
    text?.let(Json::parseToJsonElement)?.takeUnless { it is JsonPrimitive && !it.isString && !bareWord.matches(it.content) }
} catch (_: IllegalArgumentException) {
    null
}
