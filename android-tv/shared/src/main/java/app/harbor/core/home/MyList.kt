package app.harbor.core.home

import app.harbor.tv.Meta
import app.harbor.tv.metaOf
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.longOrNull

/**
 * "My List" of a card's menu: each profile's own, on this device alone, and Home's row "My
 * Watchlist". Kept as the current app keeps it, what it doesn't know too.
 */
class MyList(text: String?) {
    private val entries: MutableList<JsonElement> =
        (text?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() } as? JsonArray).orEmpty().filter { id(it) != null }.toMutableList()

    private fun id(e: JsonElement): String? = e.string() ?: (e as? JsonObject)?.get("id").string()

    fun has(id: String): Boolean = entries.any { id(it) == id }

    fun set(m: Meta, on: Boolean, now: Long = System.currentTimeMillis()) {
        if (!on) {
            entries.removeAll { id(it) == m.id }
            return
        }
        if (has(m.id)) return
        val e = mutableMapOf<String, JsonElement>(
            "id" to JsonPrimitive(m.id), "type" to JsonPrimitive(if (m.type == "series") "series" else "movie"), "name" to JsonPrimitive(m.name),
        )
        m.poster?.let { e["poster"] = JsonPrimitive(it) }
        e["addedAt"] = JsonPrimitive(now)
        entries.add(JsonObject(e))
    }

    /** Newest first. */
    val titles: List<Meta>
        get() = entries.mapNotNull { e ->
            val o = e as? JsonObject
            val id = id(e)!!
            val series = o?.get("type").string()?.let { it == "series" } ?: (":tv:" in id || ":series:" in id)
            val fields = listOfNotNull(
                "id" to id, "type" to if (series) "series" else "movie", "name" to (o?.get("name").string() ?: ""),
                o?.get("poster").string()?.let { "poster" to it },
            )
            val meta = metaOf(JsonObject(fields.associate { it.first to JsonPrimitive(it.second) })) ?: return@mapNotNull null
            meta to ((o?.get("addedAt") as? JsonPrimitive)?.longOrNull ?: 0L)
        }.sortedByDescending { it.second }.map { it.first }

    val text: String get() = JsonArray(entries).toString()

    companion object {
        fun key(profile: String) = "harbor.localwatchlist.v1.$profile"
        /** The row's name in the arrangement of Home. */
        const val ROW = "harbor-watchlist"
    }
}
