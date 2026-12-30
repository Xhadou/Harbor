package app.harbor.core.browse

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * How a profile arranged a page's rows (page-rows.ts): the order, what is hidden, what is renamed.
 * Kept on the device as the Mac keeps it, one document a page; Anime's goes with the profile.
 */
data class PageRows(
    val order: List<String> = emptyList(),
    val hidden: List<String> = emptyList(),
    val renamed: Map<String, String> = emptyMap(),
) {
    val changed: Boolean get() = order.isNotEmpty() || hidden.isNotEmpty() || renamed.isNotEmpty()

    fun json(): JsonObject = JsonObject(
        mapOf(
            "order" to JsonArray(order.map(::JsonPrimitive)),
            "hidden" to JsonArray(hidden.map(::JsonPrimitive)),
            "renamed" to JsonObject(renamed.toSortedMap().mapValues { JsonPrimitive(it.value) }),
        ),
    )

    fun save(store: KeyStore, page: String, profile: String) = store.set(key(page, profile), json().toString())

    /**
     * The rows in the order they are shown. One the profile's order has never seen goes after the
     * row it follows on the page as made, not to the bottom.
     */
    fun ordered(available: List<String>): List<String> {
        val all = available.toSet()
        val out = order.filter { it in all }.toMutableList()
        val seen = out.toHashSet()
        var at = 0
        for (k in available) {
            if (k in seen) {
                val i = out.indexOf(k)
                if (i >= 0) at = i + 1
                continue
            }
            out.add(at, k)
            seen.add(k)
            at++
        }
        return out
    }

    fun moved(key: String, by: Int, among: List<String>): PageRows {
        val next = ordered(among).toMutableList()
        val i = next.indexOf(key)
        if (i < 0 || i + by !in next.indices) return this
        java.util.Collections.swap(next, i, i + by)
        return copy(order = next)
    }

    /** To where another row stands, however many hidden ones are between them. */
    fun placing(key: String, at: String, among: List<String>): PageRows {
        val next = ordered(among).toMutableList()
        val to = next.indexOf(at)
        if (key == at || to < 0 || key !in next) return this
        next.remove(key)
        next.add(to, key)
        return copy(order = next)
    }

    fun showing(key: String, on: Boolean): PageRows = if ((key in hidden) == on) togglingHidden(key) else this

    fun togglingHidden(key: String): PageRows = copy(hidden = if (key in hidden) hidden - key else hidden + key)

    /** A blank name gives the row its own back. */
    fun renaming(key: String, name: String): PageRows =
        copy(renamed = if (name.isBlank()) renamed - key else renamed + (key to name.trim()))

    /**
     * The released app holds a site's anime lists in one row, here each has its own: what was said of
     * the one goes for all of them.
     */
    fun splitting(among: List<String>): PageRows {
        val newOrder = order.toMutableList()
        val newHidden = hidden.toMutableList()
        for ((one, start) in listOf("yourMalLists" to "mal:", "yourAnilistLists" to "anilist:")) {
            val own = among.filter { it.startsWith(start) }
            if (own.isEmpty()) continue
            for ((list, had) in listOf(newOrder to order, newHidden to hidden)) {
                val i = list.indexOf(one)
                if (i >= 0) {
                    list.removeAt(i)
                    list.addAll(i, own.filter { it !in had })
                }
            }
        }
        return copy(order = newOrder, hidden = newHidden)
    }

    /** The rows as this arrangement shows them; `includeHidden` while the page is being edited. */
    fun arranged(rows: List<BrowseRow>, includeHidden: Boolean = false): List<BrowseRow> {
        val shown = rows.filter { includeHidden || it.key !in hidden }.map { r -> renamed[r.key]?.let { r.copy(title = it) } ?: r }
        if (order.isEmpty()) return shown
        val byKey = shown.associateBy { it.key }
        return ordered(shown.map { it.key }).mapNotNull { byKey[it] }
    }

    companion object {
        /** `harbor.pageRows.<page>`, or `animeRows` of the profile's settings: the shape is the same. */
        fun from(json: JsonElement?): PageRows {
            val o = json as? JsonObject ?: return PageRows()
            return PageRows(
                o.strings("order").orEmpty(), o.strings("hidden").orEmpty(),
                o.obj("renamed").orEmpty().mapNotNull { (k, v) -> (v as? JsonPrimitive)?.takeIf { it.isString }?.let { k to it.content } }.toMap(),
            )
        }

        fun load(store: KeyStore, page: String, profile: String): PageRows =
            from(store.string(key(page, profile))?.let { Answer(200, it).json })

        private fun key(page: String, profile: String) = "pageRows.$profile.$page"

        /** A document with this change in it; fields this app doesn't know stay. */
        fun changing(doc: JsonObject, change: (PageRows) -> PageRows): JsonObject = JsonObject(doc + change(from(doc)).json())
    }
}
