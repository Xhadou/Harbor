package app.harbor.core.library

import app.harbor.tv.Meta
import app.harbor.tv.Parser
import java.util.UUID
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** A collection somebody made: a name, and titles in their own order (src/lib/collections.ts). */
data class TitleCollection(
    val id: String = "",
    val name: String = "",
    val description: String? = null,
    val coverImage: String? = null,
    val bgImage: String? = null,
    val tags: List<String> = emptyList(),
    /** Its cards are numbered 1, 2, 3. */
    val numbered: Boolean = false,
    val items: List<Item> = emptyList(),
    val createdAt: Long = 0,
    val updatedAt: Long = 0,
) {
    /** `type` is "movie", "series" or "manga". */
    data class Item(val id: String, val type: String, val name: String = "", val altTitle: String? = null, val poster: String? = null, val addedAt: Long? = null) {
        /** The title to open. There is no page for a manga. */
        val meta: Meta? get() = if (type == "manga") null else Meta(id = id, type = type, name = name, poster = poster)

        companion object {
            fun of(m: Meta) = Item(m.id, typeOf(m.type, m.id), m.name, poster = m.poster)

            fun typeOf(type: String?, id: String): String = when (type) {
                "series", "tv", "anime" -> "series"
                "movie" -> "movie"
                "manga" -> "manga"
                else -> if (listOf("kitsu:", "mal:", "anilist:", "anidb:").any { id.lowercase().startsWith(it) } || ":tv:" in id || ":series:" in id) "series" else "movie"
            }
        }
    }

    fun contains(itemId: String): Boolean = items.any { it.id == itemId }
}

private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
private fun JsonElement?.long(): Long? = (this as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()?.toLong()
private fun JsonElement?.list(): List<JsonElement> = (this as? JsonArray).orEmpty()

/**
 * The collections kept on this phone: read, made and edited. They are shared by the profiles, or a
 * profile's own when its settings are. An edit changes what it is about and nothing else in the
 * document, whatever a later version put there; a document that can't be read is never written over.
 */
class MyCollections(
    private val store: LocalStore,
    profile: String? = null,
    private val now: () -> Long = System::currentTimeMillis,
    private val newId: () -> String = { UUID.randomUUID().toString() },
) {
    enum class Failure {
        /** The stored document isn't one. */
        unreadable,
        /** There is no such collection, or title in it. */
        missing,
        /** As many collections, titles or tags as there may be. */
        full,
        /** It needs a name, or a title an id. */
        invalid,
        /** The page has as many rows as it takes. */
        pageFull,
    }

    class Refused(val failure: Failure) : IllegalStateException(failure.name)

    enum class Change { added, alreadyThere, moved, removed, updated, unchanged }

    companion object {
        const val most = 24
        const val mostItems = 100
        const val longestName = 80
        const val longestDescription = 500
        const val mostTags = 8
        const val longestTag = 24
        const val sharedKey = "harbor.collections.v1"

        private fun key(profile: String) = "harbor.collections.$profile"

        /** The profile is gone. */
        fun forget(store: LocalStore, profile: String) = store.remove(key(profile))

        fun tag(raw: String): String = raw.split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ").filter { it != '<' && it != '>' }.take(longestTag)

        private fun fail(f: Failure): Nothing = throw Refused(f)
    }

    private val key = profile?.let(::key) ?: sharedKey

    /** Last edited first. */
    val all: List<TitleCollection>
        get() = runCatching { stored() }.getOrDefault(emptyList()).mapNotNull(::read).sortedByDescending { it.updatedAt }

    fun collection(id: String): TitleCollection? = all.firstOrNull { it.id == id }

    /** The collections a title is in. */
    fun containing(itemId: String): Set<String> = all.filter { it.contains(itemId) }.map { it.id }.toSet()

    private fun read(j: JsonElement): TitleCollection? {
        val o = j as? JsonObject ?: return null
        val tags = ArrayList<String>()
        for (raw in o["tags"].list()) {
            val t = tag(raw.str() ?: continue)
            if (tags.size < mostTags && t.isNotEmpty() && tags.none { it.equals(t, true) }) tags += t
        }
        fun image(k: String) = o[k].str()?.takeIf { i -> listOf("https:", "http:", "data:", "file:").any { i.startsWith(it) } }
        return TitleCollection(
            o["id"].str() ?: return null, o["name"].str() ?: return null, o["description"].str(), image("coverImage"), image("bgImage"), tags,
            (o["numbered"] as? JsonPrimitive)?.contentOrNull == "true",
            o["items"].list().mapNotNull { e ->
                val i = e as? JsonObject ?: return@mapNotNull null
                val type = i["type"].str()
                TitleCollection.Item(
                    i["id"].str() ?: return@mapNotNull null, if (type == "series" || type == "manga") type else "movie",
                    i["name"].str().orEmpty(), i["altTitle"].str(), i["poster"].str(), i["addedAt"].long(),
                )
            },
            o["createdAt"].long() ?: 0, o["updatedAt"].long() ?: 0,
        )
    }

    /** A profile that never edited them sees the shared ones; its first edit makes them its own. */
    private fun stored(): List<JsonElement> {
        val text = store.string(key) ?: store.string(sharedKey) ?: return emptyList()
        return runCatching { Parser.parseToJsonElement(text) as JsonArray }.getOrElse { fail(Failure.unreadable) }
    }

    private fun write(list: List<JsonElement>) = store.set(JsonArray(list).toString(), key)

    private fun items(o: Map<String, JsonElement>): List<JsonElement> = o["items"].list()
    private fun idOf(e: JsonElement): String? = (e as? JsonObject)?.get("id").str()
    private fun at(id: String, list: List<JsonElement>): Int = list.indexOfFirst { idOf(it) == id }

    /** Changes one collection's stored fields; `change` says what came of it. */
    @Synchronized
    private fun edit(id: String, change: (MutableMap<String, JsonElement>) -> Change): Change {
        val list = stored().toMutableList()
        val i = at(id, list)
        if (i < 0) fail(Failure.missing)
        val o = (list[i] as JsonObject).toMutableMap()
        val done = change(o)
        if (done == Change.unchanged || done == Change.alreadyThere) return done
        o["updatedAt"] = JsonPrimitive(now())
        list[i] = JsonObject(o)
        write(list)
        return done
    }

    private fun item(i: TitleCollection.Item): Map<String, JsonElement> = buildMap {
        put("id", JsonPrimitive(i.id)); put("type", JsonPrimitive(i.type)); put("name", JsonPrimitive(i.name))
        i.altTitle?.let { put("altTitle", JsonPrimitive(it)) }
        i.poster?.let { put("poster", JsonPrimitive(it)) }
        i.addedAt?.let { put("addedAt", JsonPrimitive(it)) }
    }

    private fun put(o: MutableMap<String, JsonElement>, key: String, value: String?) {
        if (value.isNullOrBlank()) o.remove(key) else o[key] = JsonPrimitive(value)
    }

    /** A new collection, with titles in it if there are any already; its id. */
    fun create(name: String, items: List<TitleCollection.Item> = emptyList(), description: String = ""): String {
        val id = newId()
        if (items.size > mostItems) fail(Failure.full)
        save(TitleCollection(id = id, name = name, description = description, items = items))
        return id
    }

    /** What the editor saves, in one step: the collection of this id is made, or its fields replaced. */
    @Synchronized
    fun save(draft: TitleCollection) {
        val name = draft.name.trim().take(longestName)
        if (name.isEmpty() || draft.id.isBlank() || draft.items.any { it.id.isBlank() }) fail(Failure.invalid)
        val list = stored().toMutableList()
        val i = at(draft.id, list)
        if (i < 0 && list.size >= most) fail(Failure.full)
        val o = (list.getOrNull(i) as? JsonObject)?.toMutableMap() ?: mutableMapOf<String, JsonElement>("id" to JsonPrimitive(draft.id))
        val had = items(o)
        o["name"] = JsonPrimitive(name)
        put(o, "description", draft.description?.trim()?.take(longestDescription))
        o["items"] = JsonArray(draft.items.distinctBy { it.id }.take(mostItems).map { n ->
            val old = had.getOrNull(at(n.id, had)) as? JsonObject
            JsonObject(old.orEmpty() + item(n))
        })
        val tags = draft.tags.map(::tag).filter { it.isNotEmpty() }
        if (tags.isEmpty()) o.remove("tags") else o["tags"] = JsonArray(tags.take(mostTags).map(::JsonPrimitive))
        if (draft.numbered) o["numbered"] = JsonPrimitive(true) else o.remove("numbered")
        // An image this build can't show comes back from the editor as none: it stays.
        val was = list.getOrNull(i)?.let(::read)
        if (was == null || was.coverImage != draft.coverImage) put(o, "coverImage", draft.coverImage)
        if (was == null || was.bgImage != draft.bgImage) put(o, "bgImage", draft.bgImage)
        val t = now()
        o.getOrPut("createdAt") { JsonPrimitive(t) }
        o["updatedAt"] = JsonPrimitive(t)
        if (i >= 0) list[i] = JsonObject(o) else list += JsonObject(o)
        write(list)
    }

    /** `description` null leaves it as it is; a blank one takes it off. */
    fun rename(id: String, name: String, description: String? = null): Change {
        val cut = name.trim().take(longestName)
        if (cut.isEmpty()) fail(Failure.invalid)
        return edit(id) { o ->
            val before = o.toMap()
            o["name"] = JsonPrimitive(cut)
            if (description != null) put(o, "description", description.trim().take(longestDescription))
            if (o.toMap() == before) Change.unchanged else Change.updated
        }
    }

    /** Gives back the collection as it was stored, for [putBack]. */
    @Synchronized
    fun delete(id: String): JsonElement {
        val list = stored().toMutableList()
        val i = at(id, list)
        if (i < 0) fail(Failure.missing)
        return list.removeAt(i).also { write(list) }
    }

    /** Just as it was before [delete], times and all. */
    @Synchronized
    fun putBack(was: JsonElement) {
        val id = idOf(was) ?: fail(Failure.invalid)
        val list = stored()
        if (at(id, list) >= 0) return
        if (list.size >= most) fail(Failure.full)
        write(list + was)
    }

    fun add(i: TitleCollection.Item, to: String): Change {
        if (i.id.isBlank()) fail(Failure.invalid)
        return edit(to) { o ->
            val items = items(o)
            if (at(i.id, items) >= 0) return@edit Change.alreadyThere
            if (items.size >= mostItems) fail(Failure.full)
            o["items"] = JsonArray(items + JsonObject(item(i)))
            Change.added
        }
    }

    fun remove(itemId: String, from: String): Change = edit(from) { o ->
        val items = items(o)
        if (at(itemId, items) < 0) return@edit Change.unchanged
        o["items"] = JsonArray(items.filter { idOf(it) != itemId })
        Change.removed
    }

    /** A title taken out, as it was stored, and where it stood. */
    data class Taken(val item: JsonElement, val at: Int, val after: String?)

    fun take(itemId: String, from: String): Taken {
        var out: Taken? = null
        edit(from) { o ->
            val items = items(o).toMutableList()
            val at = at(itemId, items)
            if (at < 0) fail(Failure.missing)
            out = Taken(items.removeAt(at), at, if (at > 0) idOf(items[at - 1]) else null)
            o["items"] = JsonArray(items)
            Change.removed
        }
        return out ?: fail(Failure.missing)
    }

    /** Back behind the title it followed; everything else stays as it is now. */
    fun putBack(t: Taken, into: String): Change = edit(into) { o ->
        val items = items(o).toMutableList()
        if (idOf(t.item)?.let { at(it, items) >= 0 } == true) return@edit Change.alreadyThere
        if (items.size >= mostItems) fail(Failure.full)
        val behind = t.after?.let { at(it, items) }?.takeIf { it >= 0 }
        items.add(behind?.plus(1) ?: minOf(t.at, items.size), t.item)
        o["items"] = JsonArray(items)
        Change.added
    }

    /** Titles not named keep their order, after the named ones. */
    fun reorder(id: String, order: List<String>): Change = edit(id) { o ->
        val rest = items(o).toMutableList()
        val next = order.mapNotNull { i -> at(i, rest).takeIf { it >= 0 }?.let { rest.removeAt(it) } } + rest
        if (next == items(o)) return@edit Change.unchanged
        o["items"] = JsonArray(next)
        Change.updated
    }

    fun addTag(raw: String, to: String): Change {
        val tag = tag(raw)
        if (tag.isEmpty()) fail(Failure.invalid)
        return edit(to) { o ->
            val tags = o["tags"].list().mapNotNull { it.str() }
            if (tags.any { it.equals(tag, true) }) return@edit Change.alreadyThere
            if (tags.size >= mostTags) fail(Failure.full)
            o["tags"] = JsonArray((tags + tag).map(::JsonPrimitive))
            Change.added
        }
    }

    fun number(id: String, on: Boolean): Change = edit(id) { o ->
        if (((o["numbered"] as? JsonPrimitive)?.contentOrNull == "true") == on) return@edit Change.unchanged
        if (on) o["numbered"] = JsonPrimitive(true) else o.remove("numbered")
        Change.updated
    }
}

/** Which collections are rows on which page (page-collection-rows.ts), six a page. */
class CollectionRows(private val store: LocalStore) {
    enum class Page { home, movies, shows, anime }

    companion object {
        const val most = 6
        const val key = "harbor.pagecollrows.v1"
    }

    private fun stored(): Map<String, JsonElement> {
        val text = store.string(key) ?: return emptyMap()
        return runCatching { Parser.parseToJsonElement(text) as JsonObject }.getOrElse { throw MyCollections.Refused(MyCollections.Failure.unreadable) }
    }

    private fun kept(page: Page): List<String> = runCatching { stored()[page.name].list().mapNotNull { it.str() } }.getOrDefault(emptyList())

    /** The rows of a page among `known`, the collections there are. */
    fun ids(page: Page, known: List<String>): List<String> = kept(page).filter { it in known }.distinct().take(most)

    fun pages(id: String): Set<Page> = Page.entries.filter { id in kept(it) }.toSet()

    /** No room on the page for one more; one that is there already may stay. */
    fun isFull(page: Page, id: String, known: List<String>): Boolean = id !in kept(page) && kept(page).count { it in known } >= most

    @Synchronized
    fun set(id: String, page: Page, present: Boolean, known: List<String>): MyCollections.Change {
        if (id !in known) throw MyCollections.Refused(MyCollections.Failure.missing)
        val o = stored().toMutableMap()
        val list = o[page.name].list().mapNotNull { it.str() }
        if ((id in list) == present) return if (present) MyCollections.Change.alreadyThere else MyCollections.Change.unchanged
        if (present && list.count { it in known } >= most) throw MyCollections.Refused(MyCollections.Failure.pageFull)
        o[page.name] = JsonArray((if (present) list + id else list - id).map(::JsonPrimitive))
        store.set(JsonObject(o).toString(), key)
        return if (present) MyCollections.Change.added else MyCollections.Change.removed
    }

    /** Off every page, with the collection itself. */
    @Synchronized
    fun purge(id: String) {
        val o = runCatching { stored() }.getOrNull()?.toMutableMap() ?: return
        var changed = false
        for (p in Page.entries) {
            val list = o[p.name] as? JsonArray ?: continue
            if (list.none { it.str() == id }) continue
            o[p.name] = JsonArray(list.filter { it.str() != id })
            changed = true
        }
        if (changed) store.set(JsonObject(o).toString(), key)
    }
}
