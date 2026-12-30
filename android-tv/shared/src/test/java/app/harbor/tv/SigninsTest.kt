package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.builtins.serializer
import okhttp3.Request
import okio.Buffer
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
        val simkl = TrackerSession("acc", "ref", expiresAt = 2_000_000_000_000, username = "me")
        assertEquals(simkl, MacSession.decode(Tracker.Simkl, MacSession.encode(Tracker.Simkl, simkl, now)))
        // Tokens from before this fork had its own Simkl app.
        assertNull(MacSession.decode(Tracker.Simkl, """{"accessToken":"s","username":null}"""))
        assertNull(MacSession.decode(Tracker.Trakt, """{"username":"x"}"""))
        // Tokens from before this fork had its own Trakt app.
        assertNull(MacSession.decode(Tracker.Trakt, """{"accessToken":"a","refreshToken":"r","createdAt":1,"expiresIn":2}"""))
        assertNull(MacSession.decode(Tracker.Trakt, "not json"))
    }

    @Test fun aMalConnectionMustBelongToThisBuildsApp() {
        val mal = TrackerSession("acc", "ref", expiresAt = 9_000, username = "me")
        val ours = MacSession.encode(Tracker.Mal, mal, 0, malApp = "ours")
        assertEquals(mal, MacSession.decode(Tracker.Mal, ours, malApp = "ours"))
        // Another MyAnimeList app's tokens can't be renewed with ours.
        assertNull(MacSession.decode(Tracker.Mal, ours, malApp = "theirs"))
        assertNull(MacSession.decode(Tracker.Mal, """{"accessToken":"a","refreshToken":"r","createdAt":1,"expiresAt":9,"userName":"me"}""", malApp = "ours"))
        // A build given no client id uses no connection at all.
        assertNull(MacSession.decode(Tracker.Mal, MacSession.encode(Tracker.Mal, mal, 0, malApp = ""), malApp = ""))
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
        // One this app doesn't use stays in the vault: nothing of it lies on the device.
        val more = listOf("harbor.letterboxd.session.v1", "harbor.iptv.playlists.v1", "harbor.sports.api-sports.v1")
        val incoming = (more + "harbor.other.v1").associateWith { SigninEntry(300, "made-up") }
        val prefs = Prefs()
        val tv = Trackers(prefs, "test", { "me" })
        tv.merge("me", incoming, emptyMap())
        assertTrue(more.none { it in tv.entries("me") })
        assertFalse(prefs.all.values.any { "made-up" in it.toString() })
        // An app that keeps every one has them for the primary role; what isn't a sign-in is left alone.
        val phone = Trackers(Prefs(), "test", { "me" }, kept = signinItems)
        phone.merge("me", incoming, emptyMap())
        assertTrue(more.all { phone.entries("me")[it]?.v == "made-up" })
        assertFalse("harbor.other.v1" in phone.entries("me"))
        phone.handOver("me", "next", emptySet())
        assertTrue(more.all { phone.entries("next")[it]?.v == "made-up" && phone.entries("me")[it]?.v == null })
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
        val earlier = MacSession.encode(Tracker.Simkl, TrackerSession("s", "r", expiresAt = 5))
        prefs.map["signins"] = """{"${Tracker.Simkl.key}":{"t":9,"v":${Parser.encodeToString(String.serializer(), earlier)}}}"""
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

    // ------------------------------------------------------------ Simkl's sign-in

    private class Sent(val path: String, val token: String?, val form: String)

    private val sent = mutableListOf<Sent>()
    private val told = mutableListOf<String>()

    private fun simklTrackers(answer: (Sent) -> Pair<Int, String>) = Trackers(Prefs(), "test", { "me" }, { r: Request ->
        val body = r.body?.let { b -> Buffer().also { b.writeTo(it) }.readUtf8() } ?: ""
        val s = Sent(r.url.encodedPath, r.header("Authorization")?.removePrefix("Bearer "), body)
        sent += s
        answer(s)
    }) { told += it }

    private fun connected(tr: Trackers, access: String = "access-1", expiresIn: Long = 7 * DAY): TrackerSession {
        val s = TrackerSession(access, "refresh-1", expiresAt = System.currentTimeMillis() + expiresIn, username = "me")
        tr.save("me", Tracker.Simkl, s)
        told.clear()
        return s
    }

    private fun tokens(access: String, scope: String = "media:read media:write") =
        200 to """{"access_token":"$access","refresh_token":"refresh-1","expires_in":604800,"token_type":"Bearer","scope":"$scope"}"""

    @Test fun simklConnectsWithACodeThatMayReadAndWrite() = runTest {
        var asked = 0
        val tr = simklTrackers {
            when (it.path) {
                "/oauth2/device" -> 200 to """{"device_code":"device","user_code":"ABCD-EFGH","verification_uri":"https://simkl.com/pin","expires_in":900,"interval":5}"""
                "/oauth2/token" -> if (++asked < 3) 400 to """{"error":"authorization_pending"}""" else tokens("access-1")
                else -> 200 to """{"user":{"name":"me"}}"""
            }
        }
        val code = tr.deviceCode(Tracker.Simkl)
        assertEquals("ABCD-EFGH", code.userCode)
        assertEquals("simkl.com/pin", code.url)
        assertTrue(sent[0].form, "scope=media%3Aread%20media%3Awrite" in sent[0].form)
        assertNull(tr.await("me", code))
        assertTrue(sent[1].form, "device_code=device" in sent[1].form && "grant-type%3Adevice_code" in sent[1].form)
        val s = tr.session("me", Tracker.Simkl)!!
        assertEquals(listOf("access-1", "refresh-1", "me"), listOf(s.access, s.refresh, s.username))
        assertTrue(s.expiresAt > System.currentTimeMillis() + 6 * DAY)
    }

    @Test fun anAnswerThatSaysNothingIsNoAnswer() = runTest {
        for (t in listOf(Tracker.Trakt, Tracker.Simkl)) for (body in listOf("", " ", "<html>Sign in to this network</html>", "{\"error\":\"busy\"}", "[{")) {
            val tr = Trackers(Prefs(), "test", { "me" }, { 200 to body })
            tr.save("me", t, TrackerSession("a", "r", expiresAt = System.currentTimeMillis() + 30 * DAY))
            assertNull("${t.label}: $body", tr.places("me", t))
        }
        val tr = Trackers(Prefs(), "test", { "me" }, { 200 to "[]" })
        tr.save("me", Tracker.Trakt, TrackerSession("a", "r", expiresAt = System.currentTimeMillis() + 30 * DAY))
        assertEquals(emptyList<TrackerPlace>(), tr.places("me", Tracker.Trakt))
    }

    @Test fun simklRefusesAReadOnlyGrant() = runTest {
        val tr = simklTrackers { tokens("access-1", scope = "media:read") }
        val why = tr.await("me", DeviceCode(Tracker.Simkl, "ABCD-EFGH", "simkl.com/pin", "device", 1, System.currentTimeMillis() + 60_000))
        assertTrue(why != null)
        assertNull(tr.session("me", Tracker.Simkl))
    }

    @Test fun simklRenewsATokenInItsLastDayFirst() = runTest {
        val tr = simklTrackers { if (it.path == "/oauth2/token") tokens("access-2") else 201 to "{}" }
        val s = connected(tr, expiresIn = DAY / 2)
        assertEquals(201, tr.simklPost("me", s, "/scrobble/start", buildJsonObject { }))
        assertEquals(listOf("/oauth2/token" to null, "/scrobble/start" to "access-2"), sent.map { it.path to it.token })
        assertEquals("access-2", tr.session("me", Tracker.Simkl)?.access)
        assertEquals("me", tr.session("me", Tracker.Simkl)?.username)
        assertEquals(listOf("me"), told)
    }

    @Test fun simklRenewsOnceWhenRefused() = runTest {
        val tr = simklTrackers { if (it.path == "/oauth2/token") tokens("access-2") else (if (it.token == "access-2") 201 else 401) to "{}" }
        assertEquals(201, tr.simklPost("me", connected(tr), "/scrobble/stop", buildJsonObject { }))
        assertEquals(1, sent.count { it.path == "/oauth2/token" })
    }

    @Test fun simklUsesATokenTheMacAlreadyRenewed() = runTest {
        val tr = simklTrackers { (if (it.token == "from-the-mac") 201 else 401) to "{}" }
        val old = connected(tr)
        connected(tr, access = "from-the-mac")
        assertEquals(201, tr.simklPost("me", old, "/scrobble/stop", buildJsonObject { }))
        assertEquals(0, sent.count { it.path == "/oauth2/token" })
    }

    @Test fun aSpentSimklGrantIsClearedHereOnly() = runTest {
        val tr = simklTrackers { if (it.path == "/oauth2/token") 400 to """{"error":"invalid_grant"}""" else 401 to "{}" }
        assertEquals(401, tr.simklPost("me", connected(tr), "/scrobble/stop", buildJsonObject { }))
        assertNull(tr.session("me", Tracker.Simkl))
        assertEquals(emptyList<String>(), told)
    }

    @Test fun aSimklRenewalThatCouldNotBeMadeKeepsTheConnection() = runTest {
        val tr = simklTrackers { (if (it.path == "/oauth2/token") 502 else 401) to "{}" }
        assertEquals(401, tr.simklPost("me", connected(tr), "/scrobble/stop", buildJsonObject { }))
        assertEquals("access-1", tr.session("me", Tracker.Simkl)?.access)
    }

    private companion object {
        const val DAY = 24L * 3600 * 1000
    }
}
