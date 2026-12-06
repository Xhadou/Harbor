package app.harbor.tv

import java.io.File
import java.security.KeyFactory
import java.security.spec.PKCS8EncodedKeySpec
import java.util.concurrent.TimeUnit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Checked against what the Mac's src/lib/profile-sync/vault-crypto.ts produced (vault-fixtures.json). */
class VaultCryptoTest {
    private val fx: JsonObject = Json.parseToJsonElement(javaClass.getResource("/vault-fixtures.json")!!.readText()).jsonObject
    private fun JsonObject.s(k: String) = this[k]!!.jsonPrimitive.content
    private fun JsonObject.o(k: String) = this[k]!!.jsonObject
    private val raw = VaultCrypto.fromBase64(fx.s("raw"))

    @Test fun base64RoundTrips() {
        for (n in 0..40) {
            val b = ByteArray(n) { (it * 37 + n).toByte() }
            assertArrayEquals(b, VaultCrypto.fromBase64(VaultCrypto.toBase64(b)))
        }
        assertEquals("aGk=", VaultCrypto.toBase64("hi".toByteArray()))
    }

    @Test fun keyIdMatches() = assertEquals(fx.s("kid"), VaultCrypto.keyIdOf(raw))

    @Test fun opensAMacVault() {
        val v = fx.o("vault"); val sealed = v.o("sealed")
        val text = VaultCrypto.openVault(raw, v.s("context"), sealed.s("kid"), sealed.s("iv"), sealed.s("ct"))
        assertEquals(v["payload"], Json.parseToJsonElement(text!!))
        // Bound to the profile: another context does not open it.
        assertNull(VaultCrypto.openVault(raw, "acct-123|OTHER", sealed.s("kid"), sealed.s("iv"), sealed.s("ct")))
    }

    @Test fun opensAPackedSection() {
        val v = fx.o("packed"); val sealed = v.o("sealed")
        val text = VaultCrypto.openVault(raw, v.s("context"), sealed.s("kid"), sealed.s("iv"), sealed.s("ct"))!!
        val z = Json.parseToJsonElement(text).jsonObject.s("z")
        assertEquals(v["payload"], Json.parseToJsonElement(VaultCrypto.gunzip(VaultCrypto.fromBase64(z))))
    }

    @Test fun unwrapsWithTheRecoveryKey() {
        val r = fx.o("recovery"); val w = r.o("wrap")
        val code = VaultCrypto.formatCode(r.s("code")).lowercase()
        val normalized = VaultCrypto.normalizeCode(code, VaultCrypto.RECOVERY_CODE_LENGTH)!!
        val got = VaultCrypto.unwrapWithRecovery(w.s("kid"), w.s("salt"), w.s("iv"), w.s("ct"), normalized, fx.s("account"))
        assertArrayEquals(raw, got)
        val wrong = normalized.reversed()
        assertNull(VaultCrypto.unwrapWithRecovery(w.s("kid"), w.s("salt"), w.s("iv"), w.s("ct"), wrong, fx.s("account")))
    }

    @Test fun opensALinkAnswerFromAMac() {
        val l = fx.o("link"); val req = l.o("request"); val res = l.o("response")
        val priv = KeyFactory.getInstance("EC").generatePrivate(PKCS8EncodedKeySpec(VaultCrypto.fromBase64(l.s("pkcs8"))))
        val pending = VaultCrypto.linkRequestWith(l.s("code"), req.s("id"), priv, req.s("pub"), req.s("name"), req["at"]!!.jsonPrimitive.long)
        assertEquals(req.s("mac"), pending.request.mac)
        val got = VaultCrypto.openLinkResponse(pending, res.s("id"), res.s("pub"), res.s("iv"), res.s("ct"), res["at"]!!.jsonPrimitive.long, res.s("mac"))
        assertArrayEquals(raw, got)
        // A response under another code is refused.
        val other = VaultCrypto.linkRequestWith(VaultCrypto.randomCode(16), req.s("id"), priv, req.s("pub"), req.s("name"), req["at"]!!.jsonPrimitive.long)
        assertNull(VaultCrypto.openLinkResponse(other, res.s("id"), res.s("pub"), res.s("iv"), res.s("ct"), res["at"]!!.jsonPrimitive.long, res.s("mac")))
    }

    /** The other way round, live: the Mac's TypeScript accepts a request this code made and answers it. Needs node 22+. */
    @Test fun aMacAnswersThisRequest() {
        val ts = File("../../src/lib/profile-sync/vault-crypto.ts")
        val node = runCatching { ProcessBuilder("node", "--version").start().apply { waitFor(10, TimeUnit.SECONDS) }.exitValue() == 0 }.getOrDefault(false)
        assumeTrue("node and the Mac source are needed", node && ts.exists())
        val dir = kotlin.io.path.createTempDirectory("vault").toFile()
        File(dir, "vault-crypto.ts").writeText(
            ts.readText().replace("""import { getSecret, setSecret } from "@/lib/secret-store";""", "const getSecret = (_k: string): string | null => null; const setSecret = (_k: string, _v: string | null) => {};"),
        )
        val pending = VaultCrypto.createLinkRequest("Test TV")
        val r = pending.request
        File(dir, "answer.ts").writeText(
            """
            const v = await import("./vault-crypto.ts");
            const request = { id: "${r.id}", pub: "${r.pub}", name: "${r.name}", at: ${r.at}, mac: "${r.mac}" };
            if (!(await v.linkRequestMatches(request, "${pending.code}"))) { console.log("NOMATCH"); process.exit(0); }
            console.log(JSON.stringify(await v.answerLinkRequest(request, "${pending.code}", v.fromBase64("${fx.s("raw")}"))));
            """.trimIndent(),
        )
        val p = ProcessBuilder("node", "--experimental-strip-types", "--no-warnings", "answer.ts").directory(dir).redirectErrorStream(true).start()
        val out = p.inputStream.bufferedReader().readText().trim()
        p.waitFor(30, TimeUnit.SECONDS)
        assertNotNull(out)
        val res = Json.parseToJsonElement(out).jsonObject
        val got = VaultCrypto.openLinkResponse(pending, res.s("id"), res.s("pub"), res.s("iv"), res.s("ct"), res["at"]!!.jsonPrimitive.long, res.s("mac"))
        assertArrayEquals(raw, got)
        dir.deleteRecursively()
    }
}
