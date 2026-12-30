package app.harbor.tv

import java.io.File
import java.net.HttpURLConnection
import java.net.Socket
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Runs a script beside the Mac's vault-crypto.ts, as `v`; null without node or the Mac's source. */
internal fun macVault(script: String): String? {
    val ts = File("../../src/lib/profile-sync/vault-crypto.ts")
    val node = runCatching { ProcessBuilder("node", "--version").start().apply { waitFor(10, TimeUnit.SECONDS) }.exitValue() == 0 }.getOrDefault(false)
    if (!node || !ts.exists()) return null
    val dir = kotlin.io.path.createTempDirectory("vault").toFile()
    try {
        File(dir, "vault-crypto.ts").writeText(
            ts.readText().replace("""import { getSecret, setSecret } from "@/lib/secret-store";""", "const getSecret = (_k: string): string | null => null; const setSecret = (_k: string, _v: string | null) => {};"),
        )
        File(dir, "run.ts").writeText("const v = await import(\"./vault-crypto.ts\");\n$script")
        val p = ProcessBuilder("node", "--experimental-strip-types", "--no-warnings", "run.ts").directory(dir).redirectErrorStream(true).start()
        val out = p.inputStream.bufferedReader().readText().trim()
        p.waitFor(30, TimeUnit.SECONDS)
        return out
    } finally { dir.deleteRecursively() }
}

class VaultKeysTest {
    private val raw = ByteArray(32) { it.toByte() }
    private val service = FakeService()

    private fun vault(key: ByteArray?, docs: SyncDocs = service): Vault {
        val prefs = FakePrefs()
        prefs.map["harborUserId"] = "acct"
        key?.let { prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(it) }
        return Vault(prefs, HarborAccount(prefs, "http://127.0.0.1:9"), docs)
    }

    private fun keys(old: ByteArray = ByteArray(32) { 1 }, code: String = VaultCrypto.randomCode(24)) =
        JsonObject(vaultKeysDoc(raw, old, "acct", code) + ("later" to JsonPrimitive("kept")))

    private fun part(name: String) = (service.docs["account:vaultkeys"]!!.second as JsonObject)[name] as? JsonObject
    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content

    @Test fun aNewDeviceIsHandedTheKeyByItsCode() = runBlocking {
        service.docs["account:vaultkeys"] = 1L to keys()
        val holder = vault(raw)
        holder.ingest(service.state())
        val stranger = vault(null)
        stranger.ingest(service.state())
        assertEquals(VaultStatus.Locked, stranger.status())
        val code = stranger.requestLink("New phone")
        assertNull(holder.approveLink("ABCD-EFGH-JKLM-NPQR"))
        assertNull(holder.approveLink("not a code"))
        assertFalse(stranger.checkLink())
        assertNull("a device without the key has none to give", vault(null).also { it.ingest(service.state()) }.approveLink(code))
        assertEquals("New phone", holder.approveLink(VaultCrypto.formatCode(code).lowercase()))
        assertTrue(stranger.checkLink())
        assertEquals(VaultStatus.Ready, stranger.status())
        assertNull("nothing is left of it", service.docs["account:vaultlink"])
    }

    @Test fun aMacOpensWhatThisDeviceAnswers() {
        // The Mac asks, this answers, the Mac opens.
        val asked = macVault("const p = await v.createLinkRequest(\"Mac\"); console.log(JSON.stringify({ code: p.code, request: p.request }));")
        assumeTrue("node and the Mac source are needed", asked != null)
        val o = Parser.parseToJsonElement(asked!!).jsonObject
        val r = o["request"]!!.jsonObject
        val request = VaultCrypto.LinkRequest(r.s("id"), r.s("pub"), r.s("name"), r.s("at").toLong(), r.s("mac"))
        assertTrue(VaultCrypto.matches(request, o.s("code")))
        assertFalse(VaultCrypto.matches(VaultCrypto.LinkRequest(r.s("id"), r.s("pub"), "Other", r.s("at").toLong(), r.s("mac")), o.s("code")))
        // Its key pair is gone with that run: one made here in the same shape is answered, and the Mac's own code opens it.
        val pending = VaultCrypto.createLinkRequest("Mac")
        val a = VaultCrypto.answer(pending.request, pending.code, raw, System.currentTimeMillis())!!
        val pkcs8 = VaultCrypto.toBase64(pending.privateKey.encoded)
        val q = pending.request
        val out = macVault(
            """
            const privateKey = await crypto.subtle.importKey("pkcs8", v.fromBase64("$pkcs8"), { name: "ECDH", namedCurve: "P-256" }, false, ["deriveBits"]);
            const request = { id: "${q.id}", pub: "${q.pub}", name: "${q.name}", at: ${q.at}, mac: "${q.mac}" };
            const response = { id: "${a.id}", pub: "${a.pub}", iv: "${a.iv}", ct: "${a.ct}", mac: "${a.mac}", at: ${a.at} };
            const raw = await v.openLinkResponse(response, request, privateKey, "${pending.code}");
            console.log(raw ? v.toBase64(raw) : "REFUSED");
            """.trimIndent(),
        )
        assertEquals(VaultCrypto.toBase64(raw), out)
    }

    @Test fun aNewRecoveryKeyReplacesTheOldOneForEveryDevice() = runBlocking {
        val old = VaultCrypto.randomCode(24)
        service.docs["account:vaultkeys"] = 3L to keys(code = old)
        val holder = vault(raw)
        holder.ingest(service.state())
        val password = part("password")
        val code = holder.newRecoveryKey()!!
        assertEquals("the password's lock and what isn't known stay", password, part("password"))
        assertEquals("kept", (service.docs["account:vaultkeys"]!!.second as JsonObject)["later"]!!.jsonPrimitive.contentOrNull)
        val stranger = vault(null)
        stranger.ingest(service.state())
        assertNull(stranger.newRecoveryKey())
        assertFalse(stranger.unlockWithRecovery(old))
        assertTrue(stranger.unlockWithRecovery(VaultCrypto.formatCode(code)))
        val w = part("recovery")!!
        val out = macVault(
            """
            const raw = await v.unwrapWithRecovery({ v: ${w.s("v")}, kid: "${w.s("kid")}", salt: "${w.s("salt")}", iv: "${w.s("iv")}", ct: "${w.s("ct")}" }, "$code", "acct");
            console.log(raw ? v.toBase64(raw) : "REFUSED");
            """.trimIndent(),
        )
        if (out != null) assertEquals(VaultCrypto.toBase64(raw), out)
    }

    /** Takes a write, and then the connection goes. */
    private class LosesTheAnswer(val service: FakeService, var lands: Boolean = true) : SyncDocs {
        var times = 1
        override suspend fun state() = service.state()
        override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? {
            if (times-- <= 0) return service.push(key, baseRev, value)
            if (lands) service.push(key, baseRev, value)
            throw networkFailure()
        }
    }

    @Test fun aRecoveryKeyThatLandedIsShownThoughTheAnswerWasLost() = runBlocking {
        service.docs["account:vaultkeys"] = 3L to keys()
        val holder = vault(raw, LosesTheAnswer(service))
        holder.ingest(service.state())
        val code = holder.newRecoveryKey()!!
        val stranger = vault(null).also { it.ingest(service.state()) }
        assertTrue(stranger.unlockWithRecovery(code))
        // One that never got there is a failure like any other.
        val away = vault(raw, LosesTheAnswer(service, lands = false)).also { it.ingest(service.state()) }
        assertEquals("network", (runCatching { away.newRecoveryKey() }.exceptionOrNull() as HarborException).code)
        assertTrue("and the key there still opens it", vault(null).also { it.ingest(service.state()) }.unlockWithRecovery(code))
    }

    @Test fun aNewRecoveryKeysLockIsToldBeforeItGoesOut() = runBlocking {
        service.docs["account:vaultkeys"] = 3L to keys()
        val told = mutableListOf<String>()
        val holder = vault(raw, object : SyncDocs {
            override suspend fun state() = service.state()
            override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? {
                assertEquals((value as JsonObject)["recovery"]!!.jsonObject.s("ct"), told.last())
                throw networkFailure()
            }
        })
        holder.ingest(service.state())
        val before = holder.recoverySeal
        assertEquals(part("recovery")!!.s("ct"), before)
        assertTrue(runCatching { holder.newRecoveryKey { told += it } }.isFailure)
        assertEquals("it never got there", before, holder.recoverySeal)
        val lands = vault(raw).also { it.ingest(service.state()) }
        lands.newRecoveryKey { told += it }
        assertEquals(told.last(), lands.recoverySeal)
        assertEquals(2, told.size)
        service.docs.clear()
        val first = vault(null)
        first.setUp { told += it }
        assertEquals(told.last(), first.recoverySeal)
    }

    @Test fun aVaultThatWasSetUpIsKeptThoughTheAnswerWasLost() = runBlocking {
        val first = vault(null, LosesTheAnswer(service))
        val code = first.setUp()!!
        assertEquals(VaultStatus.Ready, first.status())
        assertTrue(vault(null).also { it.ingest(service.state()) }.unlockWithRecovery(code))
    }

    /** Another account signs in while the key is on its way. */
    @Test fun aKeyIsNeverKeptForAnotherAccount() = runBlocking {
        service.docs["account:vaultkeys"] = 3L to keys()
        val prefs = FakePrefs()
        prefs.map["harborUserId"] = "acct"
        prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(raw)
        val v = Vault(prefs, HarborAccount(prefs, "http://127.0.0.1:9"), object : SyncDocs {
            override suspend fun state() = service.state()
            override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? =
                service.push(key, baseRev, value).also { prefs.map["harborUserId"] = "next" }
        })
        v.ingest(service.state())
        val before = prefs.map["vaultDocs"]
        v.newRecoveryKey()
        assertEquals(before, prefs.map["vaultDocs"])
        service.docs.clear()
        prefs.map["harborUserId"] = "acct"
        v.setUp()
        assertFalse(prefs.map.containsKey("vaultKey.next"))
    }

    @Test fun aKeyThatIsNoLongerTheAccountsMakesNoRecoveryKey() = runBlocking {
        service.docs["account:vaultkeys"] = 3L to keys()
        val holder = vault(raw)
        holder.ingest(service.state())
        val theirs = vaultKeysDoc(ByteArray(32) { 9 }, ByteArray(32) { 1 }, "acct", VaultCrypto.randomCode(24))
        service.docs["account:vaultkeys"] = 4L to theirs
        assertNull(holder.newRecoveryKey())
        assertEquals(theirs, service.docs["account:vaultkeys"]!!.second)
    }

    @Test fun theFirstDeviceSetsTheVaultUpAndTheNextIsTurnedAway() = runBlocking {
        val first = vault(null)
        first.rememberPasswordKey(ByteArray(32) { 2 })
        val code = first.setUp()!!
        assertEquals(VaultStatus.Ready, first.status())
        val next = vault(null)
        assertNull(next.setUp())
        next.rememberPasswordKey(ByteArray(32) { 2 })
        next.ingest(service.state())
        assertEquals(VaultStatus.Ready, next.status())
        assertTrue(vault(null).also { it.ingest(service.state()) }.unlockWithRecovery(code))
    }

    /** The device that still holds the key locks it with the new password, and another opens it with that. */
    @Test fun aResetPasswordOpensTheKeyAgain() = runBlocking {
        val new = ByteArray(32) { 2 }
        service.docs["account:vaultkeys"] = 4L to keys()
        val recovery = part("recovery")
        val stranger = vault(null)
        stranger.rememberPasswordKey(new)
        stranger.ingest(service.state())
        stranger.settlePassword(service.state())
        assertEquals(VaultStatus.Locked, stranger.status())
        assertTrue(service.writes.isEmpty())
        val holder = vault(raw)
        holder.rememberPasswordKey(new)
        holder.ingest(service.state())
        holder.settlePassword(service.state())
        assertEquals(listOf("account:vaultkeys"), service.writes)
        assertEquals(recovery, part("recovery"))
        stranger.ingest(service.state())
        assertEquals(VaultStatus.Ready, stranger.status())
        holder.settlePassword(service.state())
        assertEquals("once it is locked with this password there is nothing more to write", 1, service.writes.size)
        val w = part("password")!!
        val out = macVault(
            """
            const raw = await v.unwrapWithPassword({ v: ${w.s("v")}, kid: "${w.s("kid")}", iv: "${w.s("iv")}", ct: "${w.s("ct")}" }, v.fromBase64("${VaultCrypto.toBase64(new)}"), "acct");
            console.log(raw ? v.toBase64(raw) : "REFUSED");
            """.trimIndent(),
        )
        if (out != null) assertEquals(VaultCrypto.toBase64(raw), out)
    }

    @Test fun onlyTheLoginMeantIsTakenOut() = runBlocking {
        val v = vault(raw)
        v.writeStremio("a", "one", buildJsonObject { put("email", "x@example.test") })
        v.writeSealedSetting("a", "tmdbKey", "k")
        v.clearStremio("a", "another")
        assertEquals("one", v.stremioKey("a"))
        assertTrue(v.clearStremio("a", "one"))
        assertNull(v.stremioKey("a"))
        assertEquals("k", v.sealedSetting("a", "tmdbKey"))
    }

    @Test fun aChildsPinsAreSealedUnlessChangedLater() = runBlocking {
        val v = vault(raw)
        assertTrue(v.writeKidPins("k", SharedPin(5, pinHash("1111")), SharedPin(5, pinHash("1111"))))
        assertTrue(v.writeKidPins("k", SharedPin(4, null), SharedPin(6, null)))
        assertEquals(pinHash("1111"), v.parentPin("k"))
        assertEquals(5L, v.sharedParentPin("k")?.t)
        assertNull(v.pin("k")?.hash)
    }
}

class RecoverTest {
    private val sent = mutableListOf<JsonObject>()

    private fun account(prefs: FakePrefs, upgrade: Boolean = false, block: suspend (HarborAccount) -> Unit) = MockWebServer().use { server ->
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val body = Parser.parseToJsonElement(request.body.readUtf8()).jsonObject
                sent += body
                fun say(code: Int, text: String) = MockResponse().setResponseCode(code).setBody(text)
                return when {
                    request.path != "/identity/api/recover" -> say(404, "")
                    body["recoveryCode"]?.jsonPrimitive?.content != "ABCDEFGHIJKLMNOPQRST" -> say(401, """{"error":"recovery_invalid"}""")
                    upgrade && "password" !in body -> say(409, """{"error":"password_upgrade"}""")
                    else -> say(200, """{"token":"t","refresh":"r","user":{"id":"acct-1","username":"Sam"},"recoveryCode":"NEW"}""")
                }
            }
        }
        runBlocking { block(HarborAccount(prefs, server.url("/").toString().trimEnd('/'))) }
    }

    @Test fun aNewPasswordSignsInAndGivesANewKeyWithoutBeingSent() = account(FakePrefs()) { harbor ->
        val made = harbor.recover("sam", "ABCDEFGHIJKLMNOPQRST", "brand new pw")
        assertEquals("NEW", made.recoveryCode)
        assertArrayEquals(passwordKeys("sam", "brand new pw").wrapKey, made.wrapKey)
        assertTrue(harbor.signedIn && harbor.username == "Sam")
        assertNull(sent.single()["password"])
        assertEquals(passwordKeys("sam", "brand new pw").authKey, sent.single()["authKey"]!!.jsonPrimitive.content)
    }

    @Test fun aWrongKeyLeavesNobodySignedIn() = account(FakePrefs()) { harbor ->
        val e = runCatching { harbor.recover("sam", "WRONG", "brand new pw") }.exceptionOrNull()
        assertEquals("That username and recovery key don't match.", e?.message)
        assertFalse(harbor.signedIn)
    }

    /** The server took the new password, and its answer never came. */
    @Test fun aResetWhoseAnswerWasLostStillSignsIn() = MockWebServer().use { server ->
        var lost = 1
        var signIns = 0
        var used = false
        val right = passwordKeys("sam", "brand new pw").authKey
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val body = Parser.parseToJsonElement(request.body.readUtf8()).jsonObject
                fun say(code: Int, text: String) = MockResponse().setResponseCode(code).setBody(text)
                if (request.path == "/identity/api/login") {
                    signIns++
                    if (signIns < lost) return say(503, "")
                    return if (used && body["authKey"]!!.jsonPrimitive.content == right) say(200, """{"token":"t","refresh":"r","user":{"id":"acct-1","username":"Sam"}}""")
                    else say(401, """{"error":"bad_credentials"}""")
                }
                if (used) return say(401, """{"error":"recovery_invalid"}""")
                used = true
                return say(502, "")
            }
        }
        val api = server.url("/").toString().trimEnd('/')
        runBlocking {
            val harbor = HarborAccount(FakePrefs(), api)
            val made = harbor.recover("sam", "ABCDEFGHIJKLMNOPQRST", "brand new pw")
            assertNull("its next key is not known", made.recoveryCode)
            assertTrue(harbor.signedIn)
            // The sign-in after it fails as well: trying again gets in, though the key is used up.
            lost = 2; signIns = 0; used = false
            val again = HarborAccount(FakePrefs(), api)
            assertTrue(runCatching { again.recover("sam", "ABCDEFGHIJKLMNOPQRST", "brand new pw") }.isFailure)
            assertFalse(again.signedIn)
            again.recover("sam", "ABCDEFGHIJKLMNOPQRST", "brand new pw")
            assertTrue(again.signedIn)
            // A wrong key is still a wrong key.
            assertEquals("recovery_invalid", (runCatching { HarborAccount(FakePrefs(), api).recover("sam", "WRONG", "brand new pw") }.exceptionOrNull() as HarborException).code)
        }
    }

    @Test fun thePasswordIsSentOnlyWhereTheServerAsksForIt() = account(FakePrefs(), upgrade = true) { harbor ->
        harbor.recover("sam", "ABCDEFGHIJKLMNOPQRST", "brand new pw")
        assertEquals(listOf(null, "brand new pw"), sent.map { it["password"]?.jsonPrimitive?.content })
    }
}

class RecoveryKeyBlocksTest {
    private var k = RecoveryKeyBlocks()
    private fun type(i: Int, text: String): Int? = k.typed(i, text).also { k = it.first }.second

    @Test fun typingFillsABlockAndGoesOn() {
        assertNull(type(0, "ab-c"))
        assertEquals("ABC", k.blocks[0])
        assertEquals(1, type(0, "abc12"))
        assertNull(type(3, "zzzzz"))
        assertFalse(k.isWhole)
        // Blocks that are full already are passed over.
        assertEquals(2, type(1, "fghij"))
        assertEquals(2, type(0, "xyz12"))
    }

    @Test fun aWholeKeyGoesInFromTheStartWhereverItIsPasted() {
        assertEquals(3, type(2, " abcde-fghij-klmno-pqrst\n"))
        assertEquals("ABCDEFGHIJKLMNOPQRST", k.text)
        assertTrue(k.isWhole)
    }

    @Test fun partOfAKeyRunsOnFromItsBlock() {
        assertEquals(0, type(1, "fghijkl"))
        assertEquals(listOf("", "FGHIJ", "KL", ""), k.blocks)
        val (next, at) = k.paste("abcde fgh")
        assertEquals(1, at)
        assertEquals(listOf("ABCDE", "FGH", "", ""), next.blocks)
    }
}

class StremioReturnTest {
    private fun key(head: String) = (StremioReturn.read(head) as? StremioReturn.Request.Key)?.key

    @Test fun theKeyIsReadHoweverItIsNamed() {
        assertEquals("abc/1=", key("GET /cb?key=abc%2F1%3D HTTP/1.1\r\nHost: 127.0.0.1:1\r\n\r\n"))
        assertEquals("k+1", key("GET /cb?x=1&authKey=k+1 HTTP/1.1\r\n\r\n"))
        assertEquals(StremioReturn.Request.Empty, StremioReturn.read("GET /cb?key= HTTP/1.1\r\n\r\n"))
        for (other in listOf("GET /favicon.ico HTTP/1.1\r\n\r\n", "POST /cb?key=a HTTP/1.1\r\n\r\n", "")) assertEquals(StremioReturn.Request.Other, StremioReturn.read(other))
        assertFalse(StremioReturn.read("GET /cb?key=secret HTTP/1.1").toString().contains("secret"))
        assertFalse(StremioReturn.answer(StremioReturn.Request.Key("secret")).contains("secret"))
    }

    @Test fun theBrowserBringsTheKeyBack() = runBlocking {
        var idle: Socket? = null
        val key = StremioBrowser.key(limitMs = 5_000) { page ->
            withContext(Dispatchers.IO) {
                val back = okhttp3.HttpUrl.Companion.run { page.toHttpUrl() }.queryParameter("appCallback")!!
                // A connection a browser opens ahead of time says nothing; it holds nobody up.
                idle = Socket("127.0.0.1", URL(back).port)
                val stray = URL(back.replace("/cb", "/favicon.ico")).openConnection() as HttpURLConnection
                assertEquals(404, stray.responseCode)
                val c = URL("$back?key=abc").openConnection() as HttpURLConnection
                assertEquals(200, c.responseCode)
            }
        }
        assertEquals("abc", key)
        idle?.close()
        val late = runCatching { StremioBrowser.key(limitMs = 50) {} }.exceptionOrNull()
        assertTrue(late is StremioBrowser.Failed && late.tookTooLong)
        assertNotNull(late)
    }
}
