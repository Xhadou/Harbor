package app.harbor.core.library

import app.harbor.tv.HttpError
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

data class CalendarState(
    val year: Int,
    val month: Int,
    val source: CalendarSource = CalendarSource.library,
    val kind: ReleaseFilter.Kind = ReleaseFilter.Kind.all,
    val onlySaved: Boolean = false,
    val dubbed: Boolean = false,
    val loading: Boolean = true,
    val failed: Boolean = false,
    /** The service it is of wants a sign-in first. */
    val signIn: Boolean = false,
    val releases: List<Release> = emptyList(),
    val saved: List<LibraryEntry> = emptyList(),
) {
    private val narrowed get() = saved.takeIf { onlySaved && source != CalendarSource.library }
    val shown: List<Release> get() = ReleaseFilter(kind, narrowed)(releases)
    fun count(k: ReleaseFilter.Kind): Int = ReleaseFilter(k, narrowed)(releases).size
}

/** The Calendar page, a month at a time; a month read once is kept while the page is. */
class CalendarModel(
    scope: CoroutineScope,
    private var calendar: ReleaseCalendar,
    private val library: suspend () -> ProfileLibrary,
    source: CalendarSource = CalendarSource.library,
    private val clock: BrowseClock = BrowseClock(),
) : PageModel<CalendarState>(scope, clock.wall().let { CalendarState(it.year, it.month, source) }) {
    private val kept = HashMap<String, List<Release>>()
    private var asking: Job? = null
    /** Nothing is asked for a page nobody has been to. */
    private var shown = false
    private val accounts = setOf(CalendarSource.trakt, CalendarSource.simkl, CalendarSource.anticipated)

    private val key get() = now.run { "$source|$year-$month|${dubbed && source == CalendarSource.anime}" }

    fun load(again: Boolean = false) {
        shown = true
        asking?.cancel()
        val key = key
        val had = kept[key]
        set { copy(releases = had.orEmpty(), loading = had == null, failed = false, signIn = false) }
        if (had != null && !again) return
        asking = scope.launch {
            val read = attempt { library() }
            val mine = read ?: ProfileLibrary()
            set { copy(saved = mine.saved) }
            val asked = now
            var signIn = false
            val list = attempt {
                // A library that couldn't be read isn't an empty one.
                if (read == null && asked.source == CalendarSource.library) throw IOException("library not read")
                try {
                    calendar.month(asked.year, asked.month, asked.source, mine.saved, mine.history, asked.dubbed) { part ->
                        if (part.isNotEmpty()) set { if (loading) copy(releases = part) else this }
                    }
                } catch (e: HttpError) {
                    signIn = e.code == 401 && asked.source in accounts
                    throw e
                }
            }
            ensureActive()
            if (list != null) kept[key] = list
            set { copy(releases = list ?: releases, loading = false, failed = list == null, signIn = signIn) }
        }
    }

    fun go(by: Int) {
        val m = now.year * 12 + now.month - 1 + by
        set { copy(year = m / 12, month = m % 12 + 1) }
        load()
    }

    fun today() {
        val n = clock.wall()
        val by = (n.year * 12 + n.month) - (now.year * 12 + now.month)
        if (by != 0) go(by)
    }

    fun pick(source: CalendarSource) {
        set { copy(source = source) }
        load()
    }

    fun filter(kind: ReleaseFilter.Kind = now.kind, onlySaved: Boolean = now.onlySaved) = set { copy(kind = kind, onlySaved = onlySaved) }

    fun dubbed(on: Boolean) {
        set { copy(dubbed = on) }
        load()
    }

    /** The custom calendar's choices changed. */
    fun chosen(next: ReleaseCalendar) {
        calendar = next
        kept.clear()
        if (shown) load()
    }

    /** The month in view stays while it is asked anew. */
    fun libraryChanged() {
        val here = key
        kept.keys.removeAll { it.startsWith("library|") && it != here }
        if (shown) load(again = true)
    }
}
