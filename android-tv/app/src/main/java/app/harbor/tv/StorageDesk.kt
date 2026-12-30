package app.harbor.tv

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import coil.imageLoader
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What of the TV's room can be told apart. Settings are always kept. */
internal enum class StoragePart {
    Pictures, Lists, Temporary, Settings;

    companion object { val caches = setOf(Pictures, Lists, Temporary) }
}

internal data class StorageSizes(val of: Map<StoragePart, Long>, val free: Long) {
    val total get() = of.values.sum()
}

/**
 * Harbor's folders by what is in them. [copies] are the pages of the addons directory, kept among
 * the settings' files. Sign-ins, the vault, progress and the usage count are all settings.
 */
internal class StorageFolders(private val data: File, private val cache: File, private val copies: SharedPreferences) {
    /** [updating]: an update is on its way, and is neither told nor cleared; one that is over left its file behind. */
    private fun temporary(updating: Boolean) = cache.listFiles().orEmpty().filter { it.name != PICTURES && !(updating && it.name == "updates") }

    fun size(part: StoragePart, updating: Boolean): Long = when (part) {
        // Without the picture cache's own list of what it has.
        StoragePart.Pictures -> bytes(File(cache, PICTURES)) { !it.name.startsWith("journal") }
        StoragePart.Lists -> DirectoryCopies.size(copies)
        StoragePart.Temporary -> temporary(updating).sumOf { bytes(it) }
        StoragePart.Settings -> (data.listFiles().orEmpty().filter { it != cache && it.name != "code_cache" && it.name != "lib" }.sumOf { bytes(it) } - DirectoryCopies.size(copies)).coerceAtLeast(0)
    }

    /** False where something is left. The pictures are their cache's to clear, and settings nobody's. */
    fun clear(part: StoragePart, updating: Boolean): Boolean = when (part) {
        StoragePart.Lists -> DirectoryCopies.clear(copies)
        StoragePart.Temporary -> temporary(updating).map { it.deleteRecursively() }.all { it }
        else -> false
    }

    /** What is only linked to, as the app's own libraries are, takes no room here. */
    private fun bytes(f: File, counts: (File) -> Boolean = { true }): Long =
        f.walkTopDown().onEnter { !Files.isSymbolicLink(it.toPath()) }.filter { !Files.isSymbolicLink(it.toPath()) && it.isFile && counts(it) }.sumOf { it.length() }

    /** Where Coil keeps them. */
    private companion object { const val PICTURES = "image_cache" }
}

/** Makes room on this TV. Used on the main thread. */
internal class StorageDesk(private val context: Context) {
    private val folders by lazy { StorageFolders(context.dataDir, context.cacheDir, context.getSharedPreferences("addon-directory", Context.MODE_PRIVATE)) }
    // Its own: leaving the page must not stop it half way.
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** Null until it was looked at. */
    var sizes by mutableStateOf<StorageSizes?>(null)
        private set
    var clearing by mutableStateOf(false)
        private set
    val free: Long get() = context.filesDir.usableSpace

    suspend fun measure(updating: Boolean) {
        sizes = withContext(Dispatchers.IO) { StorageSizes(StoragePart.entries.associateWith { folders.size(it, updating) }, free) }
    }

    @OptIn(coil.annotation.ExperimentalCoilApi::class)
    fun clear(which: Set<StoragePart>, updating: Boolean, done: (Boolean) -> Unit) {
        if (clearing) return
        clearing = true
        scope.launch {
            val pictures = StoragePart.Pictures in which
            val ok = withContext(Dispatchers.IO) {
                (which - StoragePart.Pictures).map { runCatching { folders.clear(it, updating) }.getOrDefault(false) }.all { it } and
                    (!pictures || runCatching { context.imageLoader.diskCache?.clear() }.isSuccess)
            }
            if (pictures) context.imageLoader.memoryCache?.clear()
            measure(updating)
            clearing = false
            done(ok)
        }
    }
}
