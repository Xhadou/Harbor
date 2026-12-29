package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Every write to the account leaves what this app doesn't know as it was, and a PublicMetaDB sign-in with it. */
class KeptFieldsTest {
    private val account = "acct"
    private val raw = ByteArray(32) { (it * 7 + 3).toByte() }
    private val service = FakeService()
    private val prefs = FakePrefs().apply {
        map["harborUserId"] = account
        map["vaultKey.$account"] = VaultCrypto.toBase64(raw)
    }
    private val vault = Vault(prefs, HarborAccount(prefs), service)

    private val future = Parser.parseToJsonElement("""{"a":1}""")
    private val pmdb = Parser.parseToJsonElement("""{"t":5,"v":"{\"apiKey\":\"k\",\"validatedAt\":1}","future":{"a":1}}""")

    private fun context(section: String) = if (section == "vault") "$account|p" else "$account|p|$section"

    private fun hold(section: String, payload: JsonObject) {
        val plain = if (section == "vault") payload.toString() else buildJsonObject { put("z", VaultCrypto.toBase64(VaultCrypto.gzip(payload.toString()))) }.toString()
        service.docs["p:$section"] = 3L to JsonObject(VaultCrypto.sealVault(raw, context(section), plain).mapValues { (_, v) -> if (v is Int) JsonPrimitive(v) else JsonPrimitive(v.toString()) })
    }

    private fun held(section: String): JsonObject {
        val doc = service.docs["p:$section"]!!.second.jsonObject
        fun f(k: String) = doc[k]!!.jsonPrimitive.content
        val plain = Parser.parseToJsonElement(VaultCrypto.openVault(raw, context(section), f("kid"), f("iv"), f("ct"))!!).jsonObject
        return plain["z"]?.let { Parser.parseToJsonElement(VaultCrypto.gunzip(VaultCrypto.fromBase64(it.jsonPrimitive.content))).jsonObject } ?: plain
    }

    private suspend fun kept(section: String, name: String, write: suspend () -> Boolean) {
        val before = JsonObject(mapOf(
            "future" to future, "signins" to JsonObject(mapOf(PublicMetaDb.KEY to pmdb)), "settings" to JsonObject(mapOf("future" to future)),
        ))
        hold(section, before)
        assertTrue(name, write())
        assertEquals("$name wrote", 4L, service.docs["p:$section"]!!.first)
        val after = held(section)
        assertNotEquals(name, before, after)
        assertEquals(name, future, after["future"])
        assertEquals(name, pmdb, after["signins"]!!.jsonObject[PublicMetaDb.KEY])
        assertEquals(name, future, after["settings"]!!.jsonObject["future"])
    }

    @Test fun theProfilesVault() = runTest {
        kept("vault", "key") { vault.writeSealedSetting("p", "tmdbKey", "k") }
        kept("vault", "sign-ins") { vault.writeSignins("p", mapOf(Tracker.Trakt.key to SigninEntry(9, "x")), mapOf(PublicMetaDb.KEY to SigninEntry(9, "own"))) }
        kept("vault", "pin") { vault.writePin("p", SharedPin(9, pinHash("1234"))) }
        kept("vault", "stremio") { vault.writeStremio("p", "key", JsonObject(emptyMap())) }
    }

    @Test fun whatIsWatched() = runTest {
        val place = Parser.parseToJsonElement("""{"id":"tt1","type":"movie","name":"A","positionMs":60000,"durationMs":600000,"t":9}""").jsonObject
        kept("sealed.watching", "place") { vault.recordWatching("p", place, "tt1", Parser.parseToJsonElement("""{"ms":60000,"t":9}""").jsonObject, false) }
        kept("sealed.watching", "dismissal") { vault.recordDismissed("p", listOf("tt1"), null) }
        kept("sealed.watched", "watched") { vault.recordWatched("p", "tt1", 1, 2) }
        kept("sealed.watched", "unwatched") { vault.recordUnwatched("p", "tt1", 1, 2) }
        kept("sealed.library", "ownership") { vault.recordOwnership("p", listOf("tt1"), true, 9) }
    }

    @Test fun theLibraryOfAProfileWithoutStremio() = runTest {
        kept("sealed.library", "title") { vault.recordTitle("p", Meta(id = "tt1", type = "movie", name = "A"), listOf("tt1"), true) }
    }

    @Test fun settingsAndHome() = runTest {
        for (section in listOf("settings", "home")) service.docs["p:$section"] = 3L to buildJsonObject { put("future", future); put("known", 1) }
        val on = JsonPrimitive(true)
        assertTrue(VaultProfileSettings(vault).write("p", mapOf("autoSkipIntro" to on)))
        assertTrue(vault.writeHome("p") { applied(it, mapOf("addonNames" to on)) })
        assertEquals(buildJsonObject { put("future", future); put("known", 1); put("autoSkipIntro", true) }, service.docs["p:settings"]!!.second)
        assertEquals(buildJsonObject { put("future", future); put("known", 1); put("addonNames", true) }, service.docs["p:home"]!!.second)
    }

    @Test fun theHousehold() {
        val doc = Parser.parseToJsonElement(
            """{"future":{"a":1},"profiles":[{"syncId":"m","name":"M","isPrimary":true,"future":{"a":1}},{"syncId":"p","name":"P","color":"#7dd3fc","kid":{"age":8,"future":{"a":1}},"settingsLinked":false,"future":{"a":1}}]}""",
        ).jsonObject
        val edits = mapOf<String, (JsonObject) -> JsonObject?>(
            "add" to { v -> addProfile(v, "n", "New", "#ffffff", null, 9) },
            "name" to { v -> renameProfile(v, "p", "Q", 9) },
            "colour" to { v -> setProfileColour(v, "p", "#ffffff", 9) },
            "picture" to { v -> setProfilePicture(v, "p", "/avatars/a.webp", 9) },
            "age" to { v -> setKidAge(v, "p", 9, 9) },
            "limit" to { v -> setDailyLimit(v, "p", 60, 9) },
            "share" to { v -> withShare(v, "p", "m", 9) },
            "remove" to { v -> removeProfile(v, "p", "m", loginHeir(parseRoster(v), "p"), 9) },
        )
        for ((name, edit) in edits) {
            val after = edit(doc)!!
            assertNotEquals(name, doc, after)
            assertEquals(name, future, after["future"])
            for (p in after["profiles"]!!.jsonArray.map { it.jsonObject }.filter { it["syncId"] != JsonPrimitive("n") }) assertEquals(name, future, p["future"])
            val p = after["profiles"]!!.jsonArray[1].jsonObject
            assertEquals(name, JsonPrimitive(false), p["settingsLinked"])
            if (name != "remove") assertEquals(name, future, p["kid"]!!.jsonObject["future"])
        }
    }
}
