package app.harbor.tv

import java.io.File
import java.math.BigInteger
import java.security.KeyFactory
import java.security.interfaces.ECPublicKey
import java.security.spec.ECPrivateKeySpec
import java.util.concurrent.TimeUnit
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** The TV's half of the phone handover, against a service kept in memory (service/src/handover.ts). */
class HandoverTest {
    private class Row(val pub: String, val ask: String, val mac: String, val key: String, var answer: JsonObject? = null)

    /** Harbor's service, as far as the TV sees it. */
    private class FakeService(val ttlMs: Long = 600_000) : Interceptor {
        val rows = mutableMapOf<String, Row>()
        val sent = mutableListOf<String>()
        val deletes = mutableListOf<Pair<String, String?>>()
        var offline = false
        private var next = 0

        @Synchronized
        override fun intercept(chain: Interceptor.Chain): Response {
            if (offline) throw java.net.ConnectException("offline")
            val r = chain.request()
            val text = r.body?.let { b -> okio.Buffer().also(b::writeTo).readUtf8() }.orEmpty()
            sent += r.url.toString() + " " + text
            val path = r.url.encodedPath
            fun reply(code: Int, body: String) = Response.Builder().request(r).protocol(Protocol.HTTP_1_1).code(code).message("")
                .body(body.toResponseBody("application/json".toMediaType())).build()
            return when {
                r.method == "POST" && path == "/tv/handover" -> {
                    val o = Json.parseToJsonElement(text).jsonObject
                    val id = "ABCDEFGHJ" + "23456789"[next++ % 8]
                    rows[id] = Row(o.s("pub"), o.s("ask"), o.s("mac"), "owner-$id")
                    reply(201, buildJsonObject { put("id", id); put("key", "owner-$id"); put("ttl", ttlMs); put("expires", System.currentTimeMillis() + ttlMs) }.toString())
                }
                r.method == "GET" && path.startsWith("/tv/handover/") -> {
                    val row = rows[path.substringAfterLast('/')] ?: return reply(404, """{"error":"not_found"}""")
                    reply(200, buildJsonObject {
                        put("pub", row.pub); put("ask", row.ask); put("mac", row.mac)
                        put("answer", row.answer ?: kotlinx.serialization.json.JsonNull)
                    }.toString())
                }
                r.method == "DELETE" && path.startsWith("/tv/handover/") -> {
                    val id = path.substringAfterLast('/')
                    deletes += id to r.header("Authorization")
                    rows.remove(id)
                    reply(200, """{"ok":true}""")
                }
                else -> reply(404, """{"error":"not_found"}""")
            }
        }

        /** What the phone posts; a late one lands even after the row went, to show the TV ignores it. */
        @Synchronized fun answer(id: String, sealed: JsonObject, tvPub: String) {
            rows.getOrPut(id) { Row(tvPub, "{}", "", "") }.answer = sealed
        }
    }

    private val vector = Json.parseToJsonElement(File("../../service/test/tv-setup-vector.json").readText()).jsonObject
    private val ask = TextAsk("Add by address", "Paste the addon's address.", listOf(AskField("url", "Address")))

    private fun setup(ttlMs: Long = 600_000): Pair<FakeService, HarborHandover> {
        val fake = FakeService(ttlMs)
        return fake to HarborHandover(OkHttpClient.Builder().addInterceptor(fake).build(), "https://h.example", pollMs = 10)
    }

    /** The phone page's half (handover-page.ts), made here with the same primitives. */
    private fun phoneSeal(id: String, tvPub: String, code: String, answer: Map<String, String>): JsonObject {
        val pair = VaultCrypto.newEcdh()
        val pub = VaultCrypto.exportPub(pair.public as ECPublicKey)
        val key = HandoverCrypto.key(pair.private, tvPub, code, id)
        val plain = JsonObject(answer.mapValues { JsonPrimitive(it.value) }).toString().toByteArray()
        val sealed = VaultCrypto.aesSeal(key, plain, HandoverCrypto.aad(id, tvPub, pub))
        return buildJsonObject { put("pub", pub); put("iv", sealed.iv); put("ct", sealed.ct) }
    }

    private fun idOf(s: HandoverSession) = s.url.substringAfter('#').substringBefore('.')
    private fun codeOf(s: HandoverSession) = s.code.replace("-", "")

    @Test fun sealsAndOpensRoundTrip() = runBlocking {
        val (fake, h) = setup()
        val s = h.open(ask)!!
        assertTrue(s.code, Regex("^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$").matches(s.code))
        val id = idOf(s)
        assertEquals("https://h.example/tv#$id.${codeOf(s)}", s.url)
        val row = fake.rows.getValue(id)
        // The code is only in the address's fragment: the service never hears it.
        assertFalse(fake.sent.any { it.contains(codeOf(s)) })
        // The phone checks the ask came from the TV showing this code before it asks anything.
        assertTrue(HandoverCrypto.askMatches(row.pub, row.ask, row.mac, codeOf(s)))
        assertFalse(HandoverCrypto.askMatches(row.pub, row.ask.replace("Address", "Password"), row.mac, codeOf(s)))
        assertEquals("text", Json.parseToJsonElement(row.ask).jsonObject.s("kind"))
        val answer = mapOf("url" to "https://addon.example/abc/manifest.json")
        fake.answer(id, phoneSeal(id, row.pub, codeOf(s), answer), row.pub)
        assertEquals(answer, s.await())
        assertEquals(listOf(id to "Bearer owner-$id"), fake.deletes)
    }

    @Test fun aTvAsksToBeSetUp() = runBlocking {
        val (fake, h) = setup()
        val s = h.open(SetupAsk("Set up your TV", "Scan this with your phone.", "Living room TV"))!!
        val row = fake.rows.getValue(idOf(s))
        assertEquals(vector.s("ask"), row.ask)
        assertTrue(HandoverCrypto.askMatches(row.pub, row.ask, row.mac, codeOf(s)))
        val answer = mapOf("kind" to "session", "token" to "t", "refresh" to "s.r", "id" to "ann", "username" to "Ann", "vault" to "")
        fake.answer(idOf(s), phoneSeal(idOf(s), row.pub, codeOf(s), answer), row.pub)
        assertEquals(answer, s.await())
    }

    /** What the service's own tests check too, so the phones, the page and this TV agree on every byte. */
    @Test fun theSharedVectorOpens() {
        val (id, code, pub) = listOf("id", "code", "tvPub").map { vector.s(it) }
        val part = vector["tvKey"]!!.jsonObject.s("d").replace('-', '+').replace('_', '/')
        val key = KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(BigInteger(1, VaultCrypto.fromBase64(part)), (VaultCrypto.importPub(pub) as ECPublicKey).params))
        assertEquals(vector.s("mac"), HandoverCrypto.askMac(pub, vector.s("ask"), code))
        val opened = HandoverCrypto.open(key, pub, code, id, vector["sealed"]!!.jsonObject)
        assertEquals(Json.parseToJsonElement(vector.s("answer")).jsonObject.mapValues { it.value.jsonPrimitive.content }, opened)
        assertNull(HandoverCrypto.open(key, pub, "K7QX4MD3", id, vector["sealed"]!!.jsonObject))
    }

    @Test fun wrongCodeRejected() = runBlocking {
        val (fake, h) = setup(ttlMs = 200)
        val s = h.open(SignInAsk("MyAnimeList", "Sign in on your phone.", "mal"))!!
        val id = idOf(s)
        val row = fake.rows.getValue(id)
        val other = generateSequence { VaultCrypto.randomCode(HandoverCrypto.CODE_LENGTH) }.first { it != codeOf(s) }
        assertFalse(HandoverCrypto.askMatches(row.pub, row.ask, row.mac, other))
        fake.answer(id, phoneSeal(id, row.pub, other, mapOf("access_token" to "x")), row.pub)
        // Never opened, so the TV waits on until the session ends.
        assertNull(s.await())
    }

    @Test fun lateAnswerIgnoredAfterCancel() = runBlocking {
        val (fake, h) = setup()
        val s = h.open(ask)!!
        val id = idOf(s)
        val row = fake.rows.getValue(id)
        val waiting = async { s.await() }
        delay(40)
        s.cancel()
        fake.answer(id, phoneSeal(id, row.pub, codeOf(s), mapOf("url" to "late")), row.pub)
        assertNull(waiting.await())
        assertNull(s.await())
        assertEquals(listOf(id to "Bearer owner-$id"), fake.deletes)
    }

    /**
     * The ask's mac is readable by anyone holding the session's id, the service included, so the
     * code behind it is stretched: PBKDF2-HMAC-SHA256, salted with the TV's key for this session.
     */
    @Test fun theMacKeyIsTheCodeStretched() {
        assertEquals(8, HandoverCrypto.CODE_LENGTH)
        assertEquals(100_000, HandoverCrypto.ROUNDS)
        val pub = VaultCrypto.exportPub(VaultCrypto.newEcdh().public as ECPublicKey)
        val code = VaultCrypto.randomCode(HandoverCrypto.CODE_LENGTH)
        val stretched = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
            .generateSecret(PBEKeySpec(code.toCharArray(), pub.toByteArray(), 100_000, 256)).encoded
        val ask = HandoverCrypto.askJson(this.ask)
        val expected = VaultCrypto.hmac(VaultCrypto.hkdf(stretched, pub.toByteArray(), "harbor-handover-mac"), "ask|$pub|$ask".toByteArray())
        assertEquals(VaultCrypto.toBase64(expected), HandoverCrypto.askMac(pub, ask, code))
        // The quick key this replaced no longer signs.
        val quick = VaultCrypto.hmac(VaultCrypto.hkdf(code.toByteArray(), pub.toByteArray(), "harbor-handover-mac"), "ask|$pub|$ask".toByteArray())
        assertFalse(HandoverCrypto.askMatches(pub, ask, VaultCrypto.toBase64(quick), code))
    }

    /** Once per session, before the code shows. Prints its time; a slow TV's CPU is several times slower. */
    @Test fun stretchingTheCodeIsQuickEnough() {
        val pub = VaultCrypto.exportPub(VaultCrypto.newEcdh().public as ECPublicKey)
        repeat(2) { HandoverCrypto.stretch(VaultCrypto.randomCode(HandoverCrypto.CODE_LENGTH), pub) }
        val times = (1..5).map {
            val code = VaultCrypto.randomCode(HandoverCrypto.CODE_LENGTH)
            val began = System.nanoTime()
            HandoverCrypto.stretch(code, pub)
            (System.nanoTime() - began) / 1_000_000.0
        }
        println("handover code stretch on this JVM: ${times.joinToString { "%.1f".format(it) }} ms")
        assertTrue("${times.min()} ms", times.min() < 1_000)
    }

    @Test fun offlineFallsBackToRemote() = runBlocking {
        val (fake, h) = setup()
        fake.offline = true
        assertNull(h.open(ask))
    }

    /** Live, the other way: the phone page's own script seals for a session this code opened. Needs node 22+. */
    @Test fun thePhonePageSealsForThisTv() = runBlocking {
        val page = File("../../service/src/handover-page.ts")
        val node = runCatching { ProcessBuilder("node", "--version").start().apply { waitFor(10, TimeUnit.SECONDS) }.exitValue() == 0 }.getOrDefault(false)
        assumeTrue("node and the service source are needed", node && page.exists())
        val (fake, h) = setup()
        val s = h.open(ask)!!
        val id = idOf(s)
        val row = fake.rows.getValue(id)
        val dir = kotlin.io.path.createTempDirectory("handover").toFile()
        File(dir, "handover-page.ts").writeText(page.readText())
        File(dir, "seal.ts").writeText(
            """
            const { PHONE_CRYPTO } = await import("./handover-page.ts");
            const c = new Function(PHONE_CRYPTO + "; return { askMatches, sealAnswer };")();
            const ok = await c.askMatches(${Json.encodeToString(JsonPrimitive.serializer(), JsonPrimitive(row.pub))}, ${Json.encodeToString(JsonPrimitive.serializer(), JsonPrimitive(row.ask))}, "${row.mac}", "${codeOf(s)}");
            if (!ok) { console.log("NOMATCH"); process.exit(0); }
            console.log(JSON.stringify(await c.sealAnswer("$id", "${codeOf(s)}", "${row.pub}", { url: "https://addon.example/é/manifest.json" })));
            """.trimIndent(),
        )
        val p = ProcessBuilder("node", "--experimental-strip-types", "--no-warnings", "seal.ts").directory(dir).redirectErrorStream(true).start()
        val out = p.inputStream.bufferedReader().readText().trim()
        p.waitFor(30, TimeUnit.SECONDS)
        dir.deleteRecursively()
        assertNotNull(out)
        fake.answer(id, Json.parseToJsonElement(out).jsonObject, row.pub)
        assertEquals(mapOf("url" to "https://addon.example/é/manifest.json"), s.await())
    }
}

private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.contentOrNull!!
