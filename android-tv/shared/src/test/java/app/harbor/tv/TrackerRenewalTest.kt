package app.harbor.tv

import app.harbor.core.tracking.Reply
import app.harbor.core.tracking.TrackerCalls
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.Request
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** One renewal for every call made as a tracker: a refresh token used twice would end the sign-in. */
class TrackerRenewalTest {
    private val renewals = CopyOnWriteArrayList<String>()
    private val told = CopyOnWriteArrayList<String>()
    private val asked = CopyOnWriteArrayList<String>()
    @Volatile private var renews: () -> Pair<Int, String> = { 200 to """{"access_token":"new","refresh_token":"r2","expires_in":604800}""" }

    /** Takes only the token that is good now. */
    private fun site(r: Request): Pair<Int, String> {
        if (r.url.encodedPath.endsWith("/token")) { renewals += r.url.host; return renews() }
        asked += r.header("Authorization")!!.removePrefix("Bearer ")
        return (if (asked.last() == "new") 200 else 401) to "{}"
    }

    private val trackers = Trackers(FakePrefs(), "t", { "me" }, ::site, malApp = "ours") { told += it }
    private val calls = TrackerCalls(trackers, "t", ::site)

    private fun signIn(t: Tracker, lasts: Long = 30L * 86_400_000, who: String = "me", access: String = "old") {
        trackers.save(who, t, TrackerSession(access, "r1", System.currentTimeMillis() + lasts, "ann"))
        told.clear()
    }

    private suspend fun both(t: Tracker): List<Boolean> = kotlinx.coroutines.coroutineScope {
        listOf(
            async(Dispatchers.IO) { calls.reply("me", t, "GET", "/x").ok },
            async(Dispatchers.IO) { if (t == Tracker.Mal) calls.reply("me", t, "GET", "/y").ok else trackers.ask("me", t, "GET", "/y") != null },
        ).awaitAll()
    }

    @Test fun twoCallsAtOnceRenewOnce() = runBlocking {
        for (t in listOf(Tracker.Trakt, Tracker.Simkl, Tracker.Mal)) {
            renewals.clear(); asked.clear()
            signIn(t)
            renews = { Thread.sleep(80); 200 to """{"access_token":"new","refresh_token":"r2","expires_in":604800}""" }
            assertEquals("$t", listOf(true, true), both(t))
            assertEquals("$t", 1, renewals.size)
            val now = trackers.session("me", t)!!
            assertEquals(listOf("new", "r2", "ann"), listOf(now.access, now.refresh, now.username))
            assertEquals("the profile's vault hears of it once", listOf("me"), told)
        }
    }

    @Test fun oneThatIsAlmostOverIsRenewedFirst() = runBlocking {
        signIn(Tracker.Trakt, lasts = 3_600_000)
        assertEquals(listOf(true, true), both(Tracker.Trakt))
        assertEquals(1, renewals.size)
        assertFalse("old" in asked)
    }

    @Test fun aRefusedRenewalIsAskedForOnce() = runBlocking {
        for (t in listOf(Tracker.Trakt, Tracker.Simkl, Tracker.Mal)) {
            renewals.clear()
            signIn(t)
            renews = { 400 to """{"error":"invalid_grant"}""" }
            assertEquals(listOf(false, false), runCatching { both(t) }.getOrDefault(listOf(false, false)))
            assertNull(trackers.session("me", t))
            assertEquals("$t", 1, renewals.size)
            assertEquals("cleared here only", emptyList<String>(), told)
        }
    }

    @Test fun withoutANetworkTheSignInStays() = runBlocking {
        for (fails in listOf<() -> Pair<Int, String>>({ throw java.io.IOException("offline") }, { 502 to "" })) {
            renews = fails
            for (t in listOf(Tracker.Trakt, Tracker.Simkl, Tracker.Mal)) {
                signIn(t)
                val r: Reply = calls.reply("me", t, "GET", "/x")
                assertEquals(401, r.status)
                assertEquals("old" to "r1", trackers.session("me", t)!!.let { it.access to it.refresh })
            }
        }
    }

    /** The page that asked is closed: the old token is spent by then, so the new one is kept all the same. */
    @Test fun aRenewalOutlivesWhoeverAsked() = runBlocking {
        val held = CountDownLatch(1)
        renews = { held.await(10, TimeUnit.SECONDS); 200 to """{"access_token":"new","refresh_token":"r2","expires_in":604800}""" }
        signIn(Tracker.Trakt)
        val page = launch(Dispatchers.IO) { calls.reply("me", Tracker.Trakt, "GET", "/x") }
        while (renewals.isEmpty()) delay(5)
        page.cancel()
        held.countDown()
        page.join()
        assertEquals("new", trackers.session("me", Tracker.Trakt)?.access)
    }

    @Test fun aSignOutMeanwhileStands() = runBlocking {
        renews = { trackers.disconnect("me", Tracker.Trakt); 200 to """{"access_token":"new","refresh_token":"r2","expires_in":604800}""" }
        signIn(Tracker.Trakt)
        calls.reply("me", Tracker.Trakt, "GET", "/x")
        assertNull(trackers.session("me", Tracker.Trakt))
        assertTrue("new" !in asked)
    }
}
