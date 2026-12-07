package app.harbor.tv

import android.content.SharedPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SigninsTest {
    /** Just enough SharedPreferences for Trackers: strings, removal, all keys. */
    private class Prefs : SharedPreferences {
        val map = mutableMapOf<String, String>()
        override fun getAll(): Map<String, *> = map.toMap()
        override fun getString(key: String, defValue: String?) = map[key] ?: defValue
        override fun getStringSet(key: String, defValues: MutableSet<String>?) = defValues
        override fun getInt(key: String, defValue: Int) = defValue
        override fun getLong(key: String, defValue: Long) = defValue
        override fun getFloat(key: String, defValue: Float) = defValue
        override fun getBoolean(key: String, defValue: Boolean) = defValue
        override fun contains(key: String) = key in map
        override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
            val puts = mutableMapOf<String, String?>()
            override fun putString(key: String, value: String?) = apply { puts[key] = value }
            override fun putStringSet(key: String, values: MutableSet<String>?) = this
            override fun putInt(key: String, value: Int) = this
            override fun putLong(key: String, value: Long) = this
            override fun putFloat(key: String, value: Float) = this
            override fun putBoolean(key: String, value: Boolean) = this
            override fun remove(key: String) = apply { puts[key] = null }
            override fun clear() = this
            override fun commit(): Boolean { apply(); return true }
            override fun apply() { puts.forEach { (k, v) -> if (v == null) map.remove(k) else map[k] = v } }
        }
    }

    private val trakt = TrackerSession("acc", "ref", expiresAt = 2_000_000_000_000, username = "me")

    @Test fun macShapes() {
        val now = 1_900_000_000_000
        val back = MacSession.decode(Tracker.Trakt, MacSession.encode(Tracker.Trakt, trakt, now))
        assertEquals(trakt, back)
        assertEquals(TrackerSession("s", username = null), MacSession.decode(Tracker.Simkl, """{"accessToken":"s","username":null}"""))
        assertNull(MacSession.decode(Tracker.Trakt, """{"username":"x"}"""))
        assertNull(MacSession.decode(Tracker.Trakt, "not json"))
    }

    @Test fun newestWins() {
        val tr = Trackers(Prefs(), "test")
        val v = MacSession.encode(Tracker.Trakt, trakt)
        // Nothing here: the vault's connection is taken, nothing to send back.
        assertFalse(tr.merge(mapOf(Tracker.Trakt.key to SigninEntry(100, v))))
        assertEquals("acc", tr.session(Tracker.Trakt)?.access)
        // An older disconnect doesn't undo it; a newer one does.
        tr.merge(mapOf(Tracker.Trakt.key to SigninEntry(50, null)))
        assertEquals("acc", tr.session(Tracker.Trakt)?.access)
        tr.merge(mapOf(Tracker.Trakt.key to SigninEntry(200, null)))
        assertNull(tr.session(Tracker.Trakt))
        // Keys the TV doesn't use are left alone.
        tr.merge(mapOf("harbor.mal.session.v1" to SigninEntry(300, "x")))
        assertFalse(tr.entries().containsKey("harbor.mal.session.v1"))
    }

    @Test fun localChangesAreSent() {
        var told = 0
        val tr = Trackers(Prefs(), "test") { told++ }
        tr.merge(mapOf(Tracker.Simkl.key to SigninEntry(100, """{"accessToken":"s","username":"me"}""")))
        assertEquals(0, told)
        tr.disconnect(Tracker.Simkl)
        assertEquals(1, told)
        // The vault still has the connection: this TV's later disconnect is to be sent.
        assertTrue(tr.merge(mapOf(Tracker.Simkl.key to SigninEntry(100, """{"accessToken":"s","username":"me"}"""))))
        assertNull(tr.session(Tracker.Simkl))
    }

    @Test fun adoptsAnEarlierPerProfileConnection() {
        val prefs = Prefs()
        prefs.map["tracker.trakt.profileA"] = Parser.encodeToString(TrackerSession.serializer(), trakt)
        val tr = Trackers(prefs, "test")
        assertEquals("acc", tr.session(Tracker.Trakt)?.access)
        assertFalse(prefs.map.containsKey("tracker.trakt.profileA"))
        // Any connection in the vault is newer than the adopted one.
        tr.merge(mapOf(Tracker.Trakt.key to SigninEntry(2, null)))
        assertNull(tr.session(Tracker.Trakt))
    }
}
