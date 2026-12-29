package app.harbor.core.home

import app.harbor.tv.ADDON_NAMES
import app.harbor.tv.addonNamesOn
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

internal fun JsonElement?.string(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
private fun JsonObject.texts(key: String): List<String> = (this[key] as? JsonArray).orEmpty().mapNotNull { it.string() }
private fun JsonObject.setting(vararg changes: Pair<String, JsonElement>): JsonObject = JsonObject(this + changes)
private fun array(list: List<String>) = JsonArray(list.map(::JsonPrimitive))

/**
 * How a profile arranged its Home (the `home` document): the order of the rows, the hidden ones and
 * the renamed ones, by the current app's row keys.
 */
data class HomeArrangement(
    val order: List<String> = emptyList(),
    val hidden: Set<String> = emptySet(),
    val renamed: Map<String, String> = emptyMap(),
    val addonNames: Boolean = false,
    /** The rows numbered 1, 2, 3 like the Top 10. */
    val numerals: Set<String> = emptySet(),
    /** The row the big picture takes its titles from; Settings' own choice without one. */
    val heroSource: String? = null,
    /** Continue Watching stands over the big picture. */
    val continueFirst: Boolean = false,
    /** The rows of folders the profile brought. */
    val sources: List<SourceRow> = emptyList(),
) {
    /** What isn't one of the rows, by the released app's keys: what can be hidden of it. */
    enum class Part(val raw: String) { HERO("hero"), AGAIN("cw"), NEW_EPISODES("new-episodes"), TOP_TEN("top10"), COLLECTIONS("collections") }

    fun shows(p: Part): Boolean = p.raw !in hidden

    /** `keys` in the profile's order; one it never placed follows, where it stood. */
    fun ordered(keys: List<String>): List<String> {
        val live = keys.toSet()
        val seen = HashSet<String>()
        return order.filter { it in live && seen.add(it) } + keys.filter { seen.add(it) }
    }

    companion object {
        fun from(doc: JsonObject?): HomeArrangement {
            if (doc == null) return HomeArrangement()
            return HomeArrangement(
                order = doc.texts("order"),
                hidden = doc.texts("hidden").toSet(),
                renamed = (doc["renamed"] as? JsonObject).orEmpty()
                    .mapNotNull { (k, v) -> v.string()?.takeIf { it.isNotEmpty() }?.let { k to it } }.toMap(),
                addonNames = addonNamesOn(doc),
                numerals = doc.texts("numerals").toSet(),
                heroSource = doc["heroSource"].string(),
                continueFirst = (doc["cwTop"] as? JsonPrimitive)?.booleanOrNull ?: false,
                sources = SourceRow.all(doc),
            )
        }

        /** The key of an addon's catalogue. */
        fun key(addonId: String, type: String, catalog: String) = "$addonId-$type-$catalog"

        // Each change is made to the document itself, so what a newer build added stays as it came.

        fun move(doc: JsonObject, key: String, by: Int, among: List<String>): JsonObject {
            val order = from(doc).ordered(among).toMutableList()
            val i = order.indexOf(key)
            if (i < 0 || i + by !in order.indices) return doc
            java.util.Collections.swap(order, i, i + by)
            return doc.setting("order" to array(order))
        }

        /** `key` to where `other` stands, everything between making room. */
        fun place(doc: JsonObject, key: String, at: String, among: List<String>): JsonObject {
            val order = from(doc).ordered(among).toMutableList()
            val to = order.indexOf(at)
            if (key == at || key !in order || to < 0) return doc
            order.remove(key)
            order.add(to, key)
            return doc.setting("order" to array(order))
        }

        fun hide(doc: JsonObject, key: String, on: Boolean): JsonObject =
            doc.setting("hidden" to array(doc.texts("hidden").filter { it != key } + listOfNotNull(key.takeIf { on })))

        fun number(doc: JsonObject, key: String, on: Boolean): JsonObject =
            doc.setting("numerals" to array(doc.texts("numerals").filter { it != key } + listOfNotNull(key.takeIf { on })))

        /** Null lets Settings choose again. */
        fun feature(doc: JsonObject, key: String?): JsonObject = doc.setting("heroSource" to (key?.let(::JsonPrimitive) ?: JsonNull))

        fun nameAddons(doc: JsonObject, on: Boolean): JsonObject = doc.setting(ADDON_NAMES to JsonPrimitive(on))

        fun leadWithContinue(doc: JsonObject, on: Boolean): JsonObject = doc.setting("cwTop" to JsonPrimitive(on))

        /** Everything as it came, save for what isn't about the rows; what the profile brought stays. */
        fun reset(doc: JsonObject): JsonObject = doc.setting(
            "order" to JsonArray(emptyList()), "hidden" to JsonArray(emptyList()), "renamed" to JsonObject(emptyMap()),
            "numerals" to JsonArray(emptyList()), "heroSource" to JsonNull, "cwTop" to JsonPrimitive(false),
        )

        /** A blank name gives the row its own back. */
        fun rename(doc: JsonObject, key: String, name: String): JsonObject {
            val renamed = (doc["renamed"] as? JsonObject).orEmpty().toMutableMap()
            if (name.isBlank()) renamed.remove(key) else renamed[key] = JsonPrimitive(name.trim())
            return doc.setting("renamed" to JsonObject(renamed))
        }

        /** New rows of folders at the end; one brought again takes the place of what it was. */
        fun add(doc: JsonObject, rows: List<SourceRow>): JsonObject {
            val list = (doc["customSources"] as? JsonArray).orEmpty().toMutableList()
            for (r in rows) {
                val i = list.indexOfFirst { (it as? JsonObject)?.get("id").string() == r.id }
                if (i >= 0) list[i] = r.json else list.add(r.json)
            }
            return doc.setting("customSources" to JsonArray(list))
        }

        fun remove(doc: JsonObject, source: String): JsonObject = doc.setting(
            "customSources" to JsonArray((doc["customSources"] as? JsonArray).orEmpty().filter { (it as? JsonObject)?.get("id").string() != source }),
        )

        /** A folder's pictures and the way its page is laid out; blank takes a picture off. */
        fun dress(doc: JsonObject, source: String, folder: String, cover: String?, moving: String?, grid: Boolean): JsonObject {
            fun picture(s: String?) = s?.trim()?.takeIf { it.isNotEmpty() }?.let(::JsonPrimitive) ?: JsonNull
            return change(doc, source, folder) {
                it.setting("coverImageUrl" to picture(cover), "focusGifUrl" to picture(moving), "layout" to layout(grid))
            }
        }

        fun lay(doc: JsonObject, source: String, folder: String, grid: Boolean): JsonObject =
            change(doc, source, folder) { it.setting("layout" to layout(grid)) }

        private fun layout(grid: Boolean) = JsonPrimitive(if (grid) "GRID" else "CLASSIC")

        private fun change(doc: JsonObject, source: String, folder: String, edit: (JsonObject) -> JsonObject): JsonObject {
            val list = (doc["customSources"] as? JsonArray).orEmpty().map { r ->
                val o = r as? JsonObject
                val folders = o?.get("folders") as? JsonArray
                if (o == null || folders == null || o["id"].string() != source) r
                else o.setting("folders" to JsonArray(folders.map { f -> if (f is JsonObject && f["id"].string() == folder) edit(f) else f }))
            }
            return doc.setting("customSources" to JsonArray(list))
        }
    }
}
