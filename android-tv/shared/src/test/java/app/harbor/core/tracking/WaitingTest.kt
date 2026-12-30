package app.harbor.core.tracking

import app.harbor.tv.AnimeTarget
import app.harbor.tv.FakePrefs
import app.harbor.tv.ScrobbleTarget
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import app.harbor.tv.Trackers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WaitingTest {
    private val trackers = Trackers(FakePrefs(), "t", { "me" })
    private val sent = mutableListOf<String>()
    private var status = 201
    private val calls = TrackerCalls(trackers, "t", { r -> sent += r.url.encodedPath; status to "{}" })
    private val anime = mutableListOf<Pair<Int, Boolean>>()
    private val waiting = Waiting(calls, { _, _, target, _, again -> anime += target.episode to again }, FakePrefs())
    private val film = ScrobbleTarget("tt1", null, movie = true)

    private fun signIn(name: String, access: String = "a") =
        trackers.save("me", Tracker.Trakt, TrackerSession(access, "r", System.currentTimeMillis() + 30L * 86_400_000, name))

    private fun refuse(t: Tracker = Tracker.Trakt) = trackers.save("me", t, null, quiet = true)

    @Test fun aRefusedSignInWaitsForTheSameAccount() = runBlocking {
        signIn("ann")
        waiting.seen("me")
        refuse()
        waiting.scrobble("me", Tracker.Trakt, "stop", film, 95.0)
        waiting.send("me")
        assertTrue(sent.isEmpty())
        assertTrue(waiting.any("me"))
        signIn("ann", "b")
        waiting.send("me")
        assertEquals(listOf("/scrobble/stop"), sent)
        assertFalse(waiting.any("me"))
    }

    @Test fun anotherAccountIsNeverTold() = runBlocking {
        signIn("ann")
        waiting.seen("me")
        refuse()
        waiting.scrobble("me", Tracker.Trakt, "stop", film, 95.0)
        signIn("ben", "b")
        waiting.send("me")
        assertTrue(sent.isEmpty())
        assertFalse(waiting.any("me"))
    }

    @Test fun afterASignOutByHandNothingIsNoted() = runBlocking {
        signIn("ann")
        waiting.seen("me")
        Thread.sleep(2)
        trackers.disconnect("me", Tracker.Trakt)
        waiting.scrobble("me", Tracker.Trakt, "stop", film, 95.0)
        assertFalse(waiting.any("me"))
    }

    @Test fun whatTheTrackerDidNotTakeIsSentAgain() = runBlocking {
        signIn("ann")
        status = 503
        waiting.scrobble("me", Tracker.Trakt, "stop", film, 95.0)
        assertTrue(waiting.any("me"))
        status = 409
        waiting.send("me")
        assertFalse(waiting.any("me"))
    }

    @Test fun aWaitingEpisodeNeverStartsARewatch() = runBlocking {
        val soon = System.currentTimeMillis() + 86_400_000
        trackers.save("me", Tracker.AniList, TrackerSession("a", expiresAt = soon, username = "ann", userId = 1))
        waiting.seen("me")
        refuse(Tracker.AniList)
        waiting.watched("me", Tracker.AniList, AnimeTarget(42, 3), ready = true, countRewatches = true)
        assertTrue(anime.isEmpty())
        trackers.save("me", Tracker.AniList, TrackerSession("b", expiresAt = soon, username = "ann", userId = 1))
        waiting.send("me")
        assertEquals(listOf(3 to false), anime)
        assertFalse(waiting.any("me"))
    }

    @Test fun aHandMadeMarkGoesToTheHistoryAndWaitsOnlyForARefusedSignIn() = runBlocking {
        val marks = listOf(film, ScrobbleTarget("tt2", null, movie = false, season = 1, episode = 1))
        signIn("ann")
        status = 503
        waiting.addWatched("me", marks)
        assertFalse("nothing waits for a tracker that is down", waiting.any("me"))
        refuse()
        waiting.addWatched("me", marks)
        assertEquals(listOf("/sync/history"), sent)
        assertTrue(waiting.any("me"))
        signIn("ann", "b")
        status = 201
        waiting.send("me")
        assertEquals(listOf("/sync/history", "/scrobble/stop", "/scrobble/stop"), sent)
        assertFalse(waiting.any("me"))
    }
}
