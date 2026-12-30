package app.harbor.phone.pages.search

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.library.LocalStore
import app.harbor.tv.Meta
import java.io.File
import java.security.MessageDigest
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json

/**
 * The tiles' pictures: a title of each kind, no title twice, in the tile's two colours. Made once and kept as files, and
 * the same from then on: a page is known by its pictures. They are kept by what may be seen ([rules]), not by whom.
 * [find] gives a kind's titles, the best known first. [art] is null where a title has no picture that will do, and
 * throws where that couldn't be asked; so does [image] where the picture didn't come.
 */
class KindPictures(
    val rules: String,
    private val store: LocalStore,
    private val folder: File,
    private val find: suspend (SearchKind) -> List<Meta>,
    private val art: suspend (Meta) -> Art?,
    private val image: suspend (String) -> Pixels?,
    private val write: (Pixels, File) -> Boolean = ::writeJpeg,
) {
    @Serializable
    data class Chosen(val title: String, val file: String)

    /** A picture without lettering, and whether it stands and so is shown whole. */
    data class Art(val url: String, val whole: Boolean)

    private val key = "kinds." + hash(rules, 8)

    /** By the tile's id. */
    var chosen by mutableStateOf(read().filterValues { File(folder, it.file).exists() })
        private set

    /** Asked already, and nothing came of it. */
    private val without = HashSet<String>()
    private val running = Mutex()

    private fun read(): Map<String, Chosen> =
        store.string(key)?.let { runCatching { Json.decodeFromString(serializer, it) }.getOrNull() }.orEmpty()

    /** Where a tile's picture is; null until there is one. */
    fun file(k: SearchKind): File? = chosen[k.id]?.takeIf { it.file.endsWith(look(k)) }?.let { File(folder, it.file) }

    /** Finds what is missing, in the tiles' order, so that who has first choice of a title doesn't change. */
    suspend fun fill(kinds: List<SearchKind>) = running.withLock {
        // Settings may have cleared them.
        chosen = chosen.filterValues { File(folder, it.file).exists() }
        for (some in kinds.filter { file(it) == null && it.id !in without }.chunked(6)) {
            // Asked for side by side, chosen one after the other.
            coroutineScope {
                val lists = some.map { k -> async { attempt { find(k) } } }
                for ((k, list) in some.zip(lists)) list.await()?.let { choose(k, it) }
            }
        }
    }

    private suspend fun <T> attempt(ask: suspend () -> T): T? = try { ask() } catch (e: CancellationException) { throw e } catch (e: Exception) { null }

    private suspend fun choose(k: SearchKind, titles: List<Meta>) {
        val had = chosen[k.id]?.title
        val taken = chosen.values.map { it.title }.toSet() - setOfNotNull(had)
        val free = titles.filter { name(it) !in taken }.take(TRIES)
        val lying = ArrayList<Art>()
        val names = ArrayList<String>()
        try {
            // One that stands is shown as it was composed; a lying one has to be cut, and is taken where there is no other.
            for (t in free.filter { name(it) == had } + free.filter { name(it) != had }) {
                val a = art(t) ?: continue
                if (!a.whole) { lying += a; names += name(t) } else if (take(k, name(t), a)) return
            }
            for ((i, a) in lying.withIndex()) if (take(k, names[i], a)) return
            without += k.id
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // The best one couldn't be asked for: no lesser one is kept in its place, and the page asks again.
        }
    }

    private suspend fun take(k: SearchKind, title: String, a: Art): Boolean {
        val mark = hash(a.url, 4)
        // Two films of a series can share one.
        if (chosen.any { it.key != k.id && "-$mark-" in it.value.file }) return false
        val p = image(a.url) ?: return false
        val file = "${k.id}-$mark-${look(k)}"
        val made = withContext(Dispatchers.Default) { Duotone.make(p, k.tones.deep, k.tones.light)?.let { write(it, File(folder, file)) } ?: false }
        if (!made) return false
        chosen = chosen + (k.id to Chosen(title, file))
        store.set(Json.encodeToString(serializer, chosen), key)
        return true
    }

    companion object {
        /** So many of a kind are looked at for one that will do. */
        const val TRIES = 8
        private val serializer = MapSerializer(String.serializer(), Chosen.serializer())

        /** The same film goes by TMDB's number in one list and by IMDb's in another; its name is the same in both. */
        private fun name(t: Meta) = t.name.lowercase()

        /** Other colours, or another way of laying them on, make another picture. */
        private fun look(k: SearchKind) = k.tones.deep.toString(16) + k.tones.light.toString(16) + "-1.jpg"

        private fun hash(s: String, bytes: Int) = MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).take(bytes).joinToString("") { "%02x".format(java.util.Locale.ROOT, it) }

        /** For [image]: the file of a picture read into its points. */
        fun pixels(bytes: ByteArray): Pixels? = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.let { b ->
            Pixels(IntArray(b.width * b.height).also { b.getPixels(it, 0, b.width, 0, 0, b.width, b.height) }, b.width, b.height)
        }

        private fun writeJpeg(p: Pixels, to: File): Boolean = runCatching {
            to.parentFile?.mkdirs()
            val part = File(to.path + ".part")
            part.outputStream().use { Bitmap.createBitmap(p.argb, p.width, p.height, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.JPEG, 86, it) }
            part.renameTo(to)
        }.getOrDefault(false)
    }
}
