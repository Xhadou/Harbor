package app.harbor.phone.base

import app.harbor.core.browse.KeyStore
import app.harbor.core.library.LocalStore
import app.harbor.core.library.PeopleStore
import app.harbor.tv.keptFor
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * What stays on this phone and isn't in the account: Home as it last was, collections, pinned catalogues. One file
 * for each key, as a Home is too much for the preferences, which are read whole at the start.
 */
class PhoneStore(private val folder: File) : KeyStore {
    private class Held(val made: Lazy<String?>) {
        val text: String? get() = made.value
    }

    private val held = ConcurrentHashMap<String, Held>()

    private fun file(key: String) = File(folder, name(key) + ".txt")

    override fun string(key: String): String? =
        held.getOrPut(key) { Held(lazyOf(file(key).takeIf { it.isFile }?.let { f -> runCatching { f.readText() }.getOrNull() })) }.text

    /** What was only remembered is gone from the folder: it is written again as it comes. */
    private fun follow() { if (seen != cleared) { seen = cleared; held.keys.removeAll(::isCopy) } }
    @Volatile private var seen = cleared

    override fun set(key: String, value: String?) {
        follow()
        val had = held[key]
        // Comparing must not make the drawing thread put together a text still waiting for the writer.
        if (value != null && had != null && had.made.isInitialized() && had.text == value) return
        val next = Held(lazyOf(value))
        held[key] = next
        write(key, next)
    }

    override fun setLater(key: String, value: () -> String) {
        follow()
        val next = Held(lazy<String?>(value))
        held[key] = next
        write(key, next)
    }

    /** One thread writes, in the order asked, and a file is put in place whole. */
    private fun write(key: String, next: Held) {
        writer.execute {
            // Only the last of several is written.
            if (held[key] !== next) return@execute
            runCatching {
                val value = next.text
                val f = file(key)
                if (value == null) { f.delete(); return@runCatching }
                folder.mkdirs()
                val new = File(folder, f.name + ".new")
                new.writeText(value)
                check(new.renameTo(f))
            }
        }
    }

    val local = object : LocalStore {
        override fun string(key: String): String? = this@PhoneStore.string(key)
        override fun set(value: String, key: String) = this@PhoneStore.set(key, value)
        override fun remove(key: String) = this@PhoneStore.set(key, null)
    }

    val people = object : PeopleStore {
        override fun string(key: String): String? = this@PhoneStore.string("people.$key")
        override fun set(value: String, key: String) = this@PhoneStore.set("people.$key", value)
    }

    companion object {
        private val writer = Executors.newSingleThreadExecutor { r -> Thread(r, "kept").apply { isDaemon = true } }

        /** Letters and numbers as they are, anything else by its code: no key leads out of the folder. */
        private fun name(key: String) = key.map { c -> if (c in 'a'..'z' || c in '0'..'9' || c == '.' || c == '-') "$c" else "_%04x".format(c.code) }.joinToString("")

        /** Copies of what services said, had again for the asking; all else a person made here. */
        private val COPIES = listOf("home.", "people.", "tvdb.", "awards.", "ids.known", "portraits")
        private fun isCopy(key: String) = COPIES.any(key::startsWith)
        @Volatile private var cleared = 0

        fun copies(folder: File): List<File> = folder.listFiles().orEmpty().filter { isCopy(it.name) }

        /** Removes them after whatever was still being written; true where all are gone. */
        fun clearCopies(folders: List<File>): Boolean = writer.submit<Boolean> { folders.flatMap(::copies).map { it.delete() }.all { it }.also { cleared++ } }.get()

        /** Removes what a folder keeps for these profiles, after whatever was still being written. */
        fun forget(folder: File, profiles: Set<String>) {
            val names = profiles.mapTo(HashSet(), ::name)
            writer.execute { folder.listFiles()?.filter { keptFor(it.name.removeSuffix(".new").removeSuffix(".txt").replace(name("/"), "/"), names) }?.forEach { it.delete() } }
        }
    }
}
