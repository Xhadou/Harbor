package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The watchlist and addons Harbor keeps for a profile without a Stremio login. */
class HarborLibraryTest {
    private val film = Meta(id = "tmdb:1", type = "movie", name = "Film", poster = "p", imdb_id = "tt1")
    private val show = Meta(id = "tt2", type = "series", name = "Show")
    private fun url(id: String) = "https://$id.example/manifest.json"
    private fun entry(id: String, order: Int) = AddonEntry(url(id), id, id.uppercase(), order)

    private fun setup(prefs: FakePrefs = FakePrefs(), service: FakeService = FakeService()): Pair<FakeService, Vault> {
        prefs.map["harborUserId"] = "acct"
        prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { (it * 7 + 3).toByte() })
        return service to Vault(prefs, HarborAccount(prefs), service)
    }

    @Test fun aTitleIsWrittenAsTheMacReadsIt() {
        val next = mutableMapOf<String, JsonElement>()
        editTitle(next, film, listOf("tmdb:1", "tt1"), true, 10)
        val v = next["titles"]!!.jsonObject["items"]!!.jsonObject["tmdb:1"]!!.jsonObject["v"]!!.jsonObject
        assertEquals(mapOf("id" to "tmdb:1", "type" to "movie", "name" to "Film", "poster" to "p", "imdbId" to "tt1", "addedAt" to "10"), v.mapValues { it.value.jsonPrimitive.content })
    }

    @Test fun aTitleIsListedByItsImdbIdNewestFirstAndOnce() {
        val next = mutableMapOf<String, JsonElement>()
        editTitle(next, film, listOf("tmdb:1", "tt1"), true, 10)
        // The same film from a page that knows it by its other id.
        editTitle(next, film.copy(id = "tt1"), listOf("tt1"), true, 20)
        editTitle(next, show, listOf("tt2"), true, 30)
        val titles = titlesOf(JsonObject(next))
        assertEquals(setOf("tt1", "tt2"), titles.map { it.item._id }.toSet())
        assertEquals(10L, titles.first { it.item._id == "tt1" }.item.mtimeMs)
    }

    @Test fun aTitleComesOffUnderAnyOfItsIds() {
        val next = mutableMapOf<String, JsonElement>()
        editTitle(next, film, listOf("tmdb:1", "tt1"), true, 10)
        editTitle(next, film.copy(id = "tt1"), listOf("tt1"), false, 20)
        assertTrue(titlesOf(JsonObject(next)).isEmpty())
        assertTrue("tmdb:1" in next["titles"]!!.jsonObject["gone"]!!.jsonObject)
    }

    @Test fun addonsKeepTheirOrderAndWhatAnotherDeviceAdded() {
        val next = mutableMapOf<String, JsonElement>()
        editAddons(next, emptyList(), listOf(entry("a", 0), entry("b", 1)), 10)
        // The Mac adds one while this TV still shows two; the TV then swaps its two and drops none.
        editAddons(next, emptyList(), listOf(entry("c", 2)), 20)
        editAddons(next, listOf(entry("a", 0), entry("b", 1)), listOf(entry("b", 0), entry("a", 1)), 30)
        assertEquals(listOf("b", "a", "c"), addonsOf(JsonObject(next)).map { it.id })
        editAddons(next, addonsOf(JsonObject(next)), listOf(entry("a", 0)), 40)
        assertEquals(listOf("a"), addonsOf(JsonObject(next)).map { it.id })
    }

    @Test fun whatWentToStremioLeavesAndTheRestStays() {
        val next = mutableMapOf<String, JsonElement>()
        editTitle(next, film, listOf("tmdb:1", "tt1"), true, 10)
        editTitle(next, show, listOf("tt2"), true, 10)
        editAddons(next, emptyList(), listOf(entry("a", 0), entry("b", 1)), 10)
        editCarried(next, titlesOf(JsonObject(next)).first { it.item._id == "tt1" }.forms, listOf(url("a")), 20)
        assertEquals(listOf("tt2"), titlesOf(JsonObject(next)).map { it.item._id })
        assertEquals(listOf("b"), addonsOf(JsonObject(next)).map { it.id })
    }

    @Test fun anotherDeviceReadsWhatThisOneSealed() = runTest {
        val (service, tv) = setup()
        assertTrue(tv.recordTitle("p1", film, listOf("tmdb:1", "tt1"), true))
        assertTrue(tv.recordAddons("p1", emptyList(), listOf(entry("a", 0))))
        assertTrue(tv.recordOwnership("p1", listOf("tt9"), true, 5))
        assertFalse(service.docs["p1:sealed.library"]!!.second.toString().contains("example"))
        val (_, other) = setup(service = service)
        other.ingest(service.state())
        assertEquals(listOf("tt1"), other.titles("p1").map { it.item._id })
        assertEquals(listOf(url("a")), other.addons("p1").map { it.url })
        assertEquals(true, other.owners("p1")["tt9"]?.on)
        assertTrue(other.titles("p2").isEmpty())
    }

    @Test fun aLockedTvSavesNothing() = runTest {
        val prefs = FakePrefs().apply { map["harborUserId"] = "acct" }
        val locked = Vault(prefs, HarborAccount(prefs), FakeService())
        assertFalse(locked.recordTitle("p1", film, listOf("tt1"), true))
        assertTrue(locked.titles("p1").isEmpty())
    }

    @Test fun theShelfKeepsAddonsAsAddressesAndLetsAnyGo() = runTest {
        val (_, vault) = setup()
        fun described(id: String): JsonObject = buildJsonObject {
            put("transportUrl", url(id))
            putJsonObject("manifest") { put("id", id); put("name", id.uppercase()); putJsonArray("resources") {} }
            putJsonObject("flags") { put("official", true); put("protected", true) }
        }
        val shelf = HarborShelf(vault, "p1")
        shelf.write(emptyList(), listOf(described("a"), described("b")))
        assertEquals(listOf(entry("a", 0), entry("b", 1)), vault.addons("p1"))
        val list = shelf.read()
        assertEquals(listOf("a", "b"), list.map(AddonManager::idOf))
        // Stremio's protected addons are its own rule: here nothing is kept against the owner's wish.
        shelf.write(list, AddonManager.remove(list, url("a"), keepProtected = false)!!)
        assertEquals(listOf("b"), vault.addons("p1").map { it.id })
    }
}
