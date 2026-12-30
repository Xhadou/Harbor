package app.harbor.tv

import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The site in memory: places, what was marked, and a way to fail (as PublicMetaDbTests.swift has it). */
private class Site {
    var key = "pm-1"
    val marked = ArrayList<String>()
    val places = ArrayList<JsonObject>()
    val fail = ArrayDeque<Int>()
    val numbers = HashMap<String, Int>()
    val asked = ArrayList<String>()
    private var next = 0

    fun answer(method: String, url: String, headers: Map<String, String>, body: String?): PmdbReply {
        val u = java.net.URI(url)
        val q = u.query.orEmpty().split('&').filter { it.isNotEmpty() }.associate { it.substringBefore('=') to it.substringAfter('=') }
        if (u.host == "api.ani.zip") return if (q["kitsu_id"] == "7") PmdbReply(200, """{"mappings":{"themoviedb_id":65942,"imdb_id":"tt5607616","type":"TV"},"episodes":{"3":{"seasonNumber":2,"episodeNumber":3,"absoluteEpisodeNumber":28}}}""") else PmdbReply(404)
        asked += "$method ${u.path}"
        if (headers["Authorization"] != "Bearer $key") return PmdbReply(401)
        fail.removeFirstOrNull()?.let { return PmdbReply(it) }
        val b = body?.let { Parser.parseToJsonElement(it).jsonObject }
        val part = u.path.removePrefix("/api/external/").split('/')
        return when {
            part[0] == "ratings" -> PmdbReply(200, """{"ok":true}""")
            part[0] == "mappings" -> numbers[q["id_value"]]?.let { PmdbReply(200, """{"data":[{"tmdb_id":$it}]}""") } ?: PmdbReply(404)
            part[0] == "watched" && method == "POST" -> { marked += "+${b.int("tmdb_id")}:${b.int("season")}:${b.int("episode")}"; PmdbReply(200, """{"success":true}""") }
            part[0] == "watched" -> { marked += "-${q["tmdb_id"]}:${q["season"]}:${q["episode"]}"; PmdbReply(204) }
            part[0] == "resume" && method == "POST" -> { places += JsonObject(b!! + ("id" to JsonPrimitive("p${next++}"))); PmdbReply(200, """{"action":"saved"}""") }
            part[0] == "resume" && method == "GET" -> PmdbReply(200, """{"items":${JsonArray(places)},"totalPages":1}""")
            part[0] == "resume" -> { places.removeAll { it.string("id") == part[1] }; PmdbReply(204) }
            else -> PmdbReply(404)
        }
    }
}

class PublicMetaDbTest {
    private val site = Site()
    private val prefs = FakePrefs()
    private var clock = 1_800_000_000_000L
    private val waits = ArrayList<Long>()
    private val trackers = Trackers(prefs, "t", { "me" })
    private val pmdb = PublicMetaDb(trackers, prefs, http = { m, u, h, b -> site.answer(m, u, h, b) }, now = { clock }, sleep = { waits += it; clock += it })

    @Test fun aKeyIsTriedBeforeItIsKept() = runTest {
        assertFalse(pmdb.connect("me", "wrong", null))
        assertNull(pmdb.session("me"))
        assertTrue(pmdb.connect("me", " pm-1 ", " kay "))
        // The other apps' own shape, which the vault carries.
        assertEquals(Parser.parseToJsonElement("""{"apiKey":"pm-1","validatedAt":$clock,"username":"kay"}"""), Parser.parseToJsonElement(trackers.entries("me")[PublicMetaDb.KEY]!!.v!!))
        // Another profile takes the primary's until it connects its own.
        assertEquals("kay", pmdb.session("second")?.username)
        pmdb.disconnect("second")
        assertNotNull(pmdb.session("me"))
        assertTrue(pmdb.connect("second", "pm-1", null))
        assertNull(pmdb.session("second")!!.username)
        assertFalse(pmdb.session("me").toString().contains("pm-1"))
        // It travels like the trackers' sign-ins.
        val there = Trackers(FakePrefs(), "t", { "me" })
        there.merge("me", trackers.entries("me"), emptyMap())
        assertNotNull(there.entries("me")[PublicMetaDb.KEY]?.v)
    }

    @Test fun aRefusedKeyIsGoneHereOnly() = runTest {
        assertTrue(pmdb.connect("me", "pm-1", null))
        val at = trackers.entries("me")[PublicMetaDb.KEY]!!.t
        site.key = "pm-2"
        assertTrue(runCatching { pmdb.places("me") }.isFailure)
        val e = trackers.entries("me")[PublicMetaDb.KEY]!!
        assertNull(e.v)
        assertEquals(at, e.t)
    }

    @Test fun placesAreKeptUntilTheyCanBeSent() = runTest {
        val t = PmdbTarget(isMovie = false, season = 1, episode = 2, idType = "imdb", idValue = "tt1")
        pmdb.connect("me", "pm-1", null)
        site.numbers["tt1"] = 9
        site.fail += listOf(500, 500, 500, 500)
        pmdb.left("me", t, 600_000, 2_400_000, watched = false)
        assertEquals(listOf(600_000L), pmdb.waiting("me").map { it.pos })
        pmdb.catchUp("me")
        assertTrue(pmdb.waiting("me").isEmpty())
        assertEquals(1, site.places.size)
        // At the end it is watched, and its place forgotten.
        site.places[0] = JsonObject(site.places[0] + ("tmdb_id" to JsonPrimitive(9)))
        pmdb.left("me", t, 2_390_000, 2_400_000, watched = true)
        assertEquals(listOf("+9:1:2"), site.marked)
        assertTrue(site.places.isEmpty())
        // A week later it is no news.
        site.fail += listOf(500, 500, 500, 500)
        pmdb.left("me", t, 700_000, 2_400_000, watched = false)
        clock += 8 * 86_400_000L
        pmdb.catchUp("me")
        assertTrue(pmdb.waiting("me").isEmpty())
        assertTrue(site.places.isEmpty())
    }

    @Test fun anotherPlaceForTheSameThingMakesRoom() = runTest {
        pmdb.connect("me", "pm-1", null)
        site.places += Parser.parseToJsonElement("""{"id":"old","tmdb_id":5,"media_type":"movie","position_ms":1,"runtime_ms":9}""").jsonObject
        site.fail += 409
        pmdb.left("me", PmdbTarget(5, isMovie = true), 600_000, 2_400_000, watched = false)
        assertEquals(listOf(600_000L), site.places.map { it.long("position_ms") })
        assertTrue(pmdb.waiting("me").isEmpty())
    }

    @Test fun aBusySiteIsAskedAgainWhenItSays() = runTest {
        pmdb.connect("me", "pm-1", null)
        site.fail += listOf(429, 503)
        assertTrue(pmdb.places("me").isEmpty())
        assertEquals(listOf(1000L, 2000L), waits.filter { it >= 1000 })
    }

    @Test fun anAnimesEpisodeIsNumberedAsItsShow() = runTest {
        // TMDB has all of it in one season.
        val t = pmdb.target("kitsu:7", "series", episode = 1 to 3)!!
        assertEquals(Triple(65942L, 1, 28), Triple(t.tmdb, t.season, t.episode))
        assertEquals(PmdbTarget(isMovie = false, season = 1, episode = 2, idType = "imdb", idValue = "tt5"), pmdb.target("tt5:1:2", "series"))
        assertEquals(PmdbTarget(isMovie = false, season = 1, episode = 4, idType = "mal", idValue = "5"), PmdbTarget.of("mal:5", false, 1 to 4))
        assertEquals(PmdbTarget(550, isMovie = true), PmdbTarget.of("tmdb:movie:550", true))
        assertNull(PmdbTarget.of("local:1", true))
        pmdb.connect("me", "pm-1", null)
        pmdb.mark("me", "kitsu:7", "series", null, listOf(1 to 3), watched = true)
        pmdb.mark("me", "kitsu:7", "series", null, listOf(1 to 3), watched = false)
        assertEquals(listOf("+65942:1:28", "-65942:1:28"), site.marked)
    }

    @Test fun whatWasLeftPartWayIsRead() = runTest {
        pmdb.connect("me", "pm-1", null)
        for (raw in listOf(
            """{"id":"a","tmdb_id":5,"media_type":"movie","position_ms":1000,"runtime_ms":9000,"title":"Film","updated":"2026-01-02 03:04:05.000Z"}""",
            """{"id":"b","tmdb_id":6,"media_type":"tv","season":1,"episode":2,"position_ms":1000,"runtime_ms":0,"updated":"2026-02-02 03:04:05.000Z"}""",
            """{"id":"c","media_type":"tv"}""",
        )) site.places += Parser.parseToJsonElement(raw).jsonObject
        val all = pmdb.places("me")
        assertEquals(listOf("b", "a"), all.map { it.id })
        assertEquals(2_640_000L, all[0].dur)
        assertEquals(1_767_323_045_000L, all[1].at)
        val cards = TrackerPlaces.publicMeta(all) { if (it == "tmdb:movie:5") "tt9" else null }
        // Under two in a hundred is nothing to go on with.
        assertEquals(listOf("tt9"), cards.map { it.item._id })
        assertEquals("publicmetadb" to listOf("tmdb:movie:5"), cards[0].from to cards[0].alternates)
        pmdb.dismiss("me", "a")
        assertEquals(listOf("b", "a"), all.map { it.id })
        assertTrue(site.places.none { it.string("id") == "a" })
    }

    @Test fun aPlaceIsToldWhenItMatters() {
        val told = ArrayList<String>()
        val k = PlaceKeeper(0.9) { pos, _, watched -> told += "${pos / 1000}${if (watched) "w" else ""}" }
        val dur = 6_000_000L
        k.playing(10_000, dur, 1_000_000) // under two in a hundred
        k.playing(200_000, dur, 1_060_000) // a jump
        for (s in 1..59) k.playing(200_000 + s * 1000L, dur, 1_060_000 + s * 1000L)
        assertEquals(listOf("200"), told)
        k.playing(260_000, dur, 1_120_000) // a minute later
        k.paused(300_000, dur, 1_160_000)
        k.paused(300_000, dur, 1_161_000)
        assertEquals(listOf("200", "260", "300"), told)
        k.finished(5_900_000, dur, 2_000_000)
        k.finished(5_950_000, dur, 2_001_000)
        assertEquals(listOf("200", "260", "300", "5900w"), told)
    }
}
