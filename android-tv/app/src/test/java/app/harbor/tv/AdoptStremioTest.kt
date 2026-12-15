package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** A Stremio login made on the TV before its Harbor account goes to the primary profile, unless it has one. */
class AdoptStremioTest {
    private val account = "acct"
    private val profile = "p1"
    private val user: JsonObject = buildJsonObject { put("_id", "u1"); put("email", "a@b.c") }

    private fun setup(): Pair<FakeService, Vault> {
        val prefs = FakePrefs()
        prefs.map["harborUserId"] = account
        prefs.map["vaultKey.$account"] = VaultCrypto.toBase64(ByteArray(32) { (it * 7 + 3).toByte() })
        val service = FakeService()
        return service to Vault(prefs, HarborAccount(prefs), service)
    }

    @Test fun sealsWhenTheProfileHasNone() = runTest {
        val (service, vault) = setup()
        assertTrue(vault.adoptStremio(profile, "key-tv", user))
        assertEquals(listOf("$profile:vault"), service.writes)
        assertEquals("key-tv", vault.stremioKey(profile))
    }

    @Test fun keepsALoginTheProfileHas() = runTest {
        val (service, vault) = setup()
        assertTrue(vault.writeStremio(profile, "key-mac", user))
        service.writes.clear()
        assertTrue(vault.adoptStremio(profile, "key-tv", user))
        assertTrue(service.writes.isEmpty())
        assertEquals("key-mac", vault.stremioKey(profile))
    }

    @Test fun keepsOtherSealedFields() = runTest {
        val (_, vault) = setup()
        assertTrue(vault.writeSealedSetting(profile, "tmdbKey", "t1"))
        assertTrue(vault.adoptStremio(profile, "key-tv", user))
        assertEquals("t1", vault.sealedSetting(profile, "tmdbKey"))
        assertEquals("key-tv", vault.stremioKey(profile))
    }
}
