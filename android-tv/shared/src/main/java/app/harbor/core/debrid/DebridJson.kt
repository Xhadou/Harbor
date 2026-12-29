package app.harbor.core.debrid

import java.net.URLEncoder
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// Reading a service's answer as Base/JSONReading.swift does: a value of the wrong kind is none, and
// numbers and booleans count whether or not they were quoted.

private val bare = Regex("true|false|null|-?[0-9]+(\\.[0-9]+)?([eE][+-]?[0-9]+)?")

/** Null when it is no JSON; the parser itself takes a bare word like an error page's for a string. */
internal fun parseJson(text: String): JsonElement? = try {
    Json.parseToJsonElement(text).takeUnless { it is JsonPrimitive && !it.isString && !bare.matches(it.content) }
} catch (_: SerializationException) {
    null
}

private val JsonElement?.primitive: JsonPrimitive? get() = (this as? JsonPrimitive).takeUnless { it is JsonNull }

internal operator fun JsonElement?.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)
internal operator fun JsonElement?.get(index: Int): JsonElement? = (this as? JsonArray)?.getOrNull(index)
internal val JsonElement?.obj: JsonObject? get() = this as? JsonObject
internal val JsonElement?.list: List<JsonElement>? get() = this as? JsonArray

/** A string, number or boolean as text: ids are written both ways. */
internal val JsonElement?.text: String? get() = primitive?.content
internal val JsonElement?.content: String? get() = text?.takeIf { it.isNotBlank() }
internal val JsonElement?.string: String? get() = primitive?.takeIf { it.isString }?.content
internal val JsonElement?.bool: Boolean? get() = primitive?.takeIf { !it.isString }?.content?.toBooleanStrictOrNull()
internal val JsonElement?.looseBool: Boolean? get() = text?.toBooleanStrictOrNull()
internal val JsonElement?.looseDouble: Double? get() = text?.toDoubleOrNull()
internal val JsonElement?.looseInt: Long?
    get() = primitive?.let { p ->
        p.content.toLongOrNull()
            ?: p.content.takeUnless { p.isString }?.toDoubleOrNull()?.takeIf { it % 1.0 == 0.0 && it > -9.2e18 && it < 9.2e18 }?.toLong()
    }

internal val String.queryEncoded: String get() = URLEncoder.encode(this, "UTF-8").replace("+", "%20")

/** As OkHttp's FormBody writes it: a space is `%20`. */
internal fun formEncoded(pairs: List<Pair<String, String>>): String {
    val coded = " \"':;<=>@[]^`{}|/\\?#&!$(),~+%"
    fun encode(s: String) = buildString {
        for (byte in s.encodeToByteArray()) {
            val b = byte.toInt() and 0xff
            if (b < 0x20 || b >= 0x7f || b.toChar() in coded) append('%').append("%02X".format(java.util.Locale.ROOT, b)) else append(b.toChar())
        }
    }
    return pairs.joinToString("&") { (k, v) -> "${encode(k)}=${encode(v)}" }
}
