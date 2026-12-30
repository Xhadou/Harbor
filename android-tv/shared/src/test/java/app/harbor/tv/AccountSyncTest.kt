package app.harbor.tv

import java.io.IOException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** The line under "Sync now": what is said is what is so. */
class AccountSyncTest {
    private val service = FakeService()
    private var away = false
    private val vault = openVault(object : SyncDocs by service {
        override suspend fun state() = if (away) throw IOException() else service.state()
    })
    private val prefs = FakePrefs()
    private val store = PinStore(prefs)
    private val pins = ProfilePins(store, PinGuard(prefs), vault)
    private val all = listOf(TvProfile("g", "Ann", null, "#000", isPrimary = true, shareWith = null))
    private val sync = AccountSync(vault, { pins.waiting(all).size }, { pins.send(all) }) { !away }

    @Test fun aChangeWaitsUntilTheAccountHasIt() = runBlocking {
        assertEquals(AccountSync.Standing.Automatic, sync.standing)
        pins.set(all[0], "1234")
        sync.count()
        assertEquals(AccountSync.Standing.Waiting(1), sync.standing)
        away = true
        sync.now()
        assertEquals(AccountSync.Standing.Stuck, sync.standing)
        // Another read in passing found the network back, but nothing was sent by it.
        sync.reached()
        assertEquals(AccountSync.Standing.Stuck, sync.standing)
        away = false
        sync.now()
        assertTrue(sync.standing is AccountSync.Standing.Sent)
        assertTrue(pins.waiting(all).isEmpty())
    }

    @Test fun nothingToSendIsNoFaultButAnUnreachedAccountIs() = runBlocking {
        sync.now()
        assertTrue(sync.standing is AccountSync.Standing.Sent)
        away = true
        sync.now()
        assertEquals(AccountSync.Standing.Stuck, sync.standing)
        // It was reached by itself later, and nothing waits.
        sync.reached()
        assertTrue(sync.standing is AccountSync.Standing.Sent)
        away = false
        sync.now { false }
        assertEquals("a tracker wasn't told", AccountSync.Standing.Stuck, sync.standing)
        vault.forget(); sync.forget()
        assertEquals(AccountSync.Standing.Automatic, sync.standing)
    }

    @Test fun whatIsTooLargeIsSaidUntilItFits() {
        fun settings(size: Int) = runBlocking { vault.writeSettings("g", { JsonObject(emptyMap()) }) { buildJsonObject { put("a", "x".repeat(size)) } } }
        assertThrows(HarborException::class.java) { settings(40_000) }
        assertEquals(AccountSync.Standing.TooLarge, sync.standing)
        settings(10)
        assertTrue(sync.standing is AccountSync.Standing.Sent)
    }

    @Test fun aPlaceSentAgainGivesWayToANewerOne() = runBlocking {
        fun cw(t: Long, at: Long): JsonObject = buildJsonObject { put("id", "tt1"); put("type", "movie"); put("name", "A"); put("positionMs", at); put("durationMs", 9_000_000); put("t", t) }
        suspend fun record(t: Long, at: Long, again: Boolean) = vault.recordWatching("g", cw(t, at), "tt1", buildJsonObject { put("ms", at); put("t", t) }, false, again)
        fun place() = vault.privatePlaces("g").single().state?.timeOffset
        val now = System.currentTimeMillis()
        assertTrue(record(now, 2_000_000, again = false))
        assertTrue(record(now - 60_000, 1_000_000, again = true))
        assertEquals(2_000_000L, place())
        assertTrue(record(now + 60_000, 3_000_000, again = true))
        assertEquals(3_000_000L, place())
        // Taken off the list elsewhere since.
        vault.recordDismissed("g", listOf("tt1"), null)
        val writes = service.writes.size
        assertTrue(record(now, 1_000_000, again = true))
        assertEquals(writes, service.writes.size)
    }

    @Test fun aWatchedMarkSentAgainGivesWayToOneTakenBack() = runBlocking {
        val now = System.currentTimeMillis()
        vault.recordUnwatched("g", "tt9", 1, 1)
        assertTrue(vault.recordWatched("g", "tt9", 1, 1, now - 60_000, again = true))
        assertTrue(vault.watchedMarks("g").episodes.isEmpty())
        assertTrue(vault.recordWatched("g", "tt9", 1, 1, now + 60_000, again = true))
        assertEquals(setOf("tt9|1|1"), vault.watchedMarks("g").episodes)
    }
}
