package app.harbor.phone

import app.harbor.core.library.LibraryLine
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.LibraryEntry
import app.harbor.core.library.LibraryKind
import app.harbor.core.library.LibrarySort
import app.harbor.core.library.LibraryView
import app.harbor.core.library.LocalStore
import app.harbor.core.library.MyCollections
import app.harbor.core.library.TitleCollection
import app.harbor.phone.pages.library.CollectionActions
import app.harbor.phone.pages.search.Held
import app.harbor.tv.LibItem
import org.junit.Assert.assertEquals
import org.junit.Test

class Memory : LocalStore {
    val kept = HashMap<String, String>()
    override fun string(key: String) = kept[key]
    override fun set(value: String, key: String) { kept[key] = value }
    override fun remove(key: String) { kept.remove(key) }
}

class LibraryTest {
    private fun item(id: String, type: String = "movie") = TitleCollection.Item(id, type, id)

    @Test fun removingCanBeUndone() {
        val store = Memory()
        val all = MyCollections(store)
        val rows = CollectionRows(store)
        val id = all.create("Mine", listOf(item("a"), item("b"), item("c")))
        rows.set(id, CollectionRows.Page.home, true, listOf(id))

        val back = CollectionActions.takeOut(all, "b", id)!!
        assertEquals(listOf("a", "c"), all.collection(id)!!.items.map { it.id })
        back()
        assertEquals(listOf("a", "b", "c"), all.collection(id)!!.items.map { it.id })

        val again = CollectionActions.delete(all, rows, id)!!
        assertEquals(null, all.collection(id))
        assertEquals(emptySet<CollectionRows.Page>(), rows.pages(id))
        again()
        assertEquals("Mine", all.collection(id)!!.name)
        assertEquals(setOf(CollectionRows.Page.home), rows.pages(id))
    }

    @Test fun whatIsHeldStaysWhereItIsWhenTheRestIsMoved() {
        val items = listOf(item("a", "series"), item("held"), item("b", "series"))
        assertEquals(listOf("b", "held", "a"), CollectionActions.move(items, 0, 1, setOf(Held.movies)).map { it.id })
    }

    @Test fun letterboxdIsAPlaceOnlyWhereItsAddonIs() {
        val some = LibraryLine.lines(emptySet(), 0, 0, 0, 0, 0, letterboxd = true)
        assertEquals(listOf(LibraryLine.Part.watchlist, LibraryLine.Part.history, LibraryLine.Part.letterboxd), some.map { it.part })
        assertEquals(null, some.last().count)
        assertEquals(2, LibraryLine.lines(emptySet(), 0, 0, 0, 0, 0).size)
    }

    @Test fun sortAndFilter() {
        fun entry(name: String, type: String, date: Long) = LibraryEntry(LibItem(_id = name, name = name, type = type), date = date, watched = false, point = null)
        val all = listOf(entry("b", "movie", 1), entry("a", "series", 2))
        fun names(v: LibraryView) = v.groups(all).flatMap { it.items }.map { it.id }
        assertEquals(listOf("a", "b"), names(LibraryView(byDate = false)))
        assertEquals(listOf("a", "b"), names(LibraryView(sort = LibrarySort.title)))
        assertEquals(listOf("b"), names(LibraryView(kind = LibraryKind.movie, byDate = false)))
    }
}
