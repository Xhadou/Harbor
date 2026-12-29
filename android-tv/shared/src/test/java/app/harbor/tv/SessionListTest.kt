package app.harbor.tv

import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The account's devices as Settings lists them; the Mac's devicesAreListedRenamedAndEnded and SessionsTests. */
class SessionsTest {
    private var clock = 1_798_000_000_000L
    private val service = FakeService()
    private val prefs = FakePrefs().also { it.map["harborUserId"] = "acct" }
    private val sessions = Sessions(prefs, HarborAccount(prefs, "http://127.0.0.1:9"), "Harbor 1.0.0", "Android phone", service) { clock }
    private val key = Sessions.KEY

    private fun kept() = service.docs[key]!!.second.jsonObject
    private fun entry(id: String) = kept()["sessions"]!!.jsonObject[id]!!.jsonObject
    private fun put(id: String, entry: JsonObject) {
        val all = kept()["sessions"]!!.jsonObject + (id to entry)
        service.docs[key] = service.docs[key]!!.first + 1 to JsonObject(kept() + ("sessions" to JsonObject(all)))
    }
    private suspend fun settle() = sessions.settle(service.state())

    @Test fun devicesAreListedRenamedAndEnded() = runBlocking {
        service.docs[key] = 1L to doc("""{"later":"kept","sessions":{"old":{"id":"old","name":"TV","os":"Android 9","lastSeen":${clock - 9},"x":1},"odd":"not one of ours"}}""")
        repeat(2) { assertFalse(settle()) }
        put("new", doc("""{"id":"new","name":"Tablet","lastSeen":$clock}"""))
        val list = sessions.list()
        assertEquals(listOf("Android phone", "Tablet", "TV"), list.sessions.map { it.name })
        assertEquals(listOf(true, false, false), list.sessions.map { it.current })
        assertEquals("only one that came later may be ended", listOf(false, true, false), list.sessions.map { it.endable })
        assertEquals(180, list.autoEndDays)

        sessions.rename("  Study  ")
        sessions.end(setOf("new", "old"))
        sessions.setAutoEnd(30)
        sessions.setAutoEnd(31)
        assertEquals("kept", kept()["later"]!!.jsonPrimitive.content)
        assertEquals("30", kept()["autoEndDays"].toString())
        assertNull(entry("old")["endedBy"])
        assertEquals("1", entry("old")["x"].toString())
        assertEquals("signed-out", entry("new")["endReason"]!!.jsonPrimitive.content)
        assertEquals("what can't be read is written back", JsonPrimitive("not one of ours"), kept()["sessions"]!!.jsonObject["odd"])
        val left = sessions.list()
        assertEquals(listOf("Study", "TV"), left.sessions.map { it.name })
        assertEquals(30, left.autoEndDays)
        sessions.rename(" ")
        assertEquals("Android phone", sessions.list().sessions.first().name)
    }

    @Test fun whatANewerAppAddedToThisDevicesEntryStays() = runBlocking {
        service.docs[key] = 1L to doc("""{"sessions":{"odd":[1]}}""")
        repeat(2) { assertFalse(settle()) }
        val me = sessions.list().sessions.first { it.current }.id
        val later = doc("""{"push":{"on":true,"kinds":["a",{"b":null}]}}""")
        put(me, JsonObject(entry(me) + ("later" to later)))
        clock += Sessions.HEARTBEAT_MS
        assertFalse(settle())
        assertEquals("the entry was written again", clock.toString(), entry(me)["lastSeen"].toString())
        assertEquals(later, entry(me)["later"])
        // The same when a sign-out is refused, on a rename and at the sign-out here.
        put("new", doc("""{"id":"new","name":"Tablet","lastSeen":$clock}"""))
        put(me, JsonObject(entry(me) + mapOf("endedBy" to JsonPrimitive("new"), "endReason" to JsonPrimitive("signed-out"))))
        assertFalse(settle())
        assertEquals("null", entry(me)["endedBy"].toString())
        assertEquals(later, entry(me)["later"])
        sessions.rename("Study")
        assertEquals(later, entry(me)["later"])
        sessions.announceSignOut()
        assertEquals(me, entry(me)["endedBy"]!!.jsonPrimitive.content)
        assertEquals(later, entry(me)["later"])
        assertEquals(doc("""{"odd":[1]}""")["odd"], kept()["sessions"]!!.jsonObject["odd"])
    }

    @Test fun anOlderSessionMaySignThisOneOutAndANewerMayNot() = runBlocking {
        service.docs[key] = 1L to doc("""{"sessions":{"old":{"id":"old","name":"TV","lastSeen":1}}}""")
        repeat(2) { assertFalse(settle()) }
        val me = sessions.list().sessions.first { it.current }.id
        put("new", doc("""{"id":"new","name":"Tablet","lastSeen":$clock}"""))
        put(me, JsonObject(entry(me) + mapOf("endedBy" to JsonPrimitive("new"), "endReason" to JsonPrimitive("signed-out"))))
        assertFalse(settle())
        assertEquals("null", entry(me)["endedBy"].toString())
        assertEquals(clock.toString(), entry(me)["endRefusedAt"].toString())
        put(me, JsonObject(entry(me) + mapOf("endedBy" to JsonPrimitive("old"), "endReason" to JsonPrimitive("signed-out"))))
        assertTrue(settle())
        assertNull(prefs.map["session.acct"])
    }

    @Test fun whenADeviceWasLastUsed() {
        val info = SessionInfo("a", "TV", "Harbor", "Android 9", clock, current = false, endable = true)
        val utc = TimeZone.getTimeZone("UTC")
        val day = 24 * 3_600_000L
        val today = info.seen(clock + 1_000, Locale.GERMANY, utc)
        assertTrue(today, today.contains(':'))
        assertEquals(java.text.SimpleDateFormat("EEE", Locale.GERMANY).apply { timeZone = utc }.format(java.util.Date(clock)), info.seen(clock + 2 * day, Locale.GERMANY, utc))
        val old = info.seen(clock + 30 * day, Locale.GERMANY, utc)
        assertTrue(old, old.count { it == '.' } == 2)
        assertEquals(SessionInfo.Kind.Phone, info.kind)
        assertEquals(SessionInfo.Kind.Television, info.copy(name = "Android TV").kind)
        assertEquals(SessionInfo.Kind.Laptop, info.copy(os = "macOS 26").kind)
        assertEquals(SessionInfo.Kind.Computer, info.copy(os = "Windows 11").kind)
    }
}
