package app.harbor.tv

import app.harbor.core.Fixtures
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/*
 * Kinds, advice and order against what the addon store's TypeScript says of the same addons
 * (scripts/native-addon-goldens.mjs), and writing an order.
 */
class AddonOrderTest {
    private val golden by lazy { Fixtures.json("addon-store").jsonObject }
    private val addons by lazy { golden.getValue("addons").jsonArray.map { it.jsonObject } }

    private fun ids(list: List<JsonObject>) = list.mapNotNull { AddonManager.idOf(it) }
    private fun strings(e: JsonElement) = e.jsonArray.map { it.jsonPrimitive.content }
    private fun lists(key: String) = golden.getValue(key).jsonArray.map { strings(it) }

    @Test fun kinds() {
        assertEquals(strings(golden.getValue("kinds")), addons.map { AddonKind.of(it).rawValue })
        assertEquals(golden.getValue("adult").jsonArray.map { it.jsonPrimitive.boolean }, addons.map { AddonManager.isAdult(it) })
        assertEquals(AddonKind.entries.toSet(), addons.map { AddonKind.of(it) }.toSet())
    }

    @Test fun advice() {
        assertEquals(lists("related"), addons.map { ids(AddonAdvice.related(it, addons)) })
        val installed = strings(golden.getValue("installed")).toSet()
        assertEquals(lists("recommended"), addons.map { ids(AddonAdvice.recommended(it, addons, installed, setOf("org.example.3"))) })
    }

    @Test fun order() {
        val small = addons.take(6)
        for (o in golden.getValue("orders").jsonArray.map { it.jsonObject }) {
            val gives = AddonOrder.apply(small, strings(o.getValue("order"))).mapNotNull { AddonManager.urlOf(it) }
            assertEquals(strings(o.getValue("gives")), gives)
        }
        for (m in golden.getValue("moves").jsonArray.map { it.jsonObject }) {
            val moved = AddonOrder.move(listOf(0, 1, 2, 3, 4, 5), m.getValue("from").jsonPrimitive.int, m.getValue("to").jsonPrimitive.int)
            assertEquals(m.getValue("gives").jsonArray.map { it.jsonPrimitive.int }, moved)
        }
        val changed = JsonObject(small[0].getValue("manifest").jsonObject + ("version" to JsonPrimitive("2")))
        val other = listOf(JsonObject(small[0] + ("manifest" to changed))) + small.drop(1)
        val lists = mapOf("same" to small.reversed(), "short" to small.drop(1), "twice" to small.drop(1) + small[1], "other" to other)
        val valid = golden.getValue("valid").jsonObject
        for ((k, l) in lists) assertEquals(k, valid.getValue(k).jsonPrimitive.boolean, AddonOrder.sameItems(small, l))
    }

    /** A shelf in memory; [after] changes what a write leaves behind. */
    private class Shelf(var items: List<JsonObject>) : AddonShelf {
        override val id = "test"
        override val stremio = true
        var failRead = false
        var failWrite = false
        var after: ((List<JsonObject>) -> List<JsonObject>)? = null
        var writes = 0

        fun set(read: Boolean = false, write: Boolean = false, after: ((List<JsonObject>) -> List<JsonObject>)? = null) {
            failRead = read
            failWrite = write
            this.after = after
        }

        override suspend fun read(): List<JsonObject> {
            if (failRead) error("unreachable")
            return items
        }

        override suspend fun write(before: List<JsonObject>, next: List<JsonObject>) {
            if (failWrite) error("unreachable")
            writes += 1
            items = after?.invoke(next) ?: next
        }
    }

    private fun addon(id: String, url: String = "https://$id.example/manifest.json"): JsonObject = buildJsonObject {
        put("transportUrl", url)
        putJsonObject("manifest") { put("id", id); put("name", id.uppercase()) }
        put("extra", 1)
    }

    private suspend fun result(shelf: Shelf, a: List<JsonObject>, b: List<JsonObject>, secrets: FakePrefs = FakePrefs()): AddonOrder.Failure? = try {
        AddonOrder.save(shelf, a, b) { AddonOrder.backUp(a, secrets, "p", 5_000) }
        null
    } catch (e: AddonOrder.Failed) {
        e.why
    }

    @Test fun savesOnlyWhatItFound(): Unit = runBlocking {
        val list = listOf(addon("a"), addon("b"), addon("c"))
        val next = listOf(list[2], list[0], list[1])
        val secrets = FakePrefs()
        val shelf = Shelf(list)
        assertNull(result(shelf, list, next, secrets))
        assertEquals(next, shelf.items)
        assertEquals(listOf(listOf("A", "B", "C")), AddonOrder.backups(secrets, "p").map { it.names })
        // Another device changed it meanwhile.
        assertEquals(AddonOrder.Failure.Changed, result(shelf, list + addon("d"), listOf(addon("d")) + list))
        assertEquals(AddonOrder.Failure.NotTheSame, result(shelf, list, list.dropLast(1)))
        assertEquals(AddonOrder.Failure.NotTheSame, result(shelf, emptyList(), emptyList()))
        assertEquals(1, shelf.writes)
        shelf.set(read = true)
        assertEquals(AddonOrder.Failure.Unreachable, result(shelf, next, list))
        shelf.set(write = true)
        assertEquals(AddonOrder.Failure.NotWritten, result(shelf, next, list))
        shelf.set(after = { it.reversed() })
        assertEquals(AddonOrder.Failure.OtherOrder, result(shelf, next, list))
    }

    @Test fun keepsFiveBackupsPerProfile() {
        val secrets = FakePrefs()
        for (i in 0 until 7) AddonOrder.backUp(listOf(addon("a$i")), secrets, "p", i * 1_000L)
        AddonOrder.backUp(emptyList(), secrets, "p", 99_000)
        assertEquals(listOf("A6", "A5", "A4", "A3", "A2").map { listOf(it) }, AddonOrder.backups(secrets, "p").map { it.names })
        assertEquals(6_000L, AddonOrder.backups(secrets, "p").first().at)
        assertTrue(AddonOrder.backups(secrets, "other").isEmpty())
    }

    @Test fun switchesStayWithTheProfile() {
        val secrets = FakePrefs()
        AddonSwitches.set("https://a/manifest.json", false, secrets, "p")
        AddonSwitches.set("https://b/manifest.json", false, secrets, "p")
        AddonSwitches.set("https://a/manifest.json", true, secrets, "p")
        assertEquals(setOf("https://b/manifest.json"), AddonSwitches.off(secrets, "p"))
        assertTrue(AddonSwitches.off(secrets, "q").isEmpty())
        AddonSwitches.set("https://b/manifest.json", true, secrets, "p")
        assertTrue(secrets.map.isEmpty())
    }

    @Test fun aLinkAddsUpdatesOrReplaces() {
        val list = listOf(addon("a", "https://a.example/one/manifest.json"), addon("b", "https://b.example/manifest.json"))
        val new = addon("c")
        val again = addon("a", "https://a.example/two/manifest.json")
        val other = addon("z", "https://b.example/manifest.json?x=1")
        val replaceB = AddonInstall.Match.Replace("https://b.example/manifest.json", "B")
        assertEquals(AddonInstall.Match.New, AddonInstall.match(new, list))
        assertEquals(AddonInstall.Match.There, AddonInstall.match(list[0], list))
        assertEquals(AddonInstall.Match.Update("https://a.example/one/manifest.json"), AddonInstall.match(again, list))
        assertEquals(replaceB, AddonInstall.match(other, list))
        assertEquals(replaceB, AddonInstall.match(new, list, managed = "https://b.example/manifest.json"))
        // Two copies already: a third joins them, and neither is lost.
        val two = list + addon("a", "https://a.example/three/manifest.json")
        assertEquals(AddonInstall.Match.New, AddonInstall.match(again, two))
        assertEquals(listOf(again, list[1]), AddonInstall.apply(again, AddonInstall.Match.Update("https://a.example/one/manifest.json"), list))
        assertEquals(list + new, AddonInstall.apply(new, AddonInstall.Match.New, list))
        assertNull(AddonInstall.apply(list[0], AddonInstall.Match.There, list))
    }
}
