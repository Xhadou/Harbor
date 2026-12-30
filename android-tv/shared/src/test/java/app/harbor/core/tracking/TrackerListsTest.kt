package app.harbor.core.tracking

import app.harbor.core.titles.TrackedIds
import app.harbor.tv.FakePrefs
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import app.harbor.tv.Trackers
import kotlinx.coroutines.runBlocking
import okhttp3.Request
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrackerListsTest {
    private val trackers = Trackers(FakePrefs(), "t", { "me" }, malApp = "ours")
    private val sent = mutableListOf<String>()
    private var answer: (Request) -> Pair<Int, String> = { 200 to "{}" }
    private val calls = TrackerCalls(trackers, "t", { r ->
        sent += "${r.method} ${r.url.encodedPath}" + (r.body?.let { b -> " " + Buffer().also { b.writeTo(it) }.readUtf8() } ?: "")
        answer(r)
    })
    private val lists = TrackerLists(calls, "me", FakePrefs())

    private fun connect(vararg t: Tracker) = t.forEach {
        trackers.save("me", it, TrackerSession("a", "r", System.currentTimeMillis() + 30L * 86_400_000, "ann", userId = 7))
    }

    @Test fun traktsWatchlistAndHistory() = runBlocking {
        connect(Tracker.Trakt)
        answer = { r ->
            200 to if ("history" in r.url.encodedPath) {
                """[{"type":"movie","watched_at":"2026-01-02T00:00:00.000Z","movie":{"title":"A","ids":{"imdb":"tt1"}}},{"type":"movie","movie":{"title":"A","ids":{"imdb":"tt1"}}}]"""
            } else """[{"type":"show","movie":null,"show":{"title":"B","year":2020,"ids":{"tmdb":5}}},{"type":"season"}]"""
        }
        val got = lists.trakt()
        assertEquals(listOf("tt1"), got.history.map { it.id })
        assertEquals(listOf("tmdb:tv:5"), got.watchlist.map { it.id })
        assertEquals("2020", got.watchlist[0].meta.releaseInfo)
    }

    @Test fun whatTraktShowsToEverybodyTakesNoSignIn() = runBlocking {
        answer = { r -> (if (r.header("Authorization") == null) 200 else 500) to "[]" }
        assertEquals(200, lists.traktSend("GET", "/movies/tt1/comments/likes", null)?.status)
        assertNull("a comment of one's own does", lists.traktSend("POST", "/comments", "{}"))
        assertEquals(1, sent.size)
    }

    @Test fun aTitleSavedHereGoesOnTraktsWatchlistAndSimklsPlan() = runBlocking {
        connect(Tracker.Trakt, Tracker.Simkl)
        var status = ""
        answer = { r -> 200 to if (r.url.encodedPath.endsWith("/movies/") && status.isNotEmpty()) """{"movies":[{"status":"$status","movie":{"title":"A","ids":{"simkl":1,"imdb":"tt1"}}}]}""" else "{}" }
        val film = TrackedIds("tt1", null, null, null, null, true, false)
        suspend fun told(t: Tracker, on: Boolean): List<String> { sent.clear(); TrackerLists(calls, "me", FakePrefs()).save(film, t, on); return sent.filter { it.startsWith("POST") } }
        assertEquals(listOf("""POST /sync/watchlist {"movies":[{"ids":{"imdb":"tt1"}}]}"""), told(Tracker.Trakt, true))
        assertEquals(listOf("""POST /sync/watchlist/remove {"movies":[{"ids":{"imdb":"tt1"}}]}"""), told(Tracker.Trakt, false))
        assertTrue(told(Tracker.Simkl, true).single().startsWith("POST /sync/add-to-list"))
        assertEquals("nothing there to take off", emptyList<String>(), told(Tracker.Simkl, false))
        status = "plantowatch"
        assertEquals(emptyList<String>(), told(Tracker.Simkl, true))
        assertTrue(told(Tracker.Simkl, false).single().startsWith("POST /sync/history/remove"))
        // What was watched of it there is never forgotten by a bookmark.
        status = "completed"
        assertEquals(emptyList<String>(), told(Tracker.Simkl, true) + told(Tracker.Simkl, false))
    }

    @Test fun simklIsReadOnceAndThenByWhatChanged() = runBlocking {
        connect(Tracker.Simkl)
        var all = "1"
        answer = { r ->
            200 to when {
                "activities" in r.url.encodedPath -> """{"all":"2026-01-0${all}T00:00:00Z"}"""
                r.url.encodedPath.endsWith("/shows/") -> """{"shows":[{"status":"watching","show":{"title":"S","ids":{"simkl":1,"imdb":"tt2"}}}]}"""
                else -> "{}"
            }
        }
        assertEquals(listOf("tt2"), lists.simkl().shows.map { it.id })
        sent.clear()
        lists.simkl()
        assertEquals(1, sent.size)
        all = "2"
        sent.clear()
        assertEquals(listOf("tt2"), lists.simkl().shows.map { it.id })
        assertEquals(2, sent.size)
    }

    @Test fun aListThatCannotBeReadIsLeftOut() = runBlocking {
        connect(Tracker.Mal, Tracker.AniList)
        answer = { r -> if ("myanimelist" in r.url.host) 500 to "" else 200 to """{"data":{"Media":{"episodes":12,"mediaListEntry":null}}}""" }
        val s = lists.standing(TrackedIds(mal = 1, aniList = 2, isMovie = false, isAnime = true))
        assertNull(s.on[Tracker.Mal])
        assertNull(s.on[Tracker.AniList]!!.status)
        assertFalse(s.canDrop)
    }

    @Test fun droppingGoesToEachAndOneRefusingStopsNoOther() = runBlocking {
        connect(Tracker.Trakt, Tracker.Mal)
        answer = { r -> if ("myanimelist" in r.url.host) 500 to "" else 200 to """{"added":{"shows":1},"not_found":{"shows":[]}}""" }
        val out = lists.drop(TitleStanding(TrackedIds(imdb = "tt1", mal = 1, isMovie = false, isAnime = true)))
        assertEquals(listOf(DropOutcome(Tracker.Mal, DropOutcome.Result.Failed), DropOutcome(Tracker.Trakt, DropOutcome.Result.Dropped)), out)
    }

    @Test fun whatCanGoToTrakt() {
        val plan = WatchlistMove(listOf("tt1" to "movie", "tmdb:tv:5" to "series", "kitsu:1" to "series", "x" to "movie", "tt1" to "movie"))
        assertEquals(2, plan.count)
        assertEquals(1, plan.anime)
        assertTrue(plan.films.single().toString().contains("tt1"))
    }
}
