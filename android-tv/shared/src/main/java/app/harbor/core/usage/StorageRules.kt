package app.harbor.core.usage

/** When a download goes by itself after it was watched. Kept for this device, as the downloads are. */
enum class DeleteWatched {
    never, now, day, week;

    internal val wait: Long get() = when (this) { day -> 86_400_000; week -> 604_800_000; else -> 0 }
}

/** A finished download, as far as making room asks. */
data class SavedFilm(
    val id: String,
    val title: String,
    val name: String,
    val bytes: Long,
    /** The profile that saved it; null for one from before that was written down. */
    val savedBy: String? = null,
    /** When this profile was first seen to have watched it, in milliseconds; null while it hasn't. */
    val watchedAt: Long? = null,
)

/** The downloads of one film or show. */
data class SavedTitle(val id: String, val name: String, val bytes: Long, val count: Int, val watched: Int, val items: List<String>)

object StorageRules {
    /** The biggest first. */
    fun titles(all: List<SavedFilm>): List<SavedTitle> = all.groupBy { it.title }.map { (id, films) ->
        SavedTitle(id, films[0].name, films.sumOf { it.bytes }, films.size, films.count { it.watchedAt != null }, films.map { it.id })
    }.sortedWith(compareByDescending<SavedTitle> { it.bytes }.thenBy { it.id })

    /** What goes by itself now. Never one that plays, and never one that somebody else saved or that nobody is known to have saved. */
    fun due(all: List<SavedFilm>, rule: DeleteWatched, profile: String, now: Long, playing: Set<String>): List<String> {
        if (rule == DeleteWatched.never) return emptyList()
        return all.filter { f ->
            val at = f.watchedAt
            f.savedBy == profile && f.id !in playing && at != null && now - at >= rule.wait
        }.map { it.id }
    }

    /** Whether a download that starts by itself still fits under the viewer's limit for all of them. */
    fun fits(bytes: Long, used: Long, limitGigabytes: Int?): Boolean {
        if (limitGigabytes == null || limitGigabytes <= 0) return true
        return used + maxOf(0, bytes) <= limitGigabytes * 1_000_000_000L
    }
}
