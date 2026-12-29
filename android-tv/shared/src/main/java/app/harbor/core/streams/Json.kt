package app.harbor.core.streams

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// Reading what an addon or a saved document wrote. A value of the wrong kind is as good as absent.

internal val JsonElement?.string: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
internal val JsonElement?.array: List<JsonElement>? get() = this as? JsonArray
internal val JsonElement?.obj: JsonObject? get() = this as? JsonObject
internal val JsonElement?.isNull: Boolean get() = this is JsonNull

internal val JsonElement?.bool: Boolean?
    get() = plain?.let { if (it == "true") true else if (it == "false") false else null }

internal val JsonElement?.double: Double? get() = plain?.toDoubleOrNull()?.takeIf { it.isFinite() }

/** Whole numbers only; 3.0 is one. */
internal val JsonElement?.int: Int? get() = double?.takeIf { it == Math.rint(it) && Math.abs(it) <= Int.MAX_VALUE }?.toInt()

/** A text, number or boolean as text: ids are written both ways. */
internal val JsonElement?.text: String? get() = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content

/** Text with something in it. */
internal val JsonElement?.content: String? get() = text?.takeIf { it.isNotBlank() }

/** A number, or a text that is one. */
internal val JsonElement?.looseDouble: Double? get() = text?.trim()?.toDoubleOrNull()?.takeIf { it.isFinite() }
internal val JsonElement?.looseInt: Int? get() = looseDouble?.takeIf { it == Math.rint(it) && Math.abs(it) <= Int.MAX_VALUE }?.toInt()

private val JsonElement?.plain: String? get() = (this as? JsonPrimitive)?.takeIf { !it.isString && it !is JsonNull }?.content

internal fun JsonElement?.at(key: String): JsonElement? = (this as? JsonObject)?.get(key)
