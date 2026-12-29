package app.harbor.tv

import java.security.MessageDigest
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PinsTest {
    private val prefs = FakePrefs()
    private var clock = 1_800_000_000_000L
    private val pins = PinStore(prefs) { clock }
    private val guard = PinGuard(prefs) { clock }

    @Test fun aPinSetOnTheMacOpensTheProfileHereAndItsRemovalToo() {
        pins.take("mum", SharedPin(5, pinHash("1234")))
        assertTrue(pins.has("mum"))
        assertTrue(pins.check("mum", "1234"))
        assertFalse(pins.check("mum", "0000"))
        pins.take("mum", SharedPin(6, null))
        assertFalse(pins.has("mum"))
        // An older document pulled late brings nothing back.
        pins.take("mum", SharedPin(5, pinHash("1234")))
        assertFalse(pins.has("mum"))
    }

    @Test fun aChangeMadeHereIsNewerThanWhatItReplaces() {
        pins.take("mum", SharedPin(clock + 50, pinHash("1234")))
        pins.clear("mum")
        assertEquals(SharedPin(clock + 51, null), pins.entry("mum"))
        pins.set("mum", "4321")
        assertTrue(pins.entry("mum")!!.newerThan(SharedPin(clock + 51, null)))
        assertTrue(pins.check("mum", "4321"))
    }

    @Test fun aPinFromBeforePinsTravelledStillOpensItsProfileAndTravelsOnceTyped() {
        prefs.map["pin.mum"] = MessageDigest.getInstance("SHA-256").digest("harbor-tv|mum|1234".toByteArray()).joinToString("") { "%02x".format(it) }
        assertTrue(pins.has("mum"))
        assertNull("nothing to send yet", pins.entry("mum"))
        assertFalse(pins.check("mum", "0000"))
        assertTrue(pins.check("mum", "1234"))
        assertEquals(SharedPin(clock, pinHash("1234")), pins.entry("mum"))
        assertFalse("pin.mum" in prefs.map)
    }

    @Test fun theAccountsPinReplacesTheOneOnlyThisTvHad() {
        prefs.map["pin.mum"] = "whatever"
        pins.take("mum", SharedPin(1, pinHash("1234")))
        assertTrue(pins.check("mum", "1234"))
    }

    @Test fun theVaultCarriesItAsTheMacReadsIt() {
        val pin = SharedPin(5, "abc")
        assertEquals("""{"t":5,"v":"abc"}""", pin.json().toString())
        assertEquals("""{"t":6,"v":null}""", SharedPin(6, null).json().toString())
        assertEquals(pin, SharedPin.of(Parser.parseToJsonElement("""{"pin":{"t":5,"v":"abc"}}"""), "pin"))
        assertNull(SharedPin.of(Parser.parseToJsonElement("{}"), "pin"))
    }

    @Test fun wrongTriesWaitLongerAndLonger() {
        fun wrong() = guard.guard("mum", false) { false }
        repeat(4) { wrong() }
        assertEquals(0, guard.waitMs("mum", false))
        wrong()
        assertEquals(30_000, guard.waitMs("mum", false))
        assertFalse("not even looked at", guard.guard("mum", false) { error("asked while waiting") })
        assertEquals("the parent PIN is counted apart", 0, guard.waitMs("mum", true))
        clock += 30_000
        wrong()
        assertEquals(60_000, guard.waitMs("mum", false))
        repeat(80) { clock += 900_000; wrong() }
        assertEquals("a quarter of an hour at most", 900_000, guard.waitMs("mum", false))
        clock -= 86_400_000
        assertEquals("the clock set back", 900_000, guard.waitMs("mum", false))
        clock += 900_000
        assertTrue(guard.guard("mum", false) { true })
        wrong()
        assertEquals(0, guard.waitMs("mum", false))
    }

    @Test fun aForgottenPinTakesItsTriesWithIt() {
        repeat(6) { guard.guard("kid", false) { false }; guard.guard("kid", true) { false } }
        guard.forget("kid", parent = true)
        assertEquals(0, guard.waitMs("kid", true))
        assertEquals("its other PIN still waits", 30_000, guard.waitMs("kid", false))
    }

    @Test fun aForgottenParentPinComesOffInTheVaultAndNothingElseDoes() = runTest {
        prefs.map["harborUserId"] = "acct"
        val raw = ByteArray(32) { (it * 7 + 3).toByte() }
        prefs.map["vaultKey.acct"] = VaultCrypto.toBase64(raw)
        val service = FakeService()
        val vault = Vault(prefs, HarborAccount(prefs), service)
        assertTrue("none to take off", vault.clearParentPin("kid", clock))
        assertTrue(service.writes.isEmpty())
        // As the Mac sealed it, with a clock ahead of this TV's.
        val set = kotlinx.serialization.json.buildJsonObject { put("parentPin", SharedPin(clock + 50, pinHash("1234")).json()) }
        service.docs["kid:vault"] = 1L to kotlinx.serialization.json.JsonObject(
            VaultCrypto.sealVault(raw, "acct|kid", set.toString())
                .mapValues { (_, v) -> if (v is Int) kotlinx.serialization.json.JsonPrimitive(v) else kotlinx.serialization.json.JsonPrimitive(v.toString()) },
        )
        assertTrue(vault.writePin("kid", SharedPin(clock, pinHash("9999"))))
        assertEquals(pinHash("1234"), vault.parentPin("kid"))
        assertTrue(vault.clearParentPin("kid", clock))
        assertNull(vault.parentPin("kid"))
        val sealed = service.docs["kid:vault"]!!.second as kotlinx.serialization.json.JsonObject
        fun f(k: String) = (sealed[k] as kotlinx.serialization.json.JsonPrimitive).content
        val plain = VaultCrypto.openVault(raw, "acct|kid", f("kid"), f("iv"), f("ct"))!!
        assertEquals("newer than the one it takes off", clock + 51, SharedPin.of(Parser.parseToJsonElement(plain), "parentPin")!!.t)
        assertEquals("the child's own PIN stays", pinHash("9999"), vault.pin("kid")!!.hash)
    }

    @Test fun aWaitIsSaidInWords() {
        assertEquals("30 seconds", waitText(29_500))
        assertEquals("1 second", waitText(200))
        assertEquals("1 minute", waitText(60_000))
        assertEquals("2 minutes", waitText(61_000))
    }
}
