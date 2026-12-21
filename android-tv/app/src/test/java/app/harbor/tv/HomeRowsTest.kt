package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Which addon a row comes from: the Mac's homeRows.addonNames, in the profile's `home` document. */
class HomeRowsTest {
    private val change: (JsonObject) -> JsonObject = { applied(it, mapOf(ADDON_NAMES to JsonPrimitive(true))) }
    private fun setup(): Pair<FakeService, Vault> {
        val prefs = FakePrefs().apply { map["harborUserId"] = "acct" }
        val service = FakeService()
        return service to Vault(prefs, HarborAccount(prefs), service)
    }

    @Test fun offUnlessTurnedOn() {
        assertFalse(addonNamesOn(null))
        assertFalse(addonNamesOn(HOME_ROWS))
        assertFalse(addonNamesOn(buildJsonObject { put(ADDON_NAMES, JsonNull) }))
        assertTrue(addonNamesOn(buildJsonObject { put(ADDON_NAMES, true) }))
    }

    @Test fun theNameIsLeftOutWhereTheRowSaysItAlready() {
        assertEquals("Cinemeta", addonLabel("Popular movies", " Cinemeta "))
        assertNull(addonLabel("Trending · cinemeta", "Cinemeta"))
        assertNull(addonLabel("Your library", null))
        assertNull(addonLabel("Popular movies", " "))
    }

    @Test fun theMacsArrangementOfHomeStaysAsItWas() = runTest {
        val (service, vault) = setup()
        val theirs = buildJsonObject { put("order", buildJsonArray { add(JsonPrimitive("a")) }); put("cwTop", true); put("newer", "kept") }
        service.docs["p1:home"] = 3L to theirs
        vault.ingest(service.state())
        assertFalse(addonNamesOn(vault.home("p1")))
        assertTrue(vault.writeHome("p1", change))
        assertEquals(JsonObject(theirs + (ADDON_NAMES to JsonPrimitive(true))), service.docs["p1:home"]!!.second)
        assertTrue(addonNamesOn(vault.home("p1")))
        // The other sections are left alone.
        assertEquals(listOf("p1:home"), service.writes)
    }

    @Test fun aProfileWithoutOneStartsFromTheMacsDefaults() = runTest {
        val (service, vault) = setup()
        assertTrue(vault.writeHome("p1", change))
        assertEquals(JsonObject(HOME_ROWS + (ADDON_NAMES to JsonPrimitive(true))), service.docs["p1:home"]!!.second)
    }
}
