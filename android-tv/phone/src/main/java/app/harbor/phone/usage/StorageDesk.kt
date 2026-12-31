package app.harbor.phone.usage

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.downloads.DownloadBatch
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.usage.DeleteWatched
import app.harbor.core.usage.SavedFilm
import app.harbor.core.usage.StorageRules
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.PhoneStore
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.pages.title.quietly
import app.harbor.tv.Meta
import app.harbor.tv.Net
import coil.imageLoader
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** What of the phone's room can be told apart. Settings are always kept. */
enum class StoragePart { downloads, pictures, lists, temporary, settings }

/** What lies in the folders, apart from the profile's own downloads. [others]: what other profiles saved, and files nothing is known of. */
data class StorageSizes(val of: Map<StoragePart, Long>, val others: Long, val free: Long)

/** The downloads as the storage rules see them. */
fun savedFilms(all: List<DownloadItem>): List<SavedFilm> =
    all.filter { it.status == DownloadItem.Status.done }.map { SavedFilm(it.id, it.titleId, it.name, it.bytes, it.owner, it.watchedAt) }

/** One whole file or folder. What is only linked to, as the system's fonts are, takes no room here. */
private fun bytes(f: File): Long = f.walkTopDown().onEnter { !Files.isSymbolicLink(it.toPath()) }.filter { !Files.isSymbolicLink(it.toPath()) && it.isFile }.sumOf { it.length() }

/** Harbor's folders by what is in them. An update on its way is neither told nor cleared. */
class StorageFolders(private val data: File, private val files: File, private val cache: File) {
    constructor(context: Context) : this(context.dataDir, context.filesDir, context.cacheDir)

    private val keeps = listOf("kept", "titles").map { File(files, it) }
    private val anime = File(files, "anime")

    fun of(part: StoragePart): List<File> = when (part) {
        StoragePart.downloads -> listOf(File(files, "downloads"))
        StoragePart.pictures -> PICTURES.map { File(cache, it) }
        StoragePart.lists -> keeps.flatMap(PhoneStore::copies) + anime
        StoragePart.temporary -> cache.listFiles().orEmpty().filter { it.name !in PICTURES && it.name != "updates" }
        StoragePart.settings -> data.listFiles().orEmpty().filter { it != cache && it != files && it.name != "code_cache" && it.name != "lib" } +
            files.listFiles().orEmpty().filter { it.name != "downloads" && it != anime }
    }

    fun size(part: StoragePart): Long = of(part).sumOf(::bytes) - if (part == StoragePart.settings) keeps.flatMap(PhoneStore::copies).sumOf(::bytes) else 0

    fun clear(part: StoragePart): Boolean = when (part) {
        StoragePart.lists -> PhoneStore.clearCopies(keeps) && (!anime.exists() || anime.deleteRecursively())
        StoragePart.pictures, StoragePart.temporary -> of(part).map { !it.exists() || it.deleteRecursively() }.all { it }
        else -> false
    }

    private companion object { val PICTURES = listOf("pictures", "film-pictures", "kind-pictures") }
}

/** Makes room on this phone: by hand, and by itself where the profile wants that. Used on the main thread. */
class StorageDesk(private val parts: PhoneParts) {
    private val context get() = parts.context
    private val prefs = context.getSharedPreferences("device", Context.MODE_PRIVATE)
    private val folders by lazy { StorageFolders(context) }
    private val downloads by lazy { PhoneDownloads.get(context) }
    private val center: DownloadCenter get() = downloads.center

    /** Null until it was looked at. */
    var sizes by mutableStateOf<StorageSizes?>(null)
        private set

    suspend fun measure() {
        val all = center.all.value; val me = downloads.owner
        sizes = withContext(Dispatchers.IO) {
            StorageSizes(
                StoragePart.entries.filter { it != StoragePart.downloads }.associateWith(folders::size),
                all.filter { it.owner != me }.sumOf { it.here } + downloads.place.left(all).sumOf { it.bytes }, context.filesDir.usableSpace,
            )
        }
    }

    /** All but the downloads, which are deleted one by one. False where something is left. */
    suspend fun clear(which: Set<StoragePart>): Boolean {
        val ok = withContext(Dispatchers.IO) {
            if (StoragePart.pictures in which) context.imageLoader.diskCache?.clear()
            // Kept web answers are temporary files; their cache forgets them itself.
            if (StoragePart.temporary in which) runCatching { Net.client.cache?.evictAll() }
            which.map(folders::clear).all { it }
        }
        if (StoragePart.pictures in which) context.imageLoader.memoryCache?.clear()
        measure()
        return ok
    }

    suspend fun delete(ids: List<String>): DownloadBatch = center.each(ids, DownloadCenter.Act.delete)

    // What was watched

    /** The profile's own rule for this phone: another one's downloads never go by it. */
    fun rule(profile: String): DeleteWatched = prefs.getString("$RULE.$profile", null).let { said -> DeleteWatched.entries.firstOrNull { it.name == said } } ?: DeleteWatched.never
    fun rule(profile: String, to: DeleteWatched) = prefs.edit().putString("$RULE.$profile", to.name).apply()
    fun forget(profiles: Set<String>) = prefs.edit().apply { profiles.forEach { remove("$RULE.$it") } }.apply()

    private val playing: Set<String> get() = center.items().filter { it.path == downloads.playing }.mapTo(HashSet()) { it.id }

    /** What goes at once if this is the rule from now on: all that was watched before there was one, or what a shorter wait is over for. */
    fun goesNow(profile: String, to: DeleteWatched): List<DownloadItem> {
        val asked = if (rule(profile) == DeleteWatched.never && to != DeleteWatched.never) DeleteWatched.now else to
        val due = StorageRules.due(savedFilms(center.items()), asked, profile, System.currentTimeMillis(), playing).toSet()
        return center.items().filter { it.id in due }
    }

    /** Notes what the profile that is on has watched, and deletes what its rule says. */
    suspend fun sweep() {
        val me = downloads.owner ?: return
        note()
        if (downloads.owner != me) return
        val due = StorageRules.due(savedFilms(center.items()), rule(me), me, System.currentTimeMillis(), playing)
        if (due.isNotEmpty()) delete(due)
    }

    /** Whether each saved film was watched, by the profile's own marks. */
    suspend fun note() {
        val mine = parts.mine ?: return
        val me = mine.profile.syncId
        if (downloads.owner != me) return
        for ((title, films) in center.items().filter { it.status == DownloadItem.Status.done }.groupBy { it.titleId }) {
            val first = films[0]
            val asked = Meta(id = title, type = first.type, name = first.name)
            val seen: (DownloadItem) -> Boolean?
            if (first.type == "movie") {
                val watched = parts.app.watchedOf(asked).second
                seen = { watched }
            } else {
                // The account's marks stand by the place in the whole list of episodes: without that they would mean others.
                val whole = quietly { mine.sources.meta(asked) }?.takeIf { it.videos.isNotEmpty() }
                if (parts.mine !== mine) return
                if (whole != null) {
                    val keys = parts.app.watchedOf(whole.copy(id = title, type = first.type)).first
                    seen = { "${it.season}:${it.episode}" in keys }
                } else {
                    val marks = parts.app.vault.watchedMarks(me).episodes
                    seen = { if ("$title|${it.season}|${it.episode}" in marks) true else null }
                }
            }
            center.watched(films.filter { it.watchedAt == null && seen(it) == true }.mapTo(HashSet()) { it.id }, System.currentTimeMillis())
            center.watched(films.filter { it.watchedAt != null && seen(it) == false }.mapTo(HashSet()) { it.id }, null)
        }
    }

    private companion object { const val RULE = "storage.deleteWatched" }
}
