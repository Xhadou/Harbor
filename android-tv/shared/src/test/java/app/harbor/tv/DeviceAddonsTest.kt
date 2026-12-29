package app.harbor.tv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Addons kept on this device because the account couldn't be written, and their way into it. */
class DeviceAddonsTest {
    private class Shelf(var items: List<JsonObject>) : AddonShelf {
        override val id = "test"
        override val stremio = true
        var failRead = false
        var failWrite = false
        var forgets = false

        override suspend fun read(): List<JsonObject> {
            if (failRead) error("not sealed")
            return items
        }

        override suspend fun write(before: List<JsonObject>, next: List<JsonObject>) {
            if (failWrite) error("not sealed")
            if (!forgets) items = next
        }
    }

    private fun addon(id: String, at: String = "one", full: Boolean = true): JsonObject = buildJsonObject {
        put("transportUrl", "https://$id.example/$at/manifest.json")
        putJsonObject("manifest") {
            put("id", id)
            put("name", id.uppercase())
            if (full) putJsonArray("resources") { add("stream") }
        }
    }

    private fun names(l: List<JsonObject>) = l.map { AddonManager.nameOf(it) }
    private fun said(a: JsonObject, k: String) = (a.getValue("manifest").jsonObject[k] as? JsonPrimitive)?.contentOrNull

    @Test fun keptPerProfileWithoutPictures() {
        val secrets = FakePrefs()
        val plain = addon("a")
        val pictures = mapOf("logo" to JsonPrimitive("data:image/png;base64,AAAA"), "background" to JsonPrimitive("https://x/y.png"))
        val a = JsonObject(plain + ("manifest" to JsonObject(plain.getValue("manifest").jsonObject + pictures)))
        DeviceAddons.set(listOf(a, addon("b")), secrets, "p")
        val kept = DeviceAddons.list(secrets, "p")
        assertEquals(listOf("A", "B"), names(kept))
        assertNull(said(kept[0], "logo"))
        assertEquals("https://x/y.png", said(kept[0], "background"))
        assertTrue(DeviceAddons.list(secrets, "q").isEmpty())
        DeviceAddons.set(emptyList(), secrets, "p")
        assertTrue(secrets.map.isEmpty())
    }

    @Test fun anotherSetupTakesThePlace() {
        val list = listOf(addon("a"), addon("b"), addon("c"))
        assertEquals((list + addon("d")).map { AddonManager.urlOf(it) }, DeviceAddons.put(addon("d"), list).map { AddonManager.urlOf(it) })
        assertEquals(addon("b", "two"), DeviceAddons.put(addon("b", "two"), list)[1])
        assertEquals(listOf("Z", "B", "C"), names(DeviceAddons.put(addon("z"), list, managed = AddonManager.urlOf(list[0]))))
    }

    @Test fun theAccountsOwnAreNotShownTwice() {
        assertEquals(listOf("A", "B"), names(DeviceAddons.outside(listOf(addon("a")), listOf(addon("a"), addon("a", "two"), addon("b")))))
    }

    @Test fun movesWhatTheAccountDoesntHave(): Unit = runBlocking {
        val shelf = Shelf(listOf(addon("a")))
        val backed = FakePrefs()
        val here = listOf(addon("a"), addon("b"), addon("c", full = false), addon("d"))
        val moved = DeviceAddons.move(here, shelf, ask = { if ("//d." in it) addon("d") else null }) { AddonOrder.backUp(it, backed, "p", 1_000) }
        assertEquals(2, moved.count)
        assertEquals(listOf("C"), moved.skipped)
        assertEquals(listOf("C"), names(moved.left))
        assertEquals(listOf("A", "B", "D"), names(shelf.items))
        assertEquals(listOf(listOf("A")), AddonOrder.backups(backed, "p").map { it.names })
        val again = DeviceAddons.move(listOf(addon("b")), shelf, ask = { null }) { fail("nothing to write") }
        assertEquals(0, again.count)
        assertTrue(again.left.isEmpty())
    }

    @Test fun saysWhereItStopped(): Unit = runBlocking {
        suspend fun fails(set: Shelf.() -> Unit): DeviceAddons.Failure? {
            val shelf = Shelf(listOf(addon("a"))).apply(set)
            return try {
                DeviceAddons.move(listOf(addon("b")), shelf, ask = { null }) {}
                null
            } catch (e: DeviceAddons.Failed) {
                e.why
            }
        }
        assertEquals(DeviceAddons.Failure.Unreachable, fails { failRead = true })
        assertEquals(DeviceAddons.Failure.NotWritten, fails { failWrite = true })
        assertEquals(DeviceAddons.Failure.Unconfirmed, fails { forgets = true })
    }
}
