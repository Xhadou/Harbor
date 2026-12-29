package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.tv.Meta
import java.util.UUID

/** A collection being made or changed. Nothing is written until it is saved. */
data class CollectionDraft(
    val of: String? = null,
    val held: Held = Held(),
    /** The title it was begun with, from that title's menu. */
    val adding: Meta? = null,
    val id: String = UUID.randomUUID().toString(),
) {
    /** What Save writes; anything else isn't a change. */
    data class Held(
        val name: String = "",
        val about: String = "",
        val tags: List<String> = emptyList(),
        val numbered: Boolean = false,
        val cover: String? = null,
        val background: String? = null,
        val pages: Set<CollectionRows.Page> = emptySet(),
        val items: List<TitleCollection.Item> = emptyList(),
    )

    val collection: TitleCollection
        get() = TitleCollection(of ?: id, held.name, held.about, held.cover, held.background, held.tags, held.numbered, held.items)

    /** The collection and the pages it is a row on, in one go; its id. */
    fun save(collections: MyCollections, rows: CollectionRows): String {
        val c = collection
        collections.save(c)
        val known = collections.all.map { it.id }
        for (page in CollectionRows.Page.entries) rows.set(c.id, page, page in held.pages, known)
        return c.id
    }

    companion object {
        fun adding(m: Meta) = CollectionDraft(held = Held(items = listOf(TitleCollection.Item.of(m))), adding = m)

        fun of(c: TitleCollection, pages: Set<CollectionRows.Page>) =
            CollectionDraft(c.id, Held(c.name, c.description.orEmpty(), c.tags, c.numbered, c.coverImage, c.bgImage, pages, c.items))
    }
}

/** What to say when a change to a collection was refused. */
object CollectionWords {
    fun refused(f: MyCollections.Failure): String = when (f) {
        MyCollections.Failure.full -> tr("That's as many as there may be.")
        MyCollections.Failure.pageFull -> tr("That page has as many collection rows as it takes.")
        MyCollections.Failure.missing -> tr("It isn't there any more.")
        MyCollections.Failure.invalid -> tr("Give it a name.")
        MyCollections.Failure.unreadable -> tr("Your collections couldn't be read.")
    }
}
