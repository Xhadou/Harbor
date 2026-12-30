package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonElement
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
        kept("vault", "adopted login") { vault.adoptStremio("p", "key", JsonObject(emptyMap())) }
    }

    @Test fun whatIsWatched() = runTest {
        val place = Parser.parseToJsonElement("""{"id":"tt1","type":"movie","name":"A","positionMs":60000,"durationMs":600000,"t":9}""").jsonObject
        kept("sealed.watching", "place") { vault.recordWatching("p", place, "tt1", Parser.parseToJsonElement("""{"ms":60000,"t":9}""").jsonObject, false) }
        kept("sealed.watching", "dismissal") { vault.recordDismissed("p", listOf("tt1"), null) }
        kept("sealed.watched", "watched") { vault.recordWatched("p", "tt1", 1, 2) }
        kept("sealed.watched", "unwatched") { vault.recordUnwatched("p", "tt1", 1, 2) }
        kept("sealed.library", "ownership") { vault.recordOwnership("p", listOf("tt1"), true, 9) }
    }

    /** Every "future" in `e`, by where it is. */
    private fun futures(e: JsonElement, at: String = ""): Set<String> = when (e) {
        is JsonObject -> e.flatMap { (k, v) -> if (k == "future") setOf(at) else futures(v, "$at/$k") }.toSet()
        else -> emptySet()
    }

    /** `write` changes the section and leaves every field it doesn't know, however deep, but in what it takes `out`. */
    private suspend fun keptWithin(section: String, name: String, before: String, out: Set<String> = emptySet(), write: suspend () -> Boolean): JsonObject {
        val doc = Parser.parseToJsonElement(before.replace("FUTURE", "\"future\":{\"a\":1}")).jsonObject
        hold(section, doc)
        // As this device last pulled it.
        vault.ingest(service.state())
        assertTrue(name, write())
        val after = held(section)
        assertNotEquals(name, doc, after)
        assertEquals(name, futures(doc) - out, futures(after))
        return after
    }

    private fun store(entries: String) = """{"items":{$entries},"gone":{},FUTURE}"""

    @Test fun whatIsInsideAPlaceOrAMark() = runTest {
        val watching = """{"cw":${store(""""tt1":{"t":1,"v":{"id":"tt1","type":"series","name":"A","poster":"p","isAnime":true,"season":1,"episode":1,"videoId":"tt1:1:1","positionMs":1,"durationMs":2,"t":1,FUTURE},FUTURE}""")},
            "resume":${store(""""tt1":{"t":1,"v":{"ms":1,"t":1,FUTURE},FUTURE}""")},"dismissed":${store(""""tt1":{"t":1,"v":{"t":1,"v":"tt1:1:1",FUTURE},FUTURE}""")}}"""
        fun place(more: String) = Parser.parseToJsonElement("""{"id":"tt1","type":"series","name":"B","positionMs":60000,"durationMs":600000,"t":9$more}""").jsonObject
        val at = Parser.parseToJsonElement("""{"ms":60000,"t":9}""").jsonObject
        val next = keptWithin("sealed.watching", "place", watching) { vault.recordWatching("p", place(""","season":1,"episode":2,"videoId":"tt1:1:2""""), "tt1", at, false) }
        fun entry(doc: JsonObject, store: String) = doc[store]!!.jsonObject["items"]!!.jsonObject["tt1"]!!.jsonObject["v"]!!.jsonObject
        assertEquals(JsonPrimitive("tt1:1:2"), entry(next, "cw")["videoId"])
        assertEquals("what the title is stays known", JsonPrimitive(true), entry(next, "cw")["isAnime"])
        // The last episode's number says nothing about a place that has none.
        val bare = keptWithin("sealed.watching", "place without a number", watching) { vault.recordWatching("p", place(""), "tt1", at, false) }
        assertEquals(null, entry(bare, "cw")["episode"])
        val off = keptWithin("sealed.watching", "dismissal", watching) { vault.recordDismissed("p", listOf("tt1"), null) }
        assertEquals("not the video of the time before", null, entry(off, "dismissed")["v"])
        val inPlace = setOf("/cw/items/tt1", "/cw/items/tt1/v", "/resume/items/tt1", "/resume/items/tt1/v")
        keptWithin("sealed.watching", "finished film", watching, out = inPlace) { vault.recordWatching("p", place(""), "tt1", at, true) }

        val marks = """{"episodes":${store(""""tt1|1|2":{"t":1,FUTURE}""")},"unwatched":${store("")},"unwatchedAt":${store("")},"watchedAt":${store("")},"movies":${store(""""tt5":{"t":1,FUTURE}""")},"flags":${store("")}}"""
        keptWithin("sealed.watched", "watched", marks) { vault.recordWatched("p", "tt1", 1, 2) }
        keptWithin("sealed.watched", "film watched", marks) { vault.recordWatched("p", "tt5", null, null) }
        keptWithin("sealed.watched", "unwatched", marks, out = setOf("/episodes/items/tt1|1|2")) { vault.recordUnwatched("p", "tt1", 1, 2) }
        keptWithin("sealed.watched", "film unwatched", marks, out = setOf("/movies/items/tt5")) { vault.recordUnwatched("p", "tt5", null, null) }
    }

    @Test fun whatIsInsideALibrary() = runTest {
        fun addon(id: String, order: Int) = """"https://$id":{"t":1,"v":{"transportUrl":"https://$id","id":"$id","name":"$id","order":$order,"flags":{"official":true},FUTURE},FUTURE}"""
        val library = """{"owners":${store(""""tt1":{"t":1,"v":{"on":true,"t":1,FUTURE},FUTURE}""")},"titles":${store(""""tt1":{"t":1,"v":{"id":"tt1","type":"movie","name":"A",FUTURE},FUTURE}""")},
            "addons":${store(addon("a", 0) + "," + addon("b", 1))}}"""
        keptWithin("sealed.library", "ownership", library) { vault.recordOwnership("p", listOf("tt1"), false, 9) }
        keptWithin("sealed.library", "another title", library) { vault.recordTitle("p", Meta(id = "tt2", type = "movie", name = "B"), listOf("tt2"), true) }
        val moved = keptWithin("sealed.library", "addons in another order", library) {
            val now = vault.addons("p")
            vault.recordAddons("p", now, now.reversed().mapIndexed { i, a -> a.copy(order = i) })
        }
        assertEquals(listOf("b", "a"), addonsOf(moved).map { it.id })
        assertEquals(1, moved["addons"]!!.jsonObject["items"]!!.jsonObject["https://a"]!!.jsonObject["v"]!!.jsonObject["flags"]!!.jsonObject.size)
        val gone = setOf("/titles/items/tt1", "/titles/items/tt1/v", "/addons/items/https://a", "/addons/items/https://a/v")
        keptWithin("sealed.library", "carried into Stremio", library, out = gone) { vault.recordCarried("p", listOf("tt1"), listOf("https://a")) }
    }

    @Test fun whatIsInsideAProfilesVault() = runTest {
        val doc = """{"stremio":{"authKey":"old","user":{"_id":"u"},FUTURE},"pin":{"t":1,"v":"h",FUTURE},"parentPin":{"t":1,"v":"h",FUTURE},
            "signins":{"${Tracker.Trakt.key}":{"t":1,"v":"x",FUTURE}},"sources":{"${Tracker.Trakt.key}":{"t":1,"v":"own",FUTURE}},"settings":{"tmdbKey":"k",FUTURE},FUTURE}"""
        keptWithin("vault", "stremio", doc) { vault.writeStremio("p", "new", JsonObject(emptyMap())) }
        keptWithin("vault", "pin", doc) { vault.writePin("p", SharedPin(9, null)) }
        keptWithin("vault", "parent PIN", doc) { vault.clearParentPin("p") }
        keptWithin("vault", "sign-ins", doc) { vault.writeSignins("p", mapOf(Tracker.Trakt.key to SigninEntry(9, "y")), mapOf(Tracker.Trakt.key to SigninEntry(9, "primary"))) }
        keptWithin("vault", "key", doc) { vault.writeSealedSetting("p", "tmdbKey", null) }
        keptWithin("vault", "adopted login", """{"pin":{"t":1,"v":"h",FUTURE},FUTURE}""") { vault.adoptStremio("p", "key", JsonObject(emptyMap())) }
    }

    @Test fun theRequestsToLinkADevice() = runTest {
        val now = System.currentTimeMillis()
        fun put(doc: String) { service.docs["account:vaultlink"] = 1L to Parser.parseToJsonElement(doc.replace("FUTURE", "\"future\":{\"a\":1}")) }
        fun link() = service.docs["account:vaultlink"]?.second?.jsonObject
        put("""{"requests":{"other":{"id":"other","at":$now,FUTURE},"old":{"id":"old","at":1}},"responses":{},FUTURE}""")
        vault.requestLink("TV")
        assertEquals(setOf("", "/requests/other"), futures(link()!!))
        assertEquals(2, link()!!["requests"]!!.jsonObject.size)
        vault.cancelLink()
        assertEquals(setOf("other"), link()!!["requests"]!!.jsonObject.keys)
        // Nothing left to ask, but something that isn't ours.
        put("""{"requests":{},"responses":{},FUTURE}""")
        vault.requestLink("TV")
        vault.cancelLink()
        assertEquals(setOf(""), futures(link()!!))
        put("""{"requests":{},"responses":{}}""")
        vault.requestLink("TV")
        vault.cancelLink()
        assertEquals("an empty one goes", null, link())
    }

    @Test fun theLibraryOfAProfileWithoutStremio() = runTest {
        kept("sealed.library", "title") { vault.recordTitle("p", Meta(id = "tt1", type = "movie", name = "A"), listOf("tt1"), true) }
        kept("sealed.library", "addons") { vault.recordAddons("p", emptyList(), listOf(AddonEntry("https://a", "a", "A", 0))) }
        kept("sealed.library", "carried") { vault.recordCarried("p", emptyList(), listOf("https://a")) }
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
