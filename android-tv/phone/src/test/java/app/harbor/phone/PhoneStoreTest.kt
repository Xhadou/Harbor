package app.harbor.phone

import app.harbor.phone.base.PhoneStore
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PhoneStoreTest {
    @Test fun aRemovedProfileLeavesNothing() {
        val folder = Files.createTempDirectory("kept").toFile()
        val store = PhoneStore(folder)
        // One of them is the beginning of the other.
        for (id in listOf("aB_1", "aB_12")) for (key in listOf("home.$id", "pageRows.$id.movies", "people.x/$id")) store.set(key, "x")
        store.set("ids.known", "x")
        PhoneStore.forget(folder, setOf("aB_1"))
        val until = System.nanoTime() + 5_000_000_000
        while (folder.list()!!.size != 4 && System.nanoTime() < until) Thread.sleep(10)
        assertEquals(4, folder.list()!!.size)
        val again = PhoneStore(folder)
        assertNull(again.string("home.aB_1"))
        assertEquals("x", again.string("home.aB_12"))
        assertEquals("x", again.string("ids.known"))
    }

    @Test fun aTextPutTogetherLaterIsReadAtOnceAndWrittenInOrder() {
        val folder = Files.createTempDirectory("kept").toFile()
        val store = PhoneStore(folder)
        store.setLater("home.a") { "first" }
        store.setLater("home.a") { "second" }
        assertEquals("second", store.string("home.a"))
        val until = System.nanoTime() + 5_000_000_000
        while (PhoneStore(folder).string("home.a") != "second" && System.nanoTime() < until) Thread.sleep(10)
        assertEquals("second", PhoneStore(folder).string("home.a"))
    }
}
