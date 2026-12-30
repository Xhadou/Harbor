package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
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

    private fun household() = parseRoster(Parser.parseToJsonElement(
        """{"profiles":[{"syncId":"main","name":"M","isPrimary":true},{"syncId":"shared","name":"S","kid":{"age":8}},{"syncId":"alone","name":"A","settingsLinked":false}]}""",
    ))

    private fun sized(n: Int) = Parser.parseToJsonElement("""{"subFontSize":$n,"future":{"a":1}}""")

    @Test fun aChangeReachesTheProfilesSharingSettingsOnly() = runTest {
        val (prefs, service, vault) = setup()
        val list = household()
        val tv = TvSettings(prefs)
        val store = VaultProfileSettings(vault, primary = { "main" })
        for (id in listOf("main", "shared", "alone")) service.docs["$id:settings"] = 1L to sized(32)
        assertTrue(saveSetting(store, tv, "shared", mapOf("subFontSize" to JsonPrimitive(40)), list))
        // The profile that made the change first, then the others in the household's order.
        assertEquals(listOf("shared:settings", "main:settings"), service.writes)
        assertEquals(sized(40), service.docs["shared:settings"]!!.second)
        assertEquals(sized(40), service.docs["main:settings"]!!.second)
        assertEquals(1L to sized(32), service.docs["alone:settings"])
        service.writes.clear()
        assertTrue(saveSetting(store, tv, "alone", mapOf("subFontSize" to JsonPrimitive(50)), list))
        assertEquals(listOf("alone:settings"), service.writes)
        assertEquals(sized(40), service.docs["main:settings"]!!.second)
    }

    @Test fun onlyTheProfileThatFailedIsTriedAgain() = runTest {
        class Flaky(val fails: Map<String, Int>) : ProfileSettingsStore {
            val asked = ArrayList<String>()
            override fun read(syncId: String): JsonObject? = null
            override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean {
                asked += syncId
                return asked.count { it == syncId } > (fails[syncId] ?: 0)
            }
        }
        val tv = TvSettings(FakePrefs())
        val change = mapOf("cropMode" to JsonPrimitive("fill"))
        val once = Flaky(mapOf("shared" to 1))
        assertTrue(saveSetting(once, tv, "main", change, household()))
        assertEquals(listOf("main", "shared", "shared"), once.asked)
        // One that can't be reached at all doesn't turn the change down for the profile that made it.
        assertTrue(saveSetting(Flaky(mapOf("shared" to 9)), tv, "main", change, household()))
        assertFalse(saveSetting(Flaky(mapOf("main" to 9)), tv, "main", change, household()))
    }

    @Test fun whatCantBeSavedForItsOwnProfileIsSaidAtOnce() = runTest {
        val asked = ArrayList<String>()
        val store = object : ProfileSettingsStore {
            override fun read(syncId: String): JsonObject? = null
            override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean { asked += syncId; return syncId != "main" }
        }
        assertFalse(saveSetting(store, TvSettings(FakePrefs()), "main", mapOf("cropMode" to JsonPrimitive("fill")), household()))
        assertEquals("the others aren't waited for, and stay as they are", listOf("main", "main"), asked)
    }

    @Test fun aRetryLeavesANewerChoiceAlone() = runTest {
        for (failing in listOf("main:settings", "shared:settings")) {
            val (prefs, service, _) = setup()
            var failed = false
            val slow = object : SyncDocs by service {
                override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? {
                    delay(10)
                    if (key == failing && !failed) { failed = true; throw java.io.IOException("no line") }
                    return service.push(key, baseRev, value)
                }
            }
            val vault = Vault(prefs, HarborAccount(prefs), slow)
            val list = household() + household()[1].copy(syncId = "third")
            for (p in list) service.docs["${p.syncId}:settings"] = 1L to sized(32)
            val store = VaultProfileSettings(vault, primary = { "main" })
            val tv = TvSettings(prefs)
            val first = launch { saveSetting(store, tv, "main", mapOf("subFontSize" to JsonPrimitive(40), "cropMode" to JsonPrimitive("fill")), list) }
            delay(5)
            val second = launch { saveSetting(store, tv, "main", mapOf("subFontSize" to JsonPrimitive(50)), list) }
            first.join(); second.join()
            for (id in listOf("main", "shared", "third")) {
                val doc = service.docs["$id:settings"]!!.second.jsonObject
                assertEquals("$failing failed: $id", JsonPrimitive(50), doc["subFontSize"])
                assertEquals("the rest of the first change still arrives", JsonPrimitive("fill"), doc["cropMode"])
            }
        }
    }

    @Test fun aKeyStaysWithItsProfile() = runTest {
        val (_, service, vault) = setup()
        assertTrue(vault.writeSealedSetting("shared", "rdKey", "own"))
        assertEquals(listOf("shared:vault"), service.writes)
        assertNull(vault.sealedSetting("main", "rdKey"))
    }

    @Test fun theLinkIsReadFromTheRosterAndKept() {
        assertEquals(listOf(true, true, false), household().map { it.settingsLinked })
        assertEquals(household(), parseRoster(Parser.parseToJsonElement(encodeRoster(household()))))
    }
}
