package app.harbor.phone

import app.harbor.phone.pages.settings.AddonEntry
import app.harbor.phone.pages.settings.OrderDesk
import app.harbor.phone.pages.settings.isAddonLink
import java.io.IOException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AddonsTest {
    private fun addon(id: String): JsonObject = buildJsonObject {
        put("transportUrl", "https://$id.example.org/manifest.json")
        putJsonObject("manifest") { put("id", id); put("name", id) }
    }
    private val a = addon("a"); private val b = addon("b"); private val c = addon("c")

    @Test fun `an order is saved when it is let go`() = runTest {
        var held = listOf(a, b, c); val saved = mutableListOf<List<JsonObject>>()
        val desk = OrderDesk(this, { held }, { _, next -> saved += next; held = next }, { error("failed") })
        desk.move(0, 1); desk.move(1, 2)
        assertEquals(listOf(b, c, a), desk.shown)
        assertTrue(saved.isEmpty())
        desk.drop(); advanceUntilIdle()
        assertEquals(listOf(listOf(b, c, a)), saved)
        assertEquals(held, desk.shown)
        // Put back where it was: nothing to save.
        desk.move(0, 1); desk.move(1, 0); desk.drop(); advanceUntilIdle()
        assertEquals(1, saved.size)
    }

    @Test fun `an order that couldn't be saved is not shown`() = runTest {
        var failed = 0
        val desk = OrderDesk(this, { listOf(a, b) }, { _, _ -> throw IOException() }, { failed++ })
        desk.move(0, 1); desk.drop(); advanceUntilIdle()
        assertEquals(1, failed)
        assertEquals(listOf(a, b), desk.shown)
    }

    @Test fun `what is moved while the order is saved is saved after it`() = runTest {
        var held = listOf(a, b, c); val gate = CompletableDeferred<Unit>(); var times = 0
        val desk = OrderDesk(this, { held }, { _, next -> if (times++ == 0) gate.await(); held = next }, { error("failed") })
        desk.move(0, 2); desk.drop(); testScheduler.runCurrent()
        desk.move(0, 1); desk.drop()
        gate.complete(Unit); advanceUntilIdle()
        assertEquals(2, times)
        assertEquals(listOf(c, b, a), held)
        assertEquals(held, desk.shown)
    }

    @Test fun `an addon is read before it is offered`() = runTest {
        val entry = AddonEntry("a.example.org")
        var asked: String? = null
        entry.read({ asked = it; a }) { emptyList() }
        assertEquals("https://a.example.org/manifest.json", asked)
        assertEquals(a, entry.found)
        entry.type("b.example.org")
        assertNull(entry.found)
        entry.read({ null }) { emptyList() }
        assertNull(entry.found); assertNotNull(entry.problem); assertFalse(entry.busy)
        entry.type("not an address")
        entry.read({ error("asked for nothing") }) { emptyList() }
        assertNotNull(entry.problem)
    }

    @Test fun `what was read for an address no longer there is dropped`() = runTest {
        val entry = AddonEntry("a.example.org")
        entry.read({ entry.type("b.example.org"); a }) { emptyList() }
        assertNull(entry.found); assertNull(entry.problem); assertFalse(entry.busy)
    }

    @Test fun `only an addon's own link is taken from its page`() {
        assertTrue(isAddonLink("stremio://a.example.org/x/manifest.json"))
        assertTrue(isAddonLink("https://a.example.org/x/manifest.json"))
        assertFalse(isAddonLink("https://a.example.org/help"))
        assertFalse(isAddonLink("javascript:manifest.json"))
        assertFalse(isAddonLink("stremio://" + "a".repeat(70_000)))
    }
}
