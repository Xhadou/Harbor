package app.harbor.phone

import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadSource
import app.harbor.phone.base.PhoneStore
import app.harbor.phone.usage.StorageFolders
import app.harbor.phone.usage.StoragePart
import app.harbor.phone.usage.savedFilms
import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class StorageFoldersTest {
    @get:Rule val tmp = TemporaryFolder()
    private val data by lazy { tmp.newFolder("data") }
    private val folders by lazy { StorageFolders(data, File(data, "files"), File(data, "cache")) }

    private fun put(path: String, bytes: Int) = File(data, path).apply { parentFile!!.mkdirs(); writeBytes(ByteArray(bytes)) }

    @Before fun fill() {
        put("files/downloads/a.mkv", 1_000)
        put("files/anime/ids.json", 20)
        put("files/kept/home.me", 30)
        put("files/kept/collections.me", 4)
        put("files/titles/tvdb.1", 50)
        put("files/usage.json", 6)
        put("shared_prefs/device.xml", 70)
        put("databases/x.db", 8)
        put("cache/pictures/1", 900)
        put("cache/film-pictures/f/1", 90)
        put("cache/something", 9)
        put("cache/updates/new.apk", 5_000)
        put("code_cache/x", 5_000)
        // The system's fonts are linked to, not kept.
        val font = File(tmp.newFolder("system"), "font.ttf").apply { writeBytes(ByteArray(7_000)) }
        Files.createSymbolicLink(File(data, "shared_prefs/font.ttf").toPath(), font.toPath())
        Files.createSymbolicLink(File(data, "shared_prefs/fonts").toPath(), font.parentFile!!.toPath())
    }

    @Test fun eachFileIsInOnePart() {
        assertEquals(
            mapOf(StoragePart.downloads to 1_000L, StoragePart.pictures to 990L, StoragePart.lists to 100L, StoragePart.temporary to 9L, StoragePart.settings to 88L),
            StoragePart.entries.associateWith(folders::size),
        )
    }

    @Test fun clearingTakesNothingAPersonMade() {
        for (part in StoragePart.entries) folders.clear(part)
        assertEquals(0L, folders.size(StoragePart.pictures) + folders.size(StoragePart.lists) + folders.size(StoragePart.temporary))
        for (kept in listOf("files/downloads/a.mkv", "files/kept/collections.me", "files/usage.json", "shared_prefs/device.xml", "databases/x.db", "cache/updates/new.apk"))
            assertTrue(kept, File(data, kept).exists())
        assertFalse(File(data, "files/kept/home.me").exists())
        assertTrue("there is nothing left to clear", folders.clear(StoragePart.pictures))
    }

    @Test fun whatWasClearedIsWrittenAgainAsItComes() {
        val store = PhoneStore(File(data, "files/kept"))
        store.set("home.me", "x"); store.set("collections.me", "y")
        assertTrue(folders.clear(StoragePart.lists))
        store.set("home.me", "x")
        val again = PhoneStore(File(data, "files/kept"))
        val until = System.nanoTime() + 5_000_000_000
        while (!File(data, "files/kept/home.me").exists() && System.nanoTime() < until) Thread.sleep(10)
        assertEquals("x", again.string("home.me"))
        assertEquals("y", again.string("collections.me"))
        assertNull(again.string("tvdb.1"))
    }

    @Test fun onlyWhatIsWholeCountsAsSaved() {
        fun item(id: String, status: DownloadItem.Status) = DownloadItem(id, "tt1", "movie", "Film", "tt1", DownloadSource(addon = "a"), "f", 1, status = status, received = 5, total = 9, owner = "me", watchedAt = 3)
        val s = savedFilms(DownloadItem.Status.entries.map { item(it.name, it) }).single()
        assertEquals(listOf("done", "tt1", "Film", 9L, "me", 3L), listOf(s.id, s.title, s.name, s.bytes, s.savedBy, s.watchedAt))
    }
}
