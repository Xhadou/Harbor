package app.harbor.phone.pages.library

import app.harbor.core.library.CollectionDraft
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.MyCollections
import app.harbor.core.library.TitleCollection
import app.harbor.phone.pages.search.Held
import app.harbor.phone.pages.search.isOpen

/** Changes to collections that can be taken back. Each gives back what undoes it, or null where nothing was changed. */
object CollectionActions {
    fun takeOut(all: MyCollections, item: String, from: String): (() -> Unit)? = try {
        val taken = all.take(item, from)
        ({ runCatching { all.putBack(taken, from) }; Unit })
    } catch (e: MyCollections.Refused) {
        null
    }

    /** With the pages it was a row on. */
    fun delete(all: MyCollections, rows: CollectionRows, id: String): (() -> Unit)? = try {
        val pages = rows.pages(id)
        val was = all.delete(id)
        rows.purge(id)
        ({
            runCatching {
                all.putBack(was)
                val known = all.all.map { it.id }
                for (p in pages) rows.set(id, p, true, known)
            }
            Unit
        })
    } catch (e: MyCollections.Refused) {
        null
    }

    /**
     * The collection as the editor holds it, saved; its name. Asked first whether its rows have room, or it would be
     * saved and they not. Throws [MyCollections.Refused].
     */
    fun save(draft: CollectionDraft, all: MyCollections, rows: CollectionRows, name: String): String {
        if (draft.of != null && all.collection(draft.of!!) == null) throw MyCollections.Refused(MyCollections.Failure.missing)
        val named = draft.copy(held = draft.held.copy(name = draft.held.name.ifBlank { name }))
        val id = named.of ?: named.id
        for (p in named.held.pages) if (rows.isFull(p, id, all.all.map { it.id })) throw MyCollections.Refused(MyCollections.Failure.pageFull)
        named.save(all, rows)
        return named.held.name.trim()
    }

    // Changed by someone who doesn't see what is held: that stays, and stays where it is.
    private fun slots(items: List<TitleCollection.Item>, held: Set<Held>) = items.indices.filter { items[it].isOpen(held) }

    /** The open title at [from] to the place of the open title at [to]. */
    fun move(items: List<TitleCollection.Item>, from: Int, to: Int, held: Set<Held>): List<TitleCollection.Item> {
        val slots = slots(items, held)
        if (from !in slots.indices || to !in slots.indices) return items
        val open = slots.map { items[it] }.toMutableList()
        open.add(to, open.removeAt(from))
        return items.toMutableList().also { out -> slots.forEachIndexed { i, at -> out[at] = open[i] } }
    }
}
