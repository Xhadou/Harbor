package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** ContinueNextTests.swift's cases: what the profile's settings make of Continue Watching, and the trackers' places in it. */
class ContinueRulesTest {
    private val now = isoMs("2026-12-20T12:00:00.000Z")
    private fun video(s: Int, e: Int, day: String? = "2026-01-01") = Video(id = "tt1:$s:$e", season = s, episode = e, released = day?.let { "${it}T00:00:00.000Z" })
    private fun at(s: Int, e: Int) = LibItem("tt1", "Show", "series", state = LibState(timeOffset = 99, duration = 100, video_id = "tt1:$s:$e", season = s, episode = e))
    private fun json(s: String): JsonObject = Parser.parseToJsonElement(s).jsonObject
    private fun rules(s: String = "{}", apart: Boolean = false) = ContinueRules.of(json(s), apart)
    private fun ContinueRules.next(item: LibItem, list: List<Video>, watched: Set<String>, hidden: Set<String> = emptySet(), anime: Boolean = false) =
        after(item, list, watched, hidden, now, anime)

    @Test fun theCardMovesOnToTheNextEpisodeNotWatchedOrHidden() {
        val list = (1..4).map { video(1, it) }
        assertEquals(AfterEpisode.Moves(list[1]), rules().next(at(1, 1), list, setOf("1:1")))
        assertEquals(AfterEpisode.Moves(list[3]), rules().next(at(1, 1), list, setOf("1:1", "1:2"), hidden = setOf("1:3")))
    }

    @Test fun stremiosZerosDontLookForTheNextAmongTheSpecials() {
        val item = libItemOf(json("""{"_id":"tt1","type":"series","state":{"timeOffset":99,"duration":100,"video_id":"tt1:1:1","season":0,"episode":0}}"""))!!
        val list = listOf(video(0, 1), video(0, 2), video(1, 1), video(1, 2))
        assertEquals(AfterEpisode.Moves(list[3]), rules().next(item, list, setOf("1:1")))
    }

    @Test fun caughtUpItLeavesOrCountsDown() {
        val list = listOf(video(1, 1), video(1, 2, "2026-12-25"))
        val counts = """{"animeCwEnd":"timer"}"""
        assertEquals(AfterEpisode.Leaves, rules().next(at(1, 1), list, setOf("1:1")))
        assertEquals(AfterEpisode.Waits(list[1]), rules(counts).next(at(1, 1), list, setOf("1:1")))
        assertEquals(AfterEpisode.Stays, rules("""{"cwHideCaughtUp":false}""").next(at(1, 1), list, setOf("1:1")))
        assertEquals(AfterEpisode.Leaves, rules().next(at(1, 2), list, setOf("1:1", "1:2")))
        assertEquals(AfterEpisode.Waits(null), rules("""{"animeCwEnd":"timer","cwHideCaughtUp":false}""").next(at(1, 2), list, setOf("1:1", "1:2")))
    }

    @Test fun aSeasonWithoutADateIsNoNextEpisode() =
        assertEquals(AfterEpisode.Leaves, rules("""{"animeCwEnd":"timer"}""").next(at(1, 1), listOf(video(1, 1), video(2, 1, null)), setOf("1:1")))

    @Test fun anAnimeEpisodeWithoutADateIsOutWhereALaterOneIs() {
        val list = listOf(video(1, 1), video(1, 2, null), video(1, 3))
        assertEquals(AfterEpisode.Moves(list[1]), rules().next(at(1, 1), list, setOf("1:1"), anime = true))
        assertEquals(AfterEpisode.Leaves, rules().next(at(1, 1), list.take(2), setOf("1:1"), anime = true))
    }

    @Test fun theCardFollowsTheRules() {
        val waiting = rules("""{"animeCwEnd":"timer"}""").card(at(1, 1), AfterEpisode.Waits(video(1, 2).copy(released = "2026-12-22T00:00:00.500Z")), now, null)!!
        assertEquals("tt1:1:2", waiting.state!!.video_id)
        assertEquals("in 1d 12h", countdown(waiting, now))
        assertEquals("Airing soon", countdown(at(1, 1).copy(airs = ""), now))
        assertEquals("Airing now", countdown(waiting, now + 2 * 86_400_000))
        assertEquals("in 5m", countdown(waiting, isoMs("2026-12-21T23:55:00.000Z")))
        assertNull(countdown(at(1, 1), now))
        // With going on to the next episode off, the finished one stays as it is.
        assertEquals(at(1, 1), rules("""{"cwAdvanceNext":false}""").card(at(1, 1), AfterEpisode.Moves(video(1, 2)), now, null))
        assertNull(rules().card(at(1, 1), AfterEpisode.Leaves, now, null))
    }

    @Test fun nothingSharedFeedsAPrivateRow() {
        val s = """{"cwSources":{"trakt":true,"simkl":true,"library":false,"publicmetadb":true},"cwClearProviderProgress":true}"""
        val open = rules(s)
        val apart = rules(s, apart = true)
        assertTrue(open.trackers == setOf(Tracker.Trakt, Tracker.Simkl) && !open.library && open.clearsTrackers && open.downloads && open.publicMeta)
        assertTrue(apart.trackers.isEmpty() && apart.library && !apart.clearsTrackers && !apart.publicMeta)
        assertTrue(rules().trackers.isEmpty() && rules().advances && rules().hidesCaughtUp && !rules().counts && rules().library && rules().animeApart && rules().playsUnreleased)
    }

    @Test fun watchingIsKeptApartOnASharedLoginOnly() {
        val all = parseRoster(json("""{"profiles":[{"syncId":"a","isPrimary":true},{"syncId":"b","shareStremioWith":"a"},{"syncId":"c"},{"syncId":"k","kid":{},"shareStremioWith":"a"}]}"""))
        fun apart(s: String) = all.filter { watchesApart(it, all, json(s)) }.map { it.syncId }
        assertEquals(listOf("b", "k"), apart("{}"))
        assertEquals(listOf("a", "b", "k"), apart("""{"cwPerProfile":true}"""))
        assertEquals(emptyList<String>(), apart("""{"_libraryPerProfileV1":true,"libraryPerProfile":false}"""))
        assertEquals(listOf("b", "k"), apart("""{"libraryPerProfile":false}"""))
    }

    @Test fun traktsPlacesAreReadAndCleaned() {
        val p = TrackerPlaces.trakt(Parser.parseToJsonElement("""
            [{"id":7,"progress":40,"paused_at":"2026-12-19T00:00:00.000Z","type":"episode","show":{"title":"S","ids":{"imdb":"tt5","tmdb":9}},"episode":{"season":1,"number":2}},
             {"id":8,"progress":0,"movie":{"title":"M","ids":{"imdb":"tt6"}}},
             {"id":9,"progress":50,"movie":{"title":"N","ids":{"tmdb":11}}}]
        """))
        assertEquals(listOf("tt5", "tmdb:movie:11"), p.map { it.item._id })
        assertEquals("tt5:1:2", p[0].item.state!!.video_id)
        assertEquals("7", p[0].place)
        assertEquals(listOf("tmdb:tv:9"), p[0].alternates)
        assertEquals(1_056_000L, p[0].item.state!!.timeOffset)
    }

    @Test fun simklsAnimeKeepsItsOwnNumbering() {
        val p = TrackerPlaces.simkl(Parser.parseToJsonElement("""
            [{"id":1,"progress":30,"anime":{"title":"A","ids":{"mal":21}},"episode":{"number":4}},
             {"id":2,"progress":30,"anime":{"title":"B","ids":{"imdb":"tt7"}},"episode":{"number":4}},
             {"id":3,"progress":30,"anime":{"title":"C","ids":{"imdb":"tt8"}},"episode":{"tvdb_season":2,"tvdb_number":1}},
             {"id":4,"progress":99,"movie":{"title":"D","ids":{"imdb":"tt9"}}}]
        """))
        assertEquals(listOf("mal:21", "tt8"), p.map { it.item._id })
        assertTrue(p[0].anime && p[0].item.state!!.season == 1 && p[0].item.state!!.episode == 4)
        assertEquals("tt8:2:1", p[1].item.state!!.video_id)
    }

    @Test fun theNewerPlaceCountsAndADismissedOneStaysAway() {
        fun item(id: String, day: String, episode: Int = 1) =
            LibItem(id, id, "series", _mtime = "2026-12-${day}T00:00:00.000Z", state = LibState(timeOffset = 10, duration = 100, video_id = "$id:1:$episode", season = 1, episode = episode))
        val own = listOf(item("tt1", "10"), item("tt2", "12"))
        val there = listOf(TrackerPlace(item("tt1", "15", 3), Tracker.Trakt), TrackerPlace(item("tt2", "02"), Tracker.Trakt), TrackerPlace(item("tt3", "14"), Tracker.Trakt))
        val all = TrackerPlaces.merged(own, there, emptyMap()) { false }
        assertEquals(listOf("tt1", "tt3", "tt2"), all.map { it._id })
        assertEquals(3, all[0].state!!.episode)
        assertEquals(listOf("trakt", "trakt", null), all.map { it.from })
        val less = TrackerPlaces.merged(own, there, mapOf("tt3" to isoMs("2026-12-16T00:00:00.000Z"))) { false }
        assertEquals(listOf("tt1", "tt2"), less.map { it._id })
        // Kept under another id here: the card keeps its own, and its episode follows it.
        val other = TrackerPlace(item("tmdb:tv:4", "16", 5), Tracker.Simkl, alternates = listOf("tt2"))
        assertEquals("tt2:1:5", TrackerPlaces.merged(own, listOf(other), emptyMap()) { false }[0].state!!.video_id)
        val prefs = FakePrefs()
        TrackerDismissals(prefs, "p").add(listOf("tt3"), 5)
        assertEquals(mapOf("tt3" to 5L), TrackerDismissals(prefs, "p").all)
        assertTrue(TrackerDismissals(prefs, "q").all.isEmpty())
    }

    @Test fun aTrackerIsAskedAndToldAsTheProfile() = runTest {
        val sent = ArrayList<String>()
        var code = 200
        val prefs = FakePrefs()
        val tr = Trackers(prefs, "t", { "me" }, send = { r ->
            sent += "${r.method} ${r.url.encodedPath}?${r.url.query.orEmpty()}"
            code to (if (r.method == "GET") """[{"id":7,"progress":40,"movie":{"title":"M","ids":{"imdb":"tt6"}}}]""" else "")
        })
        assertEquals(emptyList<TrackerPlace>(), tr.places("me", Tracker.Simkl))
        for (t in listOf(Tracker.Trakt, Tracker.Simkl)) tr.save("me", t, TrackerSession("a", "r", System.currentTimeMillis() + 5 * 86_400_000L, null))
        val simkl = tr.places("me", Tracker.Simkl)!!
        assertEquals("tt6", simkl.single().item._id)
        assertTrue(sent.single().startsWith("GET /sync/playback?hide_watched=true&limit=40&client_id="))
        tr.forget("me", tr.places("me", Tracker.Trakt)!!.single())
        assertEquals("DELETE /sync/playback/7?", sent.last())
        code = 500
        assertNull(tr.places("me", Tracker.Trakt))
        assertFalse(sent.any { it.startsWith("POST") })
    }
}
