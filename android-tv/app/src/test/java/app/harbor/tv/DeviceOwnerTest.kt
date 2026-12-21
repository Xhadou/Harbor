package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DeviceOwnerTest {
    private val prefs = FakePrefs()
    private val owner = DeviceOwner(prefs)
    private val stremio get() = prefs.map[DeviceOwner.STREMIO]

    @Test fun signingOutHidesTheStremioLoginUntilTheSameAccountIsBack() {
        owner.arrive("ann")
        prefs.map[DeviceOwner.STREMIO] = "ann's"
        prefs.map[DeviceOwner.POSTERS] = "what ann watches"
        owner.leave()
        assertNull(stremio)
        assertNull(prefs.map[DeviceOwner.POSTERS])
        owner.arrive("bob")
        assertNull("bob doesn't get ann's", stremio)
        prefs.map[DeviceOwner.STREMIO] = "bob's"
        owner.leave()
        owner.arrive("ann")
        assertEquals("ann's", stremio)
    }

    @Test fun anotherAccountSigningInWithoutASignOutPutsTheFirstAway() {
        owner.arrive("ann")
        prefs.map[DeviceOwner.STREMIO] = "ann's"
        assertFalse("the same one again changes nothing", owner.arrive("ann"))
        assertEquals("ann's", stremio)
        assertTrue(owner.arrive("bob"))
        assertNull(stremio)
        assertTrue(owner.arrive("ann"))
        assertEquals("ann's", stremio)
    }

    @Test fun aTvWithStremioAloneBringsItIntoTheFirstAccount() {
        prefs.map[DeviceOwner.STREMIO] = "typed"
        owner.settle(null)
        assertNull(owner.current)
        assertFalse("nobody was put away", owner.arrive("ann"))
        assertEquals("typed", stremio)
        owner.leave()
        owner.arrive("bob")
        assertNull(stremio)
    }

    @Test fun aTvSignedInBeforeTheUpdateBelongsToThatAccount() {
        prefs.map[DeviceOwner.STREMIO] = "ann's"
        owner.settle("ann")
        owner.arrive("bob")
        assertNull(stremio)
    }

    @Test fun aDeletedAccountLeavesNothing() {
        owner.arrive("ann")
        prefs.map[DeviceOwner.STREMIO] = "ann's"
        prefs.map[DeviceOwner.LAST_PROFILE] = "hers"
        owner.leave(erase = true)
        assertTrue(prefs.map.isEmpty())
    }

    @Test fun choicesMadeWithoutAProfileBecomeTheMainOnes() {
        prefs.map["speed.device.tt1.x"] = 1.5f
        prefs.map["autoplay.device"] = false
        prefs.map["tracks.device"] = "theirs"
        prefs.map["tracks.main"] = "its own"
        prefs.map["recentSearches/-"] = "dune"
        prefs.map["settings.device"] = "{}"
        prefs.map["speed.kid.device"] = 2f
        owner.giveChoicesTo("main")
        assertEquals(
            mapOf(
                "speed.main.tt1.x" to 1.5f, "autoplay.main" to false, "tracks.main" to "its own",
                "recentSearches/main" to "dune", "settings.device" to "{}", "speed.kid.device" to 2f,
            ),
            prefs.map.toMap(),
        )
    }

    @Test fun connectionsMadeWithoutAProfileFillWhatTheMainOneLacks() {
        prefs.map["signins.v2"] = """{"device":{"trakt":{"t":900,"v":"tv"},"simkl":{"t":900,"v":"tv"}},"main":{"trakt":{"t":5,"v":"main"}},"kid":{"trakt":{"t":7,"v":"kid"}}}"""
        val trackers = Trackers(prefs, "0")
        trackers.giveDeviceSigninsTo("main")
        assertEquals("main", trackers.entries("main")["trakt"]?.v)
        // The oldest possible change: one the account already has wins over it.
        assertEquals(SigninEntry(1, "tv"), trackers.entries("main")["simkl"])
        assertTrue(trackers.entries(DEVICE_PROFILE).isEmpty())
        trackers.forget(setOf("main"))
        assertTrue(trackers.entries("main").isEmpty())
        assertEquals("kid", trackers.entries("kid")["trakt"]?.v)
    }

    @Test fun settingsMadeWithoutAProfileGoToAnAccountThatHasNone() = runTest {
        val mine = FakePrefs().also { it.map["harborUserId"] = "ann" }
        val service = FakeService()
        val vault = Vault(mine, HarborAccount(mine), service)
        val settings = VaultProfileSettings(vault, { "main" }, mine)
        val field = MacDefaults.settings.keys.first()
        settings.write(DEVICE_PROFILE, mapOf(field to JsonPrimitive("chosen")))
        settings.giveDeviceSettingsTo("main")
        assertEquals(JsonPrimitive("chosen"), service.docs["main:settings"]!!.second.jsonObject[field])
        assertNull(mine.map["settings.device"])
        // An account with settings keeps them.
        settings.write(DEVICE_PROFILE, mapOf(field to JsonPrimitive("later")))
        settings.giveDeviceSettingsTo("main")
        assertEquals(JsonPrimitive("chosen"), service.docs["main:settings"]!!.second.jsonObject[field])
        assertNull(mine.map["settings.device"])
    }

    @Test fun aSignOutCutShortIsCompletedAtTheNextStart() {
        prefs.map["harborToken"] = "t"; prefs.map["harborUserId"] = "ann"
        HarborAccount(prefs).beginSignOut()
        val next = HarborAccount(prefs)
        assertTrue(next.signedIn)
        next.finishSignOut()
        assertFalse(next.signedIn)
        assertTrue(prefs.map.isEmpty())
    }
}
