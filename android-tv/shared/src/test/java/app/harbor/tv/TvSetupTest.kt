package app.harbor.tv

import java.io.File
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPair
import java.security.interfaces.ECPublicKey
import java.security.spec.ECPrivateKeySpec
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The phone's half of setting a TV up, against a TV and a service kept here (service/src/handover.ts, auth.ts). */
class TvSetupTest {
    private val fixture = Parser.parseToJsonElement(File("../../service/test/tv-setup-vector.json").readText()).jsonObject
    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content

    /** One of the fixture's key pairs: its numbers are base64url. */
    private fun pair(name: String): KeyPair {
        val k = fixture[name]!!.jsonObject
        fun bytes(of: String) = VaultCrypto.fromBase64(k.s(of).replace('-', '+').replace('_', '/') + "=")
        val pub = VaultCrypto.importPub(VaultCrypto.toBase64(byteArrayOf(4) + bytes("x") + bytes("y"))) as ECPublicKey
        return KeyPair(pub, KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(BigInteger(1, bytes("d")), pub.params)))
    }

    // ------------------------------------------------------------ the fixture

    @Test fun `the fixture's ask is the TV's`() {
        val f = fixture
        assertTrue(HandoverCrypto.askMatches(f.s("tvPub"), f.s("ask"), f.s("mac"), f.s("code")))
        assertFalse(HandoverCrypto.askMatches(f.s("tvPub"), f.s("ask"), f.s("mac"), "K7QX4MD3"))
        assertFalse(HandoverCrypto.askMatches(f.s("tvPub"), f.s("ask").replace("Living", "Another"), f.s("mac"), f.s("code")))
    }

    @Test fun `the fixture's answer opens, and is sealed the same here`() {
        val f = fixture
        val opened = HandoverCrypto.open(pair("tvKey").private, f.s("tvPub"), f.s("code"), f.s("id"), f["sealed"]!!.jsonObject)
        assertEquals(Parser.parseToJsonElement(f.s("answer")).jsonObject.mapValues { it.value.jsonPrimitive.content }, opened)
        val sealed = HandoverCrypto.seal(f.s("id"), f.s("code"), f.s("tvPub"), f.s("answer"), pair("phoneKey"), VaultCrypto.fromBase64(f["sealed"]!!.jsonObject.s("iv")))
        assertEquals(f["sealed"], sealed)
        val session = HarborAccount.DeviceSession("test-token", "test-sid.test-secret", "test-account", "tester")
        assertEquals(f.s("answer"), session.answer(ByteArray(32) { it.toByte() }))
    }

    @Test fun `each answer has a key and an iv of its own`() {
        val f = fixture
        val (a, b) = List(2) { HandoverCrypto.seal(f.s("id"), f.s("code"), f.s("tvPub"), f.s("answer")) }
        assertNotEquals(a["pub"], b["pub"])
        assertNotEquals(a["iv"], b["iv"])
        assertEquals("tester", HandoverCrypto.open(pair("tvKey").private, f.s("tvPub"), f.s("code"), f.s("id"), b)?.get("username"))
    }

    // ------------------------------------------------------------ the code

    @Test fun `a TV's code is read from both addresses`() {
        val code = TvCode("ABCDEFGH23", "K7QX4MD2")
        assertEquals(code, TvCode.of(fixture.s("link")))
        assertEquals(code, TvCode.of(fixture.s("url"), "https://harbor.example"))
        assertEquals(code, TvCode.of(" harbor://tv/ABCDEFGH23.k7qx-4md2\n"))
        assertEquals(code, TvCode.of("loaf://tv/ABCDEFGH23.K7QX4MD2"))
        assertEquals(code, TvCode.of("$HARBOR_SERVICE/tv#ABCDEFGH23.K7QX4MD2"))
        assertEquals("K7QX-4MD2", code.shown)
    }

    @Test fun `nothing else is one`() {
        for (text in listOf(
            "", "https://example.com", fixture.s("url"), "harbor://tv/", "harbor://tv/ABCDEFGH23", "harbor://tv/ABCDEFGH23.", "harbor://tv/ABCDEFGH2.K7QX4MD2",
            "harbor://tv/ABCDEFGH23.K7QX4MD", "harbor://tv/ABCDEFGH23.K7QX4MD0", "harbor://tv/abcdefgh23.K7QX4MD2", "harbor://tv/ABCDEFGH23.K7QX4MD2.X",
            "harbor://detail/movie/tt1", "$HARBOR_SERVICE.evil.example/tv#ABCDEFGH23.K7QX4MD2", "$HARBOR_SERVICE/tv/../ABCDEFGH23.K7QX4MD2", "http://harbor-service.foreverwillin1.workers.dev/tv#ABCDEFGH23.K7QX4MD2",
        )) assertNull(text, TvCode.of(text))
    }

    // ------------------------------------------------------------ with a service

    /** The service and the TV behind it. */
    private inner class Service : Dispatcher() {
        val tv = VaultCrypto.newEcdh()
        val pub = VaultCrypto.exportPub(tv.public as ECPublicKey)
        val code = TvCode("ABCDEFGH23", "K7QX4MD2")
        var ask = """{"kind":"setup","title":"Set up your TV","hint":"…","device":"Living room TV"}"""
        var signedWith = code.code
        var left = 600_000L
        /** What the ask, a new session and the answer are met with; 0: the connection breaks. */
        var asks = 200
        val sessions = ArrayDeque<Int>()
        val answers = ArrayDeque<Int>()
        var keeps: JsonObject? = null
        var made = 0
        var account = "acct"
        val seen = mutableListOf<String>()
        val ended = mutableListOf<String>()

        @Synchronized override fun dispatch(request: RecordedRequest): MockResponse {
            val path = request.path!!
            seen += "${request.method} $path"
            val auth = request.getHeader("Authorization")
            fun reply(code: Int, body: JsonObject = buildJsonObject { put("error", "no") }) =
                if (code == 0) MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)
                else MockResponse().setResponseCode(code).setHeader("Date", "Wed, 30 Dec 2026 12:00:00 GMT").setBody(body.toString())
            return when (path) {
                "/tv/handover/${code.id}" -> if (asks != 200) reply(asks) else reply(200, buildJsonObject {
                    put("pub", pub); put("ask", ask); put("mac", HandoverCrypto.askMac(pub, ask, signedWith)); put("expires", 1_798_632_000_000 + left)
                })
                "/identity/api/session" -> {
                    if (auth != "Bearer access") return reply(401)
                    assertEquals("sid.secret", Parser.parseToJsonElement(request.body.readUtf8()).jsonObject.s("refresh"))
                    val code = sessions.removeFirstOrNull() ?: 201
                    if (code != 201) return reply(code)
                    made++
                    reply(201, buildJsonObject {
                        put("token", "tv-$made"); put("refresh", "tv.$made")
                        put("user", buildJsonObject { put("id", account); put("username", "ann") })
                    })
                }
                "/identity/api/token/refresh" -> reply(200, buildJsonObject { put("token", "access"); put("refresh", "sid.next") })
                "/tv/handover/${code.id}/answer" -> {
                    val code = answers.removeFirstOrNull() ?: 200
                    if (code == 200 || code == 0) keeps = Parser.parseToJsonElement(request.body.readUtf8()).jsonObject
                    reply(code)
                }
                "/auth/logout" -> { ended += auth.orEmpty(); reply(200) }
                else -> reply(404)
            }
        }

        /** What the TV reads. */
        fun opened() = keeps?.let { HandoverCrypto.open(tv.private, pub, code.code, code.id, it) }
    }

    private val service = Service()
    private val server = MockWebServer().apply { dispatcher = service; start() }
    private val prefs = FakePrefs().apply { map += mapOf("harborToken" to "access", "harborRefresh" to "sid.secret", "harborUser" to "ann", "harborUserId" to "acct") }
    private val base get() = server.url("/").toString().trimEnd('/')
    private val setup by lazy { TvSetup(Vault(prefs, HarborAccount(prefs, base), FakeService()), base) }
    private fun look(code: TvCode = service.code) = runBlocking { setup.look(code) }
    private fun ready() = (look() as TvLook.Ready).tv
    private fun TvAsk.sent() = runBlocking { send() }

    @After fun close() = server.shutdown()

    @Test fun `the TV is given a session of its own and the vault key`() {
        prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { 7 })
        val tv = ready()
        assertEquals("Living room TV", tv.device)
        assertFalse(tv.ended)
        // Looking sends nothing and makes nothing.
        assertEquals(listOf("GET /tv/handover/ABCDEFGH23"), service.seen)
        assertEquals(TvSent.Done, tv.sent())
        assertEquals(mapOf("kind" to "session", "token" to "tv-1", "refresh" to "tv.1", "id" to "acct", "username" to "ann", "vault" to VaultCrypto.toBase64(ByteArray(32) { 7 })), service.opened())
        // This phone's own session is what it was, and the TV's stays when the sheet is closed.
        assertEquals("access" to "sid.secret", prefs.map["harborToken"] to prefs.map["harborRefresh"])
        runBlocking { tv.giveUp() }
        assertEquals(emptyList<String>(), service.ended)
        // The code never reaches the service.
        assertFalse(service.seen.any { service.code.code in it })
    }

    @Test fun `without the vault key the TV signs in and asks for it itself`() {
        assertEquals(TvSent.Done, ready().sent())
        assertEquals("", service.opened()?.get("vault"))
    }

    @Test fun `an access token that ran out is renewed`() {
        prefs.map["harborToken"] = "old"
        assertEquals(TvSent.Done, ready().sent())
        assertEquals("sid.next", prefs.map["harborRefresh"])
        assertEquals(1, service.made)
    }

    @Test fun `what looking can find`() {
        service.signedWith = "K7QX4MD3"
        assertEquals("signed with another code", TvLook.Foreign, look())
        service.signedWith = service.code.code
        for (kind in listOf("text", "signin")) {
            service.ask = """{"kind":"$kind","title":"t","hint":"h","fields":[],"service":"mal"}"""
            assertEquals(TvLook.Page("$base/tv#ABCDEFGH23.K7QX4MD2"), look())
        }
        for (other in listOf("""{"kind":"dance","title":"t","hint":"h"}""", """{"kind":"setup","title":"t","hint":"h"}""", """{"kind":"setup","device":" "}""", """{"kind":3}""", "[]", "no")) {
            service.ask = other
            assertEquals(other, TvLook.Refused, look())
        }
        for ((code, found) in listOf(404 to TvLook.Ended, 429 to TvLook.Refused, 500 to TvLook.Refused, 0 to TvLook.Unreachable)) {
            service.asks = code
            assertEquals("$code", found, look())
        }
    }

    @Test fun `a TV's name is one short line`() {
        service.ask = """{"kind":"setup","device":" Living\n\n room\u202e\u0007 TV ${"x".repeat(200)}"}"""
        val name = ready().device
        assertTrue(name, name.startsWith("Living room TV xx"))
        assertEquals(60, name.length)
    }

    @Test fun `why there is no session for it`() {
        for ((code, said) in listOf(429 to TvSent.Refused, 404 to TvSent.Refused, 500 to TvSent.Refused, 0 to TvSent.Unreachable)) {
            service.sessions += code
            // A broken connection is tried again by OkHttp itself.
            if (code == 0) service.sessions += 0
            assertEquals("$code", said, ready().sent())
            service.sessions.clear()
        }
        assertNull(service.keeps)
    }

    @Test fun `the session is used again when only the sending failed`() {
        val tv = ready()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest) =
                if (request.path!!.endsWith("/answer")) MockResponse().setResponseCode(503) else service.dispatch(request)
        }
        assertEquals(TvSent.Refused, tv.sent())
        server.dispatcher = service
        assertEquals(TvSent.Done, tv.sent())
        assertEquals(1, service.made)
        assertEquals("tv-1", service.opened()?.get("token"))
        runBlocking { tv.giveUp() }
        assertEquals(emptyList<String>(), service.ended)
    }

    @Test fun `a session that was never sent is ended with its own token`() {
        service.answers += 500
        val tv = ready()
        assertEquals(TvSent.Refused, tv.sent())
        runBlocking { tv.giveUp(); tv.giveUp() }
        assertEquals(listOf("Bearer tv-1"), service.ended)
    }

    @Test fun `a code that ended while it was asked leaves nothing behind`() {
        service.answers += 404
        assertEquals(TvSent.Ended, ready().sent())
        assertEquals(listOf("Bearer tv-1"), service.ended)
        service.left = -1
        val late = ready()
        assertTrue(late.ended)
        assertEquals(TvSent.Ended, late.sent())
        assertEquals("no session for a code that is over", 1, service.made)
    }

    @Test fun `an answer that arrived although its reply was lost is not taken back`() {
        service.answers += listOf(0, 404)
        val tv = ready()
        assertEquals(TvSent.Unreachable, tv.sent())
        // The TV has it and closed the ask.
        assertEquals(TvSent.Done, tv.sent())
        assertEquals(1, service.made)
        assertEquals(emptyList<String>(), service.ended)
    }

    @Test fun `another account's session isn't sent`() {
        service.account = "other"
        assertEquals(TvSent.Refused, ready().sent())
        assertNull(service.keeps)
        assertEquals(listOf("Bearer tv-1"), service.ended)
    }
}
