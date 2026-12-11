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
        // Tokens from before this fork had its own Trakt app.
        assertNull(MacSession.decode(Tracker.Trakt, """{"accessToken":"a","refreshToken":"r","createdAt":1,"expiresIn":2}"""))
        assertNull(MacSession.decode(Tracker.Trakt, "not json"))
    }

    private val v = MacSession.encode(Tracker.Trakt, trakt)

    @Test fun newestWins() {
        val tr = Trackers(Prefs(), "test", { "me" })
        // Nothing here: the vault's connection is taken, nothing to send back.
        assertFalse(tr.merge("me", mapOf(Tracker.Trakt.key to SigninEntry(100, v)), emptyMap()))
        assertEquals("acc", tr.session("me", Tracker.Trakt)?.access)
        // An older disconnect doesn't undo it; a newer one does.
        tr.merge("me", mapOf(Tracker.Trakt.key to SigninEntry(50, null)), emptyMap())
        assertEquals("acc", tr.session("me", Tracker.Trakt)?.access)
        tr.merge("me", mapOf(Tracker.Trakt.key to SigninEntry(200, null)), emptyMap())
        assertNull(tr.session("me", Tracker.Trakt))
        // Keys the TV doesn't use are left alone.
        tr.merge("me", mapOf("harbor.letterboxd.session.v1" to SigninEntry(300, "x")), emptyMap())
        assertFalse(tr.entries("me").containsKey("harbor.letterboxd.session.v1"))
    }

    @Test fun eachProfileUsesItsOwnOrThePrimarys() {
        val tr = Trackers(Prefs(), "test", { "me" })
        tr.merge("me", mapOf(Tracker.Trakt.key to SigninEntry(100, v)), emptyMap())
        // No choice yet: the primary's, as for profiles from before choices.
        assertEquals("acc", tr.session("kid", Tracker.Trakt)?.access)
        tr.merge("kid", emptyMap(), mapOf(Tracker.Trakt.key to SigninEntry(5, "own")))
        assertNull(tr.session("kid", Tracker.Trakt))
        // An older choice doesn't undo a newer one.
        tr.merge("kid", emptyMap(), mapOf(Tracker.Trakt.key to SigninEntry(4, "primary")))
        assertEquals("own", tr.source("kid", Tracker.Trakt.key))
        // The primary always uses its own; choices also cover the keys typed on the Mac.
        assertEquals("own", tr.source("me", Tracker.Trakt.key))
        tr.merge("kid", emptyMap(), mapOf("tmdbKey" to SigninEntry(6, "own")))
        assertEquals("own", tr.source("kid", "tmdbKey"))
    }

    @Test fun aBorrowedConnectionIsntTheProfilesToEnd() {
        val tr = Trackers(Prefs(), "test", { "me" })
        tr.merge("me", mapOf(Tracker.Trakt.key to SigninEntry(100, v)), emptyMap())
        tr.disconnect("kid", Tracker.Trakt)
        assertEquals("acc", tr.session("me", Tracker.Trakt)?.access)
    }

    @Test fun localChangesAreSentForTheirProfile() {
        val told = mutableListOf<String>()
        val tr = Trackers(Prefs(), "test", { "me" }) { told += it }
        tr.merge("kid", mapOf(Tracker.Simkl.key to SigninEntry(100, """{"accessToken":"s","username":"me"}""")), mapOf(Tracker.Simkl.key to SigninEntry(100, "own")))
        assertEquals(emptyList<String>(), told)
        tr.disconnect("kid", Tracker.Simkl)
        assertEquals(listOf("kid"), told)
        // The vault still has the connection: this TV's later disconnect is to be sent.
        assertTrue(tr.merge("kid", mapOf(Tracker.Simkl.key to SigninEntry(100, """{"accessToken":"s","username":"me"}""")), emptyMap()))
        assertNull(tr.session("kid", Tracker.Simkl))
        tr.setSource("kid", Tracker.Simkl.key, "primary")
        assertEquals(listOf("kid", "kid"), told)
    }

    @Test fun adoptsEarlierConnections() {
        val prefs = Prefs()
        prefs.map["tracker.trakt.kid"] = Parser.encodeToString(TrackerSession.serializer(), trakt)
        prefs.map["signins"] = """{"${Tracker.Simkl.key}":{"t":9,"v":"{\"accessToken\":\"s\",\"username\":null}"}}"""
        val tr = Trackers(prefs, "test", { "me" })
        tr.merge("kid", emptyMap(), mapOf(Tracker.Trakt.key to SigninEntry(5, "own")))
        assertEquals("acc", tr.session("kid", Tracker.Trakt)?.access)
        assertEquals("s", tr.session("me", Tracker.Simkl)?.access)
        assertFalse(prefs.map.containsKey("tracker.trakt.kid"))
        assertFalse(prefs.map.containsKey("signins"))
        // Any connection in the vault is newer than an adopted one.
        tr.merge("kid", mapOf(Tracker.Trakt.key to SigninEntry(2, null)), emptyMap())
        assertNull(tr.session("kid", Tracker.Trakt))
    }
}
