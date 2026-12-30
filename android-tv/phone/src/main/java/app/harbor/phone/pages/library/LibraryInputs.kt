package app.harbor.phone.pages.library

import app.harbor.core.browse.BrowseOptions
import app.harbor.core.library.CalendarSource
import app.harbor.core.library.CustomCalendar
import kotlinx.serialization.json.JsonObject

/** What the pages of Library, Search and Calendar hang on, as it stands at one moment. */
data class LibraryInputs(
    val key: String? = null,
    val settings: JsonObject? = null,
    /** Who it is at Trakt and Simkl. */
    val signins: List<String?> = emptyList(),
    val addons: List<JsonObject> = emptyList(),
    /** What was saved, begun and marked. */
    val titles: List<Any?> = emptyList(),
) {
    enum class Change {
        /** What may be seen is decided otherwise. */
        rules,
        calendar, source, titles,
        /** Other addons: what they are asked for gives something else. */
        addons,
    }

    private val options get() = BrowseOptions.from(settings)
    private val calendar get() = listOf(options.region, options.language, options.hideAnime, CustomCalendar.from(settings))

    fun since(was: LibraryInputs): Set<Change> = buildSet {
        if (key != was.key) add(Change.rules)
        if (key != was.key || signins != was.signins || calendar != was.calendar) add(Change.calendar)
        if (CalendarSource.from(settings) != CalendarSource.from(was.settings)) add(Change.source)
        if (titles != was.titles || settings?.get("libraryBookmarkedOnly") != was.settings?.get("libraryBookmarkedOnly")) add(Change.titles)
        if (addons != was.addons || options.hideAdult != was.options.hideAdult || options.hideAnime != was.options.hideAnime) add(Change.addons)
    }
}
