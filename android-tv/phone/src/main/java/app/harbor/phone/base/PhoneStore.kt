package app.harbor.phone.base

import app.harbor.core.browse.KeyStore
import app.harbor.core.library.LocalStore
import app.harbor.core.library.PeopleStore
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * What stays on this phone and isn't in the account: Home as it last was, collections, pinned catalogues. One file
 * for each key, as a Home is too much for the preferences, which are read whole at the start.
 */
class PhoneStore(private val folder: File) : KeyStore {
    private class Held(val text: String?)

    private val held = ConcurrentHashMap<String, Held>()

    /** Letters and numbers as they are, anything else by its code: no key leads out of the folder. */
    private fun file(key: String) = File(folder, key.map { c -> if (c in 'a'..'z' || c in '0'..'9' || c == '.' || c == '-') "$c" else "_%04x".format(c.code) }.joinToString("") + ".txt")

    override fun string(key: String): String? =
        held.getOrPut(key) { Held(file(key).takeIf { it.isFile }?.let { f -> runCatching { f.readText() }.getOrNull() }) }.text

    override fun set(key: String, value: String?) {
        if (held.put(key, Held(value))?.text == value && value != null) return
        writer.execute {
            // Only the last of several is written.
            if (held[key]?.text != value) return@execute
            runCatching {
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

    private companion object { val writer = Executors.newSingleThreadExecutor { r -> Thread(r, "kept").apply { isDaemon = true } } }
}
