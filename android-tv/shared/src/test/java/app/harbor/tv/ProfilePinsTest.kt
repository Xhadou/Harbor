package app.harbor.tv

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** A child's one PIN kept as two, and what reaches the vaults of it (kid-pin.ts). */
class ProfilePinsTest {
    private var clock = 1_000L
    private val service = FakeService()
    private val vault = openVault(service)
    private val prefs = FakePrefs()
    private val store = PinStore(prefs) { clock }
    private val pins = ProfilePins(store, PinGuard(prefs) { clock }, vault)
    private val grown = TvProfile("g", "Ann", null, "#000", isPrimary = true, shareWith = null)
    private val child = grown.copy(syncId = "c", name = "Cy", isPrimary = false, kid = true)

    @Test fun aGrownUpsPinIsItsOwn() = runBlocking {
        assertFalse(pins.hasAny(grown))
        pins.set(grown, "1234")
        assertTrue(pins.has(grown) && !pins.hasParent(grown))
        assertTrue(pins.send(listOf(grown, child)))
        assertEquals(pinHash("1234"), vault.pin("g")?.hash)
        assertNull(vault.sharedParentPin("g"))
        assertEquals(PinAnswer.Wrong, pins.prove(grown, "0000"))
        assertEquals(PinAnswer.Right, pins.prove(grown, "1234"))
        service.writes.clear()
        assertTrue(pins.send(listOf(grown, child)))
        assertTrue("nothing has changed since", service.writes.isEmpty())
    }

    @Test fun aChildsPinHoldsItAndOpensItWhereThatWasAsked() = runBlocking {
        pins.set(child, "1234")
        assertTrue(pins.hasParent(child) && !pins.has(child))
        pins.setOpens(child, true)
        assertTrue(pins.has(child))
        assertTrue(pins.send(listOf(child)))
        assertEquals(pinHash("1234"), vault.pin("c")?.hash)
        assertEquals(pinHash("1234"), vault.sharedParentPin("c")?.hash)
        // Changed, both follow.
        clock++
        pins.set(child, "4321")
        assertTrue(pins.send(listOf(child)))
        assertEquals(pinHash("4321"), vault.pin("c")?.hash)
        assertEquals(PinAnswer.Right, pins.prove(child, "4321"))
        pins.setOpens(child, false)
        assertFalse(pins.has(child))
        assertTrue(pins.hasParent(child))
        clock++
        pins.clear(child)
        assertFalse(pins.hasAny(child))
        assertTrue(pins.send(listOf(child)))
        assertNull(vault.sharedParentPin("c")?.hash)
        assertNull(vault.pin("c")?.hash)
    }

    @Test fun onesFromBeforeItWasAChildsAreTheParentsToo() {
        pins.set(child.copy(kid = false), "1234")
        assertTrue(pins.hasParent(child))
        assertEquals(PinAnswer.Right, pins.prove(child, "1234"))
        pins.setOpens(child, false)
        assertTrue("it still holds the profile", pins.hasParent(child))
        assertFalse(pins.has(child))
    }

    @Test fun anotherDevicesNewerPinCountsHere() = runBlocking {
        pins.set(child, "1234")
        assertTrue(vault.writeKidPins("c", SharedPin(clock + 50, pinHash("9999")), null))
        assertEquals(PinAnswer.Right, pins.prove(child, "9999"))
        assertTrue(pins.send(listOf(child)))
        assertEquals("the older one is not sent over it", pinHash("9999"), vault.sharedParentPin("c")?.hash)
        // One set here after that is newer still, whatever this device's clock says.
        pins.set(child, "1111")
        assertTrue(pins.send(listOf(child)))
        assertEquals(pinHash("1111"), vault.sharedParentPin("c")?.hash)
    }

    @Test fun wrongTriesHaveToWait() {
        pins.set(grown, "1234")
        repeat(4) { assertEquals(PinAnswer.Wrong, pins.prove(grown, "0000")) }
        assertTrue(pins.prove(grown, "0000") is PinAnswer.Wait)
        assertTrue("the right one waits too", pins.prove(grown, "1234") is PinAnswer.Wait)
    }

    @Test fun aHashIsNotSaidInALog() = assertFalse(SharedPin(1, pinHash("1234")).toString().contains(pinHash("1234")))
}
