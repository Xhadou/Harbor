package app.harbor.phone.pages.library

import androidx.compose.runtime.staticCompositionLocalOf
import app.harbor.core.base.tr
import app.harbor.core.library.CalendarModel
import app.harbor.core.library.CollectionRows
import app.harbor.core.library.LibraryEntry
import app.harbor.core.library.LibraryLine
import app.harbor.core.library.LibraryModel
import app.harbor.core.library.MyCollections
import app.harbor.core.library.ProfileLibrary
import app.harbor.core.library.ReminderDesk
import app.harbor.phone.base.SagaRef
import app.harbor.phone.pages.search.Held
import app.harbor.tv.Meta
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** An addon's own collection: its titles, and what it says of itself. */
data class AddonMembers(val titles: List<Meta>, val art: String? = null, val story: String? = null)

/**
 * What the Library's pages ask of the app, for the profile that is in. The app's own joins it to the model; what it
 * returns as a value is read as Compose state.
 */
interface LibraryDesk {
    val model: LibraryModel
    /** The places the profile has: one it hid or a PIN holds is left out. */
    val places: Set<LibraryLine.Part>
    /** What a PIN holds of the titles. */
    val held: Set<Held>
    val kid: Boolean
    val hasKey: Boolean
    val downloads: Int
    val collections: MyCollections
    val collectionRows: CollectionRows
    /** Goes up with every change to the collections or their rows. */
    val collectionsVersion: Int
    /** Something was written: [collectionsVersion] goes up, and the pages with rows of them are drawn anew. */
    fun collectionsChanged()
    val reminders: ReminderDesk
    val calendar: CalendarModel
    val settings: JsonObject?
    fun change(key: String, value: JsonElement)
    val canOpenSettings: Boolean
    fun openSettings(page: String)
    val hasTrakt: Boolean

    /** The profile's own, with what its trackers have beside it. */
    fun saved(library: ProfileLibrary): List<LibraryEntry> = library.saved
    fun history(library: ProfileLibrary): List<LibraryEntry> = library.history
    /** The years titles came out in, asked for once, for a sort by them. */
    suspend fun withYears(entries: List<LibraryEntry>): List<LibraryEntry> = entries
    /** Where this line's history can be taken from; false for a tracker's. */
    fun canRemove(entry: LibraryEntry, library: ProfileLibrary): Boolean
    fun removeHistory(entry: LibraryEntry)
    /** Films and shows of this name, for adding to a collection. Throws where they can't be had. */
    suspend fun find(query: String): List<Meta>
    /** TMDB's film series: of this name, of this category, or the best known; [page] from 0, empty past the end. */
    suspend fun series(query: String, category: String?, page: Int): List<SagaRef>
    /** Null where its addon knows of no titles in it. Throws where it can't be asked. */
    suspend fun members(title: Meta): AddonMembers?
}

/** Null until the app has a profile in: the pages show their waiting shape. */
val LocalLibraryDesk = staticCompositionLocalOf<LibraryDesk?> { null }

fun titleCount(n: Int): String = if (n == 1) tr("{n} title", "n" to 1) else tr("{n} titles", "n" to n)
