package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileSettingsTest {
    private val account = "acct"
    private val profile = "p1"

    private fun setup(): Triple<FakePrefs, FakeService, Vault> {
        val prefs = FakePrefs()
        prefs.map["harborUserId"] = account
        prefs.map["vaultKey.$account"] = VaultCrypto.toBase64(ByteArray(32) { (it * 7 + 3).toByte() })
        val service = FakeService()
        return Triple(prefs, service, Vault(prefs, HarborAccount(prefs), service))
    }

    @Test fun firstWriteCreatesDocument() = runTest {
        val (_, service, vault) = setup()
        val store = VaultProfileSettings(vault)
        assertNull(store.read(profile))
        assertTrue(store.write(profile, mapOf("autoSkipIntro" to JsonPrimitive(true))))
        val sent = service.docs["$profile:settings"]!!.second.jsonObject
        // The change, on top of the Mac's defaults for everything else.
        assertEquals(JsonPrimitive(true), sent["autoSkipIntro"])
        assertEquals(buildJsonArray { add(JsonPrimitive("English")); add(JsonPrimitive("Japanese")) }, sent["preferredAudioLangs"])
        assertEquals(JsonPrimitive("fit"), sent["cropMode"])
        assertEquals(JsonPrimitive(true), sent["autoPlayNextEpisode"])
        assertEquals(MacDefaults.settings.keys, sent.keys)
        // Never a machine's own setting, a key, or what has its own section.
        listOf("uiScale", "tmdbKey", "homeRows", "secondaryPrivileges").forEach { assertFalse(it, it in sent) }
        assertEquals(sent, vault.settings(profile))
        assertEquals(sent, store.read(profile))
    }

    @Test fun writeKeepsUnknownFields() = runTest {
        val (_, service, vault) = setup()
        val theirs = buildJsonObject {
            put("autoSkipIntro", false)
            put("cropMode", "fill")
            put("aFieldFromANewerMac", "kept")
        }
        service.docs["$profile:settings"] = 4L to theirs
        assertTrue(VaultProfileSettings(vault).write(profile, mapOf("autoSkipIntro" to JsonPrimitive(true))))
        val (rev, sent) = service.docs["$profile:settings"]!!
        assertEquals(5L, rev)
        assertEquals(
            buildJsonObject { put("autoSkipIntro", true); put("cropMode", "fill"); put("aFieldFromANewerMac", "kept") },
            sent,
        )
    }

    @Test fun nullRemovesField() = runTest {
        val (_, service, vault) = setup()
        service.docs["$profile:settings"] = 1L to buildJsonObject { put("skipButtonHideSec", 10); put("cropMode", "fill") }
        assertTrue(VaultProfileSettings(vault).write(profile, mapOf("skipButtonHideSec" to null)))
        assertEquals(buildJsonObject { put("cropMode", "fill") }, service.docs["$profile:settings"]!!.second)
    }

    @Test fun sealedKeyRoundTrip() = runTest {
        val (prefs, service, vault) = setup()
        assertTrue(vault.writeSealedSetting(profile, "tmdbKey", "abc123"))
        assertEquals("abc123", vault.sealedSetting(profile, "tmdbKey"))
        // Sealed as the Mac seals the profile vault: bound to account and profile, not packed.
        val sealed = service.docs["$profile:vault"]!!.second.jsonObject
        val raw = VaultCrypto.fromBase64(prefs.map["vaultKey.$account"] as String)
        fun f(k: String) = sealed[k]!!.jsonPrimitive.content
        val plain = Parser.parseToJsonElement(VaultCrypto.openVault(raw, "$account|$profile", f("kid"), f("iv"), f("ct"))!!).jsonObject
        assertEquals(buildJsonObject { put("tmdbKey", "abc123") }, plain["settings"])
        // A second key keeps the first; clearing one leaves the other.
        assertTrue(vault.writeSealedSetting(profile, "omdbKey", "xyz"))
        assertTrue(vault.writeSealedSetting(profile, "tmdbKey", null))
        assertNull(vault.sealedSetting(profile, "tmdbKey"))
        assertEquals("xyz", vault.sealedSetting(profile, "omdbKey"))
    }

    @Test fun settingsRowClearsTvOverride() = runTest {
        val (prefs, _, vault) = setup()
        val tv = TvSettings(prefs)
        tv.setAutoPlay(profile, false)
        tv.setOption(profile, "fit", "fill")
        tv.setOption(profile, "sound", "night")
        val store = VaultProfileSettings(vault)
        assertTrue(saveSetting(store, tv, profile, mapOf("autoPlayNextEpisode" to JsonPrimitive(true), "cropMode" to JsonPrimitive("stretch"))))
        assertNull(tv.autoPlay(profile))
        assertNull(tv.option(profile, "fit"))
        // Only what was set lets go of this TV's choice.
        assertEquals("night", tv.option(profile, "sound"))
        assertEquals(JsonPrimitive("stretch"), store.read(profile)!!["cropMode"])
    }
}
