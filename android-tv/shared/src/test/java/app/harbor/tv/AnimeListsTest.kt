package app.harbor.tv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AnimeListsTest {
    private fun plan(entry: ListEntry?, total: Int, ep: Int, rewatches: Boolean = true, finishedAt: Int? = null) =
        ListPlan.progress(entry, total, ep, rewatches, finishedAt)

    @Test fun malRenewalAsksMalDirectlyWithoutASecret() {
        val form = malRefreshForm("ours", "old-refresh")
        val sent = okio.Buffer().also { form.writeTo(it) }.readUtf8()
        assertEquals("client_id=ours&grant_type=refresh_token&refresh_token=old-refresh", sent)
    }

    @Test fun targets() {
        assertEquals(AnimeTarget(42, 8), AnimeTarget.of("kitsu:42:8"))
        assertEquals(AnimeTarget(42, 1), AnimeTarget.of("kitsu:42"))
        assertNull(AnimeTarget.of("kitsu:42:0"))
        assertNull(AnimeTarget.of("tt0903747:1:2"))
        assertNull(AnimeTarget.of("kitsu:x:2"))
    }

    @Test fun firstWatch() {
        // Not on the list, planned or watching: the episode goes forward, completed at the last.
        assertEquals(ListWrite.Progress(3, completed = false), plan(null, 12, 3))
        assertEquals(ListWrite.Progress(3, completed = false), plan(ListEntry(0, planning = true), 12, 3))
        assertEquals(ListWrite.Progress(12, completed = true), plan(ListEntry(11), 12, 12))
        // A count not yet known never completes it.
        assertEquals(ListWrite.Progress(30, completed = false), plan(ListEntry(29), 0, 30))
        // Never backwards, and the same episode again writes nothing.
        assertNull(plan(ListEntry(5), 12, 5))
        assertNull(plan(ListEntry(7), 12, 4))
        assertNull(plan(null, 12, 0))
    }

    @Test fun beyondTheEntry() {
        assertEquals(ListWrite.Beyond, plan(ListEntry(3), 12, 13))
        // Even a finished one, where AniList then looks for the later cour.
        assertEquals(ListWrite.Beyond, plan(ListEntry(12, completed = true), 12, 14))
    }

    @Test fun rewatches() {
        val done = ListEntry(12, completed = true, repeat = 1)
        // A finished title watched again starts a rewatch from that episode, below the old progress.
        assertEquals(ListWrite.Rewatch(2), plan(done, 12, 2))
        // Off: the finished entry stays as it is.
        assertNull(plan(done, 12, 2, rewatches = false))
        val again = ListEntry(4, rewatching = true, repeat = 1)
        assertEquals(ListWrite.Rewatch(5), plan(again, 12, 5))
        assertNull(plan(again, 12, 4))
        assertNull(plan(again, 12, 3))
        // The last episode of a rewatch completes it, one more rewatch counted.
        assertEquals(ListWrite.RewatchDone(12, 2), plan(again, 12, 12))
        // A count not yet known can't finish a rewatch.
        assertEquals(ListWrite.Rewatch(30), plan(ListEntry(4, rewatching = true), 0, 30))
    }

    @Test fun finaleReplayIsNoRewatch() {
        val done = ListEntry(12, completed = true)
        // Completed here at 12: the finale again writes nothing, an earlier episode starts a rewatch.
        assertNull(plan(done, 12, 12, finishedAt = 12))
        assertEquals(ListWrite.Rewatch(3), plan(done, 12, 3, finishedAt = 12))
        // Completed elsewhere: the finale again starts one.
        assertEquals(ListWrite.Rewatch(12), plan(done, 12, 12))
    }

    @Test fun watching() {
        assertTrue(ListPlan.marksWatching(null, 12))
        assertTrue(ListPlan.marksWatching(ListEntry(0, planning = true), 12))
        assertFalse(ListPlan.marksWatching(ListEntry(12, planning = true), 12))
        assertFalse(ListPlan.marksWatching(ListEntry(3), 12))
        assertFalse(ListPlan.marksWatching(ListEntry(12, completed = true), 12))
    }

    @Test fun once() {
        val sent = mutableListOf<Boolean>()
        val w = AnimeWatch { sent += it }
        val dur = 1_440_000L
        w.at(60_000, dur)
        w.at(120_000, dur); w.at(300_000, dur)
        w.at(1_010_000, dur); w.at(1_440_000, dur)
        assertEquals(listOf(false, true), sent)
        // Joined past 70%: straight to the episode.
        val late = mutableListOf<Boolean>()
        AnimeWatch { late += it }.apply { at(1_200_000, dur); at(1_300_000, dur) }
        assertEquals(listOf(true), late)
    }

    @Test fun anilistAuth() {
        assertTrue(ListPlan.anilistAuthError(401, ""))
        assertTrue(ListPlan.anilistAuthError(400, """{"errors":[{"message":"Invalid token"}]}"""))
        assertTrue(ListPlan.anilistAuthError(200, """{"errors":[{"message":"Token has expired."}]}"""))
        assertFalse(ListPlan.anilistAuthError(400, """{"errors":[{"message":"Validation"}]}"""))
        assertFalse(ListPlan.anilistAuthError(500, """{"errors":[{"message":"Invalid token"}]}"""))
        assertFalse(ListPlan.anilistAuthError(200, """{"data":{}}"""))
    }

    @Test fun kitsuMappings() {
        val o = Parser.parseToJsonElement(
            """{"data":[{"attributes":{"externalSite":"anidb","externalId":"1"}},
            {"attributes":{"externalSite":"myanimelist/anime","externalId":"5114"}},
            {"attributes":{"externalSite":"anilist/anime","externalId":"5114"}}]}""",
        ).jsonObject
        assertEquals(5114L to 5114L, ListPlan.kitsuMappings(o))
    }

    @Test fun splitCours() = runBlocking {
        // 24 + 12 + 13: episode 40 is the third cour's 4th.
        val third = MediaNode(3, 13, finished = true, entry = ListEntry(1))
        val second = MediaNode(2, 12, finished = true, entry = null, sequel = MediaNode(3, 13, true, ListEntry(1)))
        val first = MediaNode(1, 24, finished = true, entry = ListEntry(24, completed = true), sequel = MediaNode(2, 12, true, null))
        val got = splitEntry(first, 40) { if (it == 2L) second else third }
        assertEquals(SplitEntry(3, 4, 13, ListEntry(1)), got)
        assertEquals(SplitEntry(2, 6, 12, null), splitEntry(first, 30) { null })
        // An airing entry may not have its whole count yet: no hop.
        assertNull(splitEntry(first.copy(finished = false), 30) { null })
        assertNull(splitEntry(first.copy(sequel = null), 30) { null })
    }

    @Test fun macShapes() {
        val mal = TrackerSession("a", "r", expiresAt = 2_000_000_000_000, username = "me")
        assertEquals(mal, MacSession.decode(Tracker.Mal, MacSession.encode(Tracker.Mal, mal, malApp = "ours"), malApp = "ours"))
        val raw = """{"app":"ours","accessToken":"a","refreshToken":"r","createdAt":1,"expiresAt":2000000000000,"userName":"me"}"""
        assertEquals(mal, MacSession.decode(Tracker.Mal, raw, malApp = "ours"))
        assertNull(MacSession.decode(Tracker.Mal, """{"app":"ours","accessToken":"a","createdAt":1,"expiresAt":2,"userName":"me"}""", malApp = "ours"))
        val ani = TrackerSession("t", expiresAt = 2_000_000_000_000, username = "me", userId = 7)
        assertEquals(ani, MacSession.decode(Tracker.AniList, MacSession.encode(Tracker.AniList, ani)))
        assertEquals(ani, MacSession.decode(Tracker.AniList, """{"accessToken":"t","createdAt":1,"expiresAt":2000000000000,"userId":7,"userName":"me","avatar":null}"""))
        assertNull(MacSession.decode(Tracker.AniList, """{"accessToken":"t","expiresAt":2,"userName":"me"}"""))
    }

    @Test fun aChosenPointMovesWhenTheEpisodeCounts() {
        val dur = 1_440_000L
        fun sentAt(point: Double?, share: Double): List<Boolean> {
            val sent = mutableListOf<Boolean>()
            AnimeWatch(point) { sent += it }.at(Math.round(dur * share), dur)
            return sent
        }
        assertEquals(listOf(true), sentAt(null, 0.7))
        assertEquals(listOf(false), sentAt(0.9, 0.85))
        assertEquals(listOf(true), sentAt(0.5, 0.5))
    }
}
