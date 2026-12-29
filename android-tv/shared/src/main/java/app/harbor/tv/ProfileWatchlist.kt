package app.harbor.tv

/** What is asked of a Stremio account's library. */
internal interface CloudLibrary {
    suspend fun read(key: String): List<LibItem>
    suspend fun set(key: String, id: String, type: String, name: String, poster: String?, on: Boolean)
}

internal object StremioLibrary : CloudLibrary {
    override suspend fun read(key: String) = Stremio.library(key)
    override suspend fun set(key: String, id: String, type: String, name: String, poster: String?, on: Boolean) = Stremio.setInLibrary(key, id, type, name, poster, on)
}

/**
 * The saved titles of any profile of the household, for copying them to another: kept by Harbor, or in
 * the Stremio login it uses. Profiles sharing one have records of whose each title is
 * (profile-library.ts), as [AppModel.setLibrary] writes them for the profile that is on.
 */
internal class ProfileWatchlist(
    private val vault: Vault,
    profiles: List<TvProfile>,
    profile: TvProfile,
    /** Whether profiles sharing a login have a library each. */
    separate: Boolean,
    private val point: (String) -> Double?,
    private val cloud: CloudLibrary = StremioLibrary,
) : Watchlist {
    private val me = profile.syncId
    private val holder = loginHolder(profiles, me)
    private val group = profiles.filter { loginHolder(profiles, it.syncId) == holder }.map { it.syncId }
    private val shared = separate && group.size > 1
    private var library: List<LibItem>? = null

    private suspend fun library(key: String) = library ?: cloud.read(key).also { library = it }

    private fun open() { if (vault.status() == VaultStatus.Locked) throw IllegalStateException("locked") }

    private fun owns(id: String): Boolean {
        if (!shared) return true
        val others = group.filter { it != me }
        return vault.owners(me)[id]?.on ?: if (others.any { vault.owners(it)[id]?.on == true }) false else me == holder
    }

    override suspend fun saved(): List<SavedTitle> {
        open()
        val key = vault.stremioKey(holder) ?: return vault.titles(me).map { SavedTitle(meta(it.item), it.forms) }
        return library(key).filter { !it.removed && !it.temp && owns(it._id) }.map { SavedTitle(meta(it), listOf(it._id)) }
    }

    private fun meta(i: LibItem) = Meta(id = i._id, type = i.type, name = i.name, poster = i.poster)

    override suspend fun set(m: Meta, on: Boolean) {
        open()
        val forms = listOfNotNull(m.id, m.imdb_id).distinct()
        val key = vault.stremioKey(holder)
        if (key == null) {
            check(vault.recordTitle(me, m, forms, on)) { "not sealed" }
            return
        }
        val stored = library(key).filter { it._id in forms }
        var keepCloud = false
        if (shared) {
            val t = System.currentTimeMillis()
            val records = group.associateWith { vault.owners(it) }
            fun record(id: String) = forms.firstNotNullOfOrNull { records[id]?.get(it) }?.on
            suspend fun put(id: String, own: Boolean, at: Long) = check(vault.recordOwnership(id, forms, own, at)) { "not sealed" }
            val inCloud = stored.any { !it.removed }
            // An untagged title in the cloud is the login holder's, and one it didn't hold is not: said first,
            // so that adding it here takes nothing from the holder and gives it nothing.
            if (on && holder != me && record(holder) == null) {
                if (!inCloud) put(holder, false, t - 1)
                else if (group.none { it != holder && record(it) == true }) put(holder, true, t - 1)
            }
            keepCloud = !on && group.filter { it != me }.any { other ->
                record(other) ?: (other == holder && group.none { it != other && it != me && record(it) == true })
            }
            // Taken off part-way through, an "off" record would hide it from Continue Watching too.
            if (on || keepCloud || stored.none { it.inProgress(point(it._id)) }) put(me, on, t)
        }
        if (keepCloud) return
        val under = stored.filter { !it.removed }.map { it._id }
        val id = forms.firstOrNull { it.startsWith("tt") } ?: m.id
        for (target in if (on) listOf(under.firstOrNull() ?: id) else under.ifEmpty { listOf(id) }) cloud.set(key, target, m.type, m.name, m.poster, on)
    }

    override suspend fun add(all: List<Meta>) {
        val there = saved().flatMap { it.ids }.toSet()
        var first: Exception? = null
        for (m in all) {
            if (m.id in there || m.imdb_id in there) continue
            try {
                set(m, true)
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                // One that can't be saved doesn't stop the rest.
                first = first ?: e
            }
        }
        first?.let { throw it }
    }
}
