package app.harbor.phone.pages.library

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.LocalStore
import app.harbor.core.library.MyCollections

/** A profile's collections and their rows: one for Home, the card menus and the Library, over one store. */
class CollectionKeeper(store: LocalStore, profile: String, private val follow: () -> Unit = {}) {
    val collections = MyCollections(store, profile)
    val rows = CollectionRows(store)
    /** Goes up with every change to the collections or their rows. */
    var version by mutableIntStateOf(0)
        private set

    /** Something was written: Home and the pages with rows of them follow. */
    fun changed() {
        version++
        follow()
    }
}
