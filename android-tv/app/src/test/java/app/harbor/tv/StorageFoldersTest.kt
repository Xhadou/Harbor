package app.harbor.tv

import android.content.SharedPreferences
import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What is told as which part, what goes, and what never does. */
class StorageFoldersTest {
    @get:Rule val tmp = TemporaryFolder()
    private val data get() = tmp.root
    private val pages = Kept(mutableMapOf("/api/addons" to "x".repeat(500), "stars" to "[]"))
    private val folders by lazy { StorageFolders(data, File(data, "cache"), pages) }

    private fun put(path: String, bytes: Int) = File(data, path).apply { parentFile!!.mkdirs(); writeBytes(ByteArray(bytes)) }

    @Before fun fill() {
        put("cache/image_cache/a.0", 3_000); put("cache/image_cache/a.1", 40_000); put("cache/image_cache/journal", 700)
        put("cache/left.tmp", 200); put("cache/old/deep/more.tmp", 100)
        put("cache/updates/harbor-tv-0.13.0.apk", 9_000)
        put("code_cache/x", 77_777); put("lib/y", 88_888)
        put("shared_prefs/harbor.xml", 5_000); put("shared_prefs/addon-directory.xml", 600)
        put("files/usage.json", 400); put("files/profile-pictures/me.webp", 6_000)
        // As the system links its own files into an app's folder: they take no room here.
        val outside = Files.createTempFile("outside", null).toFile().apply { writeBytes(ByteArray(50_000)); deleteOnExit() }
        Files.createSymbolicLink(File(data, "files/font").toPath(), outside.toPath())
    }

    @Test fun everythingIsToldOnce() {
        val copies = DirectoryCopies.size(pages)
        assertEquals(43_000L, folders.size(StoragePart.Pictures, updating = false))
        assertEquals(copies, folders.size(StoragePart.Lists, updating = false))
        assertEquals(9_300L, folders.size(StoragePart.Temporary, updating = false))
        assertEquals(5_000L + 600 + 400 + 6_000 - copies, folders.size(StoragePart.Settings, updating = false))
    }

    @Test fun onlyCopiesEverGo() {
        val kept = listOf("shared_prefs/harbor.xml", "shared_prefs/addon-directory.xml", "files/usage.json", "files/profile-pictures/me.webp", "cache/image_cache/a.0")
        assertTrue(folders.clear(StoragePart.Lists, updating = false))
        assertTrue(folders.clear(StoragePart.Temporary, updating = false))
        assertFalse("settings are nobody's to clear", folders.clear(StoragePart.Settings, updating = false))
        kept.forEach { assertTrue(it, File(data, it).exists()) }
        assertEquals(setOf("stars"), pages.held.keys)
        assertEquals(listOf("image_cache"), File(data, "cache").list()!!.toList())
        assertEquals(0L, folders.size(StoragePart.Temporary, updating = false))
    }

    @Test fun anUpdateOnItsWayIsLeftAlone() {
        assertEquals(300L, folders.size(StoragePart.Temporary, updating = true))
        assertTrue(folders.clear(StoragePart.Temporary, updating = true))
        assertTrue(File(data, "cache/updates/harbor-tv-0.13.0.apk").exists())
    }

    @Test fun aNewTvHasNothing() {
        val empty = StorageFolders(File(data, "none"), File(data, "none/cache"), Kept(mutableMapOf()))
        StoragePart.entries.forEach { assertEquals(it.name, 0L, empty.size(it, updating = false)) }
        StoragePart.caches.minus(StoragePart.Pictures).forEach { assertTrue(it.name, empty.clear(it, updating = false)) }
        assertFalse(StoragePart.Settings in StoragePart.caches)
    }

    private class Kept(val held: MutableMap<String, String>) : SharedPreferences {
        override fun getAll(): Map<String, *> = held.toMap()
        override fun getString(key: String, defValue: String?) = held[key] ?: defValue
        override fun getStringSet(key: String, defValues: MutableSet<String>?) = defValues
        override fun getInt(key: String, defValue: Int) = defValue
        override fun getLong(key: String, defValue: Long) = defValue
        override fun getFloat(key: String, defValue: Float) = defValue
        override fun getBoolean(key: String, defValue: Boolean) = defValue
        override fun contains(key: String) = key in held
        override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun edit() = object : SharedPreferences.Editor {
            private val gone = mutableSetOf<String>()
            override fun remove(key: String) = apply { gone += key }
            override fun commit(): Boolean { held.keys.removeAll(gone); return true }
            override fun apply() { commit() }
            override fun clear() = error("never all of it")
            override fun putString(key: String, value: String?) = error("nothing is written")
            override fun putStringSet(key: String, values: MutableSet<String>?) = error("nothing is written")
            override fun putInt(key: String, value: Int) = error("nothing is written")
            override fun putLong(key: String, value: Long) = error("nothing is written")
            override fun putFloat(key: String, value: Float) = error("nothing is written")
            override fun putBoolean(key: String, value: Boolean) = error("nothing is written")
        }
    }
}
