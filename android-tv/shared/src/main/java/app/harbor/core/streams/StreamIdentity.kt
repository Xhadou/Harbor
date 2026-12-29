package app.harbor.core.streams

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** What decides whether two results are the same playback. */
sealed interface StreamKey {
    data class Key(val text: String) : StreamKey

    /** Nothing says where it plays, so there is no evidence it duplicates anything. */
    data object Unique : StreamKey
}

object StreamIdentity {
    /**
     * A hash names a torrent, not a provider's playback endpoint: season-pack links can pick different
     * episodes without a file index showing it.
     */
    fun key(s: AddonStream): StreamKey = when {
        !s.url.isNullOrEmpty() -> StreamKey.Key(stringify(JsonPrimitive("url"), JsonPrimitive(s.url), s.behaviorHints?.proxyHeaders, s.behaviorHints?.headers))
        !s.infoHash.isNullOrEmpty() ->
            StreamKey.Key(stringify(JsonPrimitive("hash"), JsonPrimitive(JS.lowercased(s.infoHash)), JsonPrimitive(s.fileIdx), JsonPrimitive(s.fileMustInclude)))
        !s.ytId.isNullOrEmpty() -> StreamKey.Key("youtube:${s.ytId}")
        !s.externalUrl.isNullOrEmpty() -> StreamKey.Key("external:${s.externalUrl}")
        else -> StreamKey.Unique
    }

    /** `JSON.stringify` of a list. Null is written as null. */
    internal fun stringify(vararg items: JsonElement?): String = StringBuilder().also { write(items.asList(), it) }.toString()

    private fun write(items: List<JsonElement?>, out: StringBuilder) {
        out.append('[')
        items.forEachIndexed { i, x ->
            if (i > 0) out.append(',')
            write(x, out)
        }
        out.append(']')
    }

    /** The text JavaScript would write for a value it had read: the same, key for key. */
    private fun write(j: JsonElement?, out: StringBuilder) {
        when (j) {
            null, JsonNull -> out.append("null")
            is JsonArray -> write(j as List<JsonElement?>, out)
            is JsonObject -> {
                out.append('{')
                orderedKeys(j).forEachIndexed { i, k ->
                    if (i > 0) out.append(',')
                    quote(k, out)
                    out.append(':')
                    write(j[k], out)
                }
                out.append('}')
            }
            is JsonPrimitive -> when {
                j.isString -> quote(j.content, out)
                j.content == "true" || j.content == "false" -> out.append(j.content)
                else -> out.append(j.double?.let(JS::string) ?: "null")
            }
        }
    }

    /** An object lists keys that are array indexes first, in numeric order, then the others as they came. */
    private fun orderedKeys(o: JsonObject): List<String> {
        val (indexes, others) = o.keys.partition { arrayIndex(it) != null }
        return indexes.sortedBy { arrayIndex(it) } + others
    }

    private fun arrayIndex(k: String): Long? {
        if (k.length !in 1..10 || !k.all { it in '0'..'9' } || (k.length > 1 && k[0] == '0')) return null
        return k.toLong().takeIf { it < 4_294_967_295 }
    }

    private fun quote(s: String, out: StringBuilder) {
        out.append('"')
        for (c in s) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                else -> if (c < ' ') out.append("\\u00").append(c.code.toString(16).padStart(2, '0')) else out.append(c)
            }
        }
        out.append('"')
    }
}
