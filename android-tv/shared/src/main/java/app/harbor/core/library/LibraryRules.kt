package app.harbor.core.library

import app.harbor.core.base.tr
import app.harbor.tv.LibItem
import app.harbor.tv.OwnerRecord
import app.harbor.tv.TvProfile
import app.harbor.tv.loginHolder
import app.harbor.tv.seasonEpisode
import java.text.Collator
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * Profiles on one Stremio login share one cloud library: Stremio has no sub-profiles. With
 * "Keep each profile's library separate" on, Loaf records per profile which titles it put in.
 * A title nobody has a record for belongs to the profile holding the login.
 */
data class LibraryShare(
    val profile: String,
    /** The profile whose Stremio login this is. */
    val holder: String,
    /** Everyone on the login, this profile among them. */
    val group: List<String>,
    val records: Map<String, Map<String, OwnerRecord>> = emptyMap(),
) {
    /** The latest of a profile's records for any of a title's ids. */
    private fun record(who: String, ids: List<String>): OwnerRecord? = ids.mapNotNull { records[who]?.get(it) }.maxByOrNull { it.t }

    fun owns(ids: List<String>): Boolean = owns(profile, ids)

    fun owns(who: String, ids: List<String>): Boolean {
        record(who, ids)?.let { return it.on }
        if (group.any { it != who && record(it, ids)?.on == true }) return false
        return who == holder
    }

    /** Another profile still has it, so the cloud's copy has to stay. */
    fun heldByOthers(ids: List<String>): Boolean = group.any { it != profile && owns(it, ids) }

    data class Write(val profile: String, val on: Boolean, val t: Long)

    /**
     * The records that go with this profile putting a title in or taking it out at [t]. The
     * holder is written down first: an untagged title in the cloud is theirs and stays so, and
     * one the cloud didn't hold must not fall to them when this profile lets go of it.
     */
    fun writes(ids: List<String>, on: Boolean, inCloud: Boolean, t: Long): List<Write> {
        val out = ArrayList<Write>()
        if (on && holder != profile && record(holder, ids) == null) {
            if (!inCloud) out += Write(holder, false, t - 1) else if (owns(holder, ids)) out += Write(holder, true, t - 1)
        }
        return out + Write(profile, on, t)
    }

    companion object {
        /** Null for a login nobody else uses, and with the libraries not kept apart. */
        fun of(profile: String, profiles: List<TvProfile>, settings: JsonObject?): LibraryShare? {
            val holder = loginHolder(profiles, profile)
            val group = profiles.filter { loginHolder(profiles, it.syncId) == holder }.map { it.syncId }
            if (group.size <= 1 || !separates(settings)) return null
            return LibraryShare(profile, holder, group)
        }

        /** On unless chosen off; settings from before that was the default read as on. */
        fun separates(s: JsonObject?): Boolean = s?.get("_libraryPerProfileV1").jBool() != true || s?.get("libraryPerProfile").jBool() != false
    }
}

/** A title on the Library page. */
data class LibraryEntry(
    val item: LibItem,
    /** Every id it is kept under. */
    val ids: List<String>,
    /** When it was put there, or last watched in the history. */
    val date: Long?,
    val watched: Boolean,
    /** 0..1 */
    val progress: Double,
    /** Season and episode. */
    val episode: Pair<Int, Int>?,
    /** The library doesn't say it; a page that looked the title up fills it in, for the sort by year. */
    val year: Int? = null,
) {
    val id: String get() = item._id
    val isMovie: Boolean get() = item.type == "movie"
    val started: Boolean get() = watched || (item.state?.timeOffset ?: 0L) > 0
    /** What is left of it, where it was begun and not finished. */
    val leftMs: Long? get() = if (watched) null else item.state?.let { if (it.duration > 0) it.duration - it.timeOffset else null }
}

fun LibraryEntry(item: LibItem, ids: List<String>? = null, date: Long?, watched: Boolean? = null, point: Double?): LibraryEntry {
    val s = item.state
    val share = if (s != null && s.duration > 0) s.timeOffset.toDouble() / s.duration else null
    val episode = when {
        item.type == "movie" -> null
        (s?.season ?: 0) > 0 && (s?.episode ?: 0) > 0 -> s!!.season!! to s.episode!!
        else -> seasonEpisode(item._id, s?.video_id)?.takeIf { it.second > 0 }
    }
    return LibraryEntry(
        item, ids ?: listOf(item._id), date,
        watched ?: ((s?.flaggedWatched ?: 0) > 0 || (s?.timesWatched ?: 0) > 0 || (share != null && share >= (point ?: 0.9))),
        minOf(1.0, share ?: 0.0), episode,
    )
}

enum class LibrarySort {
    recent, title, year;

    val label: String get() = when (this) { recent -> "Recent"; title -> "A-Z"; year -> "Year" }
}

enum class LibraryKind { all, movie, series }

/** `part`: which of the page's lists it is from, where there are two. */
data class LibraryGroup(val title: String, val items: List<LibraryEntry>, val part: String = "") {
    val id: String get() = part + title
}

/** What the page's controls are set to. */
data class LibraryView(
    val kind: LibraryKind = LibraryKind.all,
    val text: String = "",
    val sort: LibrarySort = LibrarySort.recent,
    /** Leaves out what was watched or started. */
    val hideWatched: Boolean = false,
    /** By when it was added: Today, This week, … Off, one list. */
    val byDate: Boolean = true,
) {
    /** Something is left out. */
    val isNarrowed: Boolean get() = hideWatched || kind != LibraryKind.all

    /** The same order with nothing left out. */
    val everything: LibraryView get() = copy(kind = LibraryKind.all, hideWatched = false)

    fun shows(e: LibraryEntry): Boolean {
        if (hideWatched && e.started) return false
        if (kind != LibraryKind.all && e.isMovie != (kind == LibraryKind.movie)) return false
        val q = text.trim().lowercase()
        return q.isEmpty() || q in e.item.name.lowercase()
    }

    fun groups(entries: List<LibraryEntry>, clock: BrowseClock = BrowseClock()): List<LibraryGroup> {
        val shown = entries.filter(::shows)
        if (shown.isEmpty()) return emptyList()
        val newest = shown.sortedByDescending { it.date ?: Long.MIN_VALUE }
        return when {
            sort == LibrarySort.title -> {
                val collator = Collator.getInstance().apply { strength = Collator.PRIMARY }
                listOf(LibraryGroup("A to Z", shown.sortedWith { a, b -> collator.compare(a.item.name, b.item.name) }))
            }
            sort == LibrarySort.year -> listOf(LibraryGroup("By year", shown.sortedByDescending { it.year ?: 0 }))
            !byDate -> listOf(LibraryGroup("Everything", newest))
            else -> newest.groupBy { bucket(it.date, clock) }.entries.sortedBy { it.key.first }.map { LibraryGroup(it.key.second, it.value) }
        }
    }

    private fun bucket(ms: Long?, clock: BrowseClock): Pair<Int, String> {
        if (ms == null) return 1000 to "No date"
        val days = (clock.now() - ms).toDouble() / 86_400_000
        if (days < 1) return 0 to "Today"
        if (days < 7) return 1 to "This week"
        if (days < 30) return 2 to "This month"
        val year = clock.wall(ms).year
        return (10 + clock.wall().year - year) to year.toString()
    }

    companion object {
        /** The profile's own sort (`librarySort`). */
        fun of(settings: JsonObject?): LibraryView = LibraryView(
            sort = (settings?.get("librarySort") as? JsonPrimitive)?.contentOrNull?.let { s -> LibrarySort.entries.firstOrNull { it.name == s } } ?: LibrarySort.recent,
        )

        /** How many of each kind there are, whatever the controls say. */
        fun counts(entries: List<LibraryEntry>): Map<LibraryKind, Int> {
            val films = entries.count { it.isMovie }
            return mapOf(LibraryKind.all to entries.size, LibraryKind.movie to films, LibraryKind.series to entries.size - films)
        }
    }
}

/** One line of My Library: a place in it, and how much there is. */
data class LibraryLine(val part: Part, /** Null where a number would say nothing. */ val count: Int?) {
    enum class Part { watchlist, downloads, collections, history, calendar, letterboxd }

    companion object {
        /** Only the places the profile has: one it hid or a PIN holds isn't counted either. */
        fun lines(places: Set<Part>, saved: Int, downloads: Int, collections: Int, history: Int, news: Int, letterboxd: Boolean = false): List<LibraryLine> = listOfNotNull(
            LibraryLine(Part.watchlist, saved),
            LibraryLine(Part.downloads, downloads).takeIf { Part.downloads in places },
            LibraryLine(Part.collections, collections).takeIf { Part.collections in places },
            LibraryLine(Part.history, history),
            LibraryLine(Part.calendar, news.takeIf { it > 0 }).takeIf { Part.calendar in places },
            LibraryLine(Part.letterboxd, null).takeIf { letterboxd },
        )
    }

    val title: String get() = when (part) {
        Part.watchlist -> tr("Watchlist")
        Part.downloads -> tr("Downloads")
        Part.collections -> tr("Collections")
        Part.history -> tr("History")
        Part.calendar -> tr("Calendar")
        Part.letterboxd -> "Letterboxd"
    }
}

/** Where a title's history is kept, and so where it is removed from. */
enum class HistoryPlace {
    stremio, harbor;

    companion object {
        /** `own`: what the profile itself watched; the rest of the list is a tracker's. `stremio`: its watching is kept there. */
        fun of(e: LibraryEntry, own: List<LibraryEntry>, stremio: Boolean): HistoryPlace? {
            if (own.none { it.id == e.id }) return null
            if (!stremio) return harbor
            return if (listOf("kitsu:", "mal:", "anilist:", "anidb:").none { e.id.startsWith(it) }) HistoryPlace.stremio else null
        }
    }
}
