package app.harbor.phone

import android.content.SharedPreferences
import app.harbor.phone.base.DoorPins
import app.harbor.phone.base.FingerDoor
import app.harbor.phone.base.FingerKeys
import app.harbor.phone.base.FingerLock
import app.harbor.phone.base.SettingsDoor
import app.harbor.tv.Capability
import app.harbor.tv.Permissions
import app.harbor.tv.PinGuard
import app.harbor.tv.SecondaryPrivileges
import app.harbor.tv.SettingsTopic
import app.harbor.tv.SharedPin
import app.harbor.tv.TvProfile
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Text in memory, standing in for the app's own notes. */
class MemoryNotes(val held: MutableMap<String, Any?> = linkedMapOf()) : SharedPreferences {
    override fun getAll(): MutableMap<String, *> = held.toMutableMap()
    override fun getString(key: String?, defValue: String?) = held[key] as String? ?: defValue
    override fun getStringSet(key: String?, defValues: MutableSet<String>?) = defValues
    override fun getInt(key: String?, defValue: Int) = defValue
    override fun getLong(key: String?, defValue: Long) = defValue
    override fun getFloat(key: String?, defValue: Float) = defValue
    override fun getBoolean(key: String?, defValue: Boolean) = defValue
    override fun contains(key: String?) = key in held
    override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
    override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
    override fun edit() = object : SharedPreferences.Editor {
        private val todo = mutableListOf<() -> Unit>()
        override fun putString(key: String?, value: String?) = apply { todo += { held[key!!] = value } }
        override fun putStringSet(key: String?, values: MutableSet<String>?) = error("text only")
        override fun putInt(key: String?, value: Int) = error("text only")
        override fun putLong(key: String?, value: Long) = error("text only")
        override fun putFloat(key: String?, value: Float) = error("text only")
        override fun putBoolean(key: String?, value: Boolean) = error("text only")
        override fun remove(key: String?) = apply { todo += { held.remove(key) } }
        override fun clear() = apply { todo.add(0) { held.clear() } }
        override fun commit(): Boolean { todo.forEach { it() }; return true }
        override fun apply() { commit() }
    }
}

class FingerDoorTest {
    private class Keys : FingerKeys {
        override val kept = linkedMapOf<String, Long>()
        var enrolled = 0
        private val made = HashMap<String, Int>()
        override fun keep(id: String, stamp: Long): Boolean { kept[id] = stamp; made[id] = enrolled; return true }
        override fun lock(id: String) = if (id in kept && made[id] == enrolled) FingerLock(null) else null
        override fun open(id: String, lock: FingerLock) = kept[id]
        override fun drop(id: String) { kept.remove(id) }
        override fun clear() = kept.clear()
    }

    private class Pins(private val guard: PinGuard) : DoorPins {
        val set = HashMap<String, SharedPin>()
        override fun entry(id: String) = set[id]
        override fun waitMs(id: String) = guard.waitMs(id, false)
        override fun forgetTries(id: String) = guard.forget(id, false)
    }

    private var now = 1_000_000L
    private val guard = PinGuard(MemoryNotes()) { now }
    private val keys = Keys()
    private val pins = Pins(guard)
    private val notes = MemoryNotes()
    private val door = FingerDoor(keys, pins, notes)
    private val ann = TvProfile("a", "Ann", null, "#336699", true)
    private val kim = TvProfile("k", "Kim", null, "#336699", false, kid = true)

    private suspend fun opens(p: TvProfile, finger: Boolean = true) = door.opens(p) { finger }

    @Test fun `a finger opens only what its PIN was typed for here`() = runBlocking {
        pins.set["a"] = SharedPin(5, "hash")
        assertFalse(opens(ann))
        assertFalse(door.allow(ann, null))
        // The PIN that was typed is not the one there is by now.
        assertFalse(door.allow(ann, 4))
        assertTrue(keys.kept.isEmpty())
        assertTrue(door.allow(ann, 5))
        assertTrue(door.isOn(ann))
        assertFalse(opens(ann, finger = false))
        assertTrue(opens(ann))
    }

    @Test fun `a PIN that changes or goes takes the finger with it`() = runBlocking {
        pins.set["a"] = SharedPin(5, "hash"); door.allow(ann, 5)
        pins.set["a"] = SharedPin(9, "other")
        assertFalse(door.isOn(ann)); assertFalse(opens(ann))
        door.settle(listOf(ann), true, out = false)
        assertTrue(keys.kept.isEmpty())
        // The old one set again later is a new one too.
        pins.set["a"] = SharedPin(12, "hash")
        assertFalse(door.isOn(ann))
        door.allow(ann, 12)
        pins.set["a"] = SharedPin(13, null)
        assertNull(door.stamp(ann)); assertFalse(opens(ann))
    }

    @Test fun `a PIN changed while the finger was looked at is not opened by it`() = runBlocking {
        pins.set["a"] = SharedPin(5, "hash"); door.allow(ann, 5)
        assertFalse(door.opens(ann) { pins.set["a"] = SharedPin(6, "new"); true })
        assertTrue(keys.kept.isEmpty())
    }

    @Test fun `no finger stands in for a child's PIN`() = runBlocking {
        pins.set["k"] = SharedPin(5, "hash")
        assertNull(door.stamp(kim)); assertFalse(door.allow(kim, 5)); assertFalse(opens(kim))
        assertTrue(keys.kept.isEmpty())
    }

    @Test fun `another finger on the phone ends it`() = runBlocking {
        pins.set["a"] = SharedPin(5, "hash"); door.allow(ann, 5)
        keys.enrolled++
        assertFalse(opens(ann)); assertFalse(door.isOn(ann))
    }

    @Test fun `it goes with its profile and with the account`() = runBlocking {
        val ben = ann.copy(syncId = "b", isPrimary = false)
        pins.set["a"] = SharedPin(5, "hash"); pins.set["b"] = SharedPin(6, "hash")
        door.allow(ann, 5); door.allow(ben, 6)
        // The profiles have still to come: nothing is known to be gone.
        door.settle(emptyList(), true, out = false)
        assertEquals(setOf("a", "b"), keys.kept.keys)
        door.settle(listOf(ann), true, out = false)
        assertEquals(setOf("a"), keys.kept.keys)
        door.settle(emptyList(), false, out = false)
        assertTrue(keys.kept.isEmpty()); assertFalse(door.isOn(ann))
    }

    @Test fun `signing out takes it at once, though the account stands a little longer`() = runBlocking {
        pins.set["a"] = SharedPin(5, "hash"); door.allow(ann, 5)
        door.settle(emptyList(), signedIn = true, out = true)
        assertTrue(keys.kept.isEmpty())
        // The same account is back with the same PIN: it is typed again first.
        door.settle(listOf(ann), signedIn = true, out = false)
        assertFalse(door.isOn(ann)); assertFalse(opens(ann))
    }

    @Test fun `it is offered once`() {
        assertTrue(door.asksFirst(ann)); assertFalse(door.asksFirst(ann))
        assertFalse(FingerDoor(keys, pins, notes).asksFirst(ann))
        door.settle(emptyList(), false, out = false)
        assertTrue(door.asksFirst(ann))
    }

    @Test fun `a wrong PIN waits, and a finger with it`() = runBlocking {
        pins.set["a"] = SharedPin(5, "hash"); door.allow(ann, 5)
        repeat(4) { assertFalse(guard.guard("a", false) { false }) }
        assertEquals(0, guard.waitMs("a", false))
        guard.guard("a", false) { false }
        assertEquals(30_000, guard.waitMs("a", false))
        // Not even the right one is looked at meanwhile.
        assertFalse(guard.guard("a", false) { error("asked while it waits") })
        assertFalse(opens(ann)); assertTrue(door.isOn(ann))
        now += 30_000
        guard.guard("a", false) { false }
        assertEquals(60_000, guard.waitMs("a", false))
        now += 60_000
        assertTrue(opens(ann))
        // It counts as the PIN: the tries start over.
        guard.guard("a", false) { false }
        assertEquals(0, guard.waitMs("a", false))
    }

    @Test fun `a child can't reach Settings`() {
        assertEquals(SettingsDoor.Shut, SettingsDoor.of(kim, false)); assertEquals(SettingsDoor.Shut, SettingsDoor.of(kim, true))
        assertEquals(SettingsDoor.Shut, SettingsDoor.of(null, false))
        assertEquals(SettingsDoor.Pin, SettingsDoor.of(ann, true)); assertEquals(SettingsDoor.Open, SettingsDoor.of(ann, false))
        val all = SecondaryPrivileges.from(null)
        for (c in Capability.entries) assertFalse(c.name, Permissions.allows(kim, all, c))
        for (t in SettingsTopic.entries) assertFalse(t.name, Permissions.topicShown(kim, all, t))
    }
}
