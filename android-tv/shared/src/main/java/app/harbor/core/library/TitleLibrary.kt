package app.harbor.core.library

import app.harbor.tv.LibItem
import app.harbor.tv.Meta
import app.harbor.tv.isoMs
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.json.JsonObject

/** A profile's library as last read. */
data class ProfileLibrary(
    /** What the profile saved, newest first. */
    val saved: List<LibraryEntry> = emptyList(),
    /** What it watched or began, last watched first. */
    val history: List<LibraryEntry> = emptyList(),
) {
    fun contains(ids: List<String>): Boolean = saved.any { e -> e.ids.any { it in ids } }
    fun contains(m: Meta): Boolean = contains(listOfNotNull(m.id, m.imdb_id))

    companion object {
        /** The shows this profile is part-way through, for the Shows page: sixteen at most, anime left to its own page. */
        fun continueShows(continuing: List<LibItem>): List<LibItem> =
            continuing.filter { it.type == "series" && !ownAnimeId(it._id) }.sortedByDescending { it.mtimeMs }.take(16)
    }
}

/** An anime addon's own number: Stremio's account has no history of it. */
fun ownAnimeId(id: String) = listOf("kitsu:", "mal:", "anilist:", "anidb:").any { id.startsWith(it) }

/** The change isn't in the account: this device can't write there now. */
class LibraryLocked : IllegalStateException("library locked")

/** A title the vault holds for a profile without a Stremio login. `forms` are all its ids. */
data class KeptTitle(val item: LibItem, val forms: List<String>)

/** The episodes and films marked by hand, of which only the films are asked here. */
data class LibraryMarks(val movies: Set<String> = emptySet())

/** What the Library needs of the profile's account, vault and login. */
interface LibraryAccount {
    /** The login's key; null without one. */
    suspend fun stremioKey(): String?
    /** Sharing a login: the household's rules, with each one's records read. Null otherwise. */
    suspend fun share(): LibraryShare?
    /** cw-profile.ts `cwIsPrivate`: what the profile watched is its own record, not the shared cloud's. */
    fun watchesApart(): Boolean
    suspend fun privatePlaces(): List<LibItem>
    suspend fun watchedMarks(): LibraryMarks
    suspend fun titles(): List<KeptTitle>
    suspend fun recordTitle(meta: Meta, forms: List<String>, on: Boolean): Boolean
    suspend fun recordOwnership(profile: String, ids: List<String>, on: Boolean, t: Long): Boolean

    suspend fun library(key: String): List<LibItem>
    suspend fun setInLibrary(key: String, id: String, type: String, name: String, poster: String?, on: Boolean)
}

/**
 * The Library page of a profile, wherever its library lives: its own Stremio login, one it
 * shares, or the account's vault without one.
 */
class TitleLibrary(
    private val account: LibraryAccount,
    /** Read at each load, so that a change made in Settings counts at once. */
    private val settings: () -> JsonObject?,
    private val isKid: Boolean = false,
    private val allowed: suspend (id: String, type: String) -> Boolean = { _, _ -> true },
    /** The watched point the profile chose for a title, if it did. */
    private val point: (String) -> Double? = { null },
    private val now: () -> Long = System::currentTimeMillis,
) {
    private var cloud: List<LibItem> = emptyList()

    /** Reads it again. Throws when Stremio can't be reached. `read`: the login's library, where it was just read. */
    suspend fun load(read: List<LibItem>? = null): ProfileLibrary {
        val key = account.stremioKey()
        if (key == null) {
            cloud = emptyList()
            return library(null)
        }
        val list = read ?: account.library(key)
        cloud = list
        return library(list)
    }

    /** `cloud`: the login's titles, null without one. */
    private suspend fun library(cloud: List<LibItem>?): ProfileLibrary {
        val apart = cloud == null || account.watchesApart()
        val own = if (apart) account.privatePlaces() else emptyList()
        val marks = if (apart) account.watchedMarks() else LibraryMarks()
        fun mine(ids: List<String>) = own.firstOrNull { it._id in ids }
        fun seen(ids: List<String>, place: LibItem?): Boolean = ids.any { it in marks.movies } ||
            (place?.state?.let { it.duration > 0 && it.timeOffset.toDouble() / it.duration >= (point(ids[0]) ?: 0.9) } ?: false)

        var saved = if (cloud != null) {
            val share = account.share()
            val bookmarked = settings()?.get("libraryBookmarkedOnly").jBool() ?: true
            cloud.filter { !it.removed && !(bookmarked && it.temp) && share?.owns(listOf(it._id)) != false }.map { i ->
                if (!apart) LibraryEntry(i, date = date(i._mtime), point = point(i._id)) else {
                    // On a login it shares, the cloud's place in a title is somebody else's.
                    val place = mine(listOf(i._id))
                    LibraryEntry(i.copy(state = place?.state), date = date(i._mtime), watched = seen(listOf(i._id), place), point = point(i._id))
                }
            }
        } else {
            account.titles().map { t ->
                val place = mine(t.forms)
                val item = t.item.copy(state = place?.state)
                LibraryEntry(item, ids = t.forms, date = date(item._mtime), watched = seen(t.forms, place), point = point(item._id))
            }
        }
        saved = saved.sortedByDescending { it.date ?: 0L }

        val watched = if (apart) own else cloud.orEmpty().filter { i ->
            val s = i.state
            (!i.removed || i.temp) && s != null && (s.flaggedWatched > 0 || s.timesWatched > 0 || s.timeOffset > 0)
        }
        var history = watched.map { i ->
            LibraryEntry(i, date = date(i.state?.lastWatched ?: i._mtime), watched = if (apart) seen(listOf(i._id), i) else null, point = point(i._id))
        }.sortedByDescending { it.date ?: 0L }

        if (isKid) {
            saved = fit(saved)
            history = fit(history)
        }
        return ProfileLibrary(saved, history)
    }

    /** Those a child may see, a few asked about at a time. */
    private suspend fun fit(entries: List<LibraryEntry>): List<LibraryEntry> = coroutineScope {
        val turns = Semaphore(6)
        entries.map { async { turns.withPermit { allowed(it.id, it.item.type) } } }.awaitAll().let { may -> entries.filterIndexed { i, _ -> may[i] } }
    }

    private fun date(iso: String): Long? = isoInstant(iso) ?: isoMs(iso).takeIf { it > 0 }

    /**
     * Puts a title in the library or takes it out. On a shared login the profile's record says whose
     * it is, and the cloud's copy stays while another profile has it. Throws when it didn't happen.
     */
    suspend fun set(m: Meta, on: Boolean): ProfileLibrary {
        val ids = listOfNotNull(m.id, m.imdb_id).distinct()
        val key = account.stremioKey()
        if (key == null) {
            if (!account.recordTitle(m, ids, on)) throw LibraryLocked()
            return library(null)
        }
        var keep = false
        val share = account.share()
        if (share != null) {
            if (cloud.isEmpty()) cloud = account.library(key)
            val stored = cloud.filter { it._id in ids }
            keep = !on && share.heldByOthers(ids)
            // Taken out part-way through, it stays in Continue Watching (removed + temp); a record
            // of "off" would hide it there too, so it is written only where the cloud's copy stays.
            val watching = stored.any { it.inProgress(point(it._id)) }
            if (on || keep || !watching) {
                for (w in share.writes(ids, on = on, inCloud = stored.any { !it.removed }, t = now())) {
                    if (!account.recordOwnership(w.profile, ids, w.on, w.t)) throw LibraryLocked()
                }
            }
        }
        if (!keep) {
            // Taken out under whichever of its ids the cloud has it.
            val under = cloud.filter { it._id in ids && !it.removed }.map { it._id }
            val imdb = ids.firstOrNull { it.startsWith("tt") } ?: m.id
            val targets = if (on) listOf(under.firstOrNull() ?: imdb) else under.ifEmpty { listOf(imdb) }
            for (id in targets) account.setInLibrary(key, id, m.type, m.name, m.poster, on)
        }
        return load()
    }

    /** Puts many in, leaving alone what is there already; how many went in. */
    suspend fun add(all: List<Meta>, step: suspend (done: Int, of: Int) -> Unit = { _, _ -> }): Int {
        val have = load()
        val new = all.filterNot { have.contains(it) }
        if (new.isEmpty()) return 0
        var added = 0
        var first: Exception? = null
        for ((i, m) in new.withIndex()) {
            try {
                set(m, true)
                added++
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                // One that can't be saved doesn't stop the rest.
                first = first ?: e
            }
            step(i + 1, new.size)
        }
        if (added == 0) first?.let { throw it }
        return added
    }
}
