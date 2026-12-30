package app.harbor.core.picker

import app.harbor.core.Fixtures
import app.harbor.core.streams.AddonRanking
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.AnimeCore
import app.harbor.core.streams.Differences
import app.harbor.core.streams.StreamEpisode
import app.harbor.core.streams.bool
import app.harbor.core.streams.double
import app.harbor.core.streams.doubles
import app.harbor.core.streams.get
import app.harbor.core.streams.int
import app.harbor.core.streams.list
import app.harbor.core.streams.obj
import app.harbor.core.streams.string
import app.harbor.core.streams.texts
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What each addon is asked and how the answers are checked, against the released app (scripts/native-source-question.mjs). */
class SourceQuestionTest {
    @Test fun asksWhatTheReleasedAppAsks() = runBlocking {
        val file = Fixtures.json("source-question")
        val addons = file["addons"].list().map { Addon.of(it)!! }
        assertEquals(12, addons.size)
        val d = Differences()
        file["cases"].list().forEachIndexed { n, c ->
            val e = c["ep"].obj?.let {
                StreamEpisode(
                    it["season"].int!!, it["episode"].int!!, imdbSeason = it["imdbSeason"].int, imdbEpisode = it["imdbEpisode"].int,
                    kitsuStreamId = it["kitsuStreamId"].string, videoId = it["videoId"].string,
                )
            }
            val id = c["meta"].string!!
            val type = c["type"].string!!
            val origin = c["origin"].string?.let(Addon::origin)
            val f = AskedFacts.of(
                id, type, e, c["imdb"].string, c["verified"].bool!!, c["entry"].string, c["defaultVideo"].string, c["prefer"].bool!!,
                native = AskedFacts.isAddonOwn(id, type, origin), origin = origin,
            )
            d.check("#$n $id ids", f.question.ids, c["ids"].texts())
            val http = StubHTTP { HTTPResponse(200, """{"streams":[]}""") }
            AddonClient(http).answers(addons, f.question, StreamChoices()).answers.collect()
            d.check("#$n $id asked", http.sent.map { it.url }.toSortedSet().toList(), c["asked"].texts())
            d.check("#$n $id season", f.season, c["season"].int)
            d.check("#$n $id episode", f.episode, c["episode"].int)
            d.check("#$n $id anime", f.isAnime, c["anime"].bool)
            d.check("#$n $id absolute", f.absolute, c["absolute"].double)
            d.check("#$n $id aliases", f.aliases, (c["aliases"] as? JsonArray)?.doubles())
            d.check("#$n $id native", f.native, c["disabled"].bool)
        }
        d.none()
    }

    @Test fun findsTheEpisodeInAnEntry() {
        val file = Fixtures.json("source-question")
        val maps = file["maps"].list()
        val d = Differences()
        for (c in file["numbers"].list()) {
            val e = c["ep"]!!
            val pairs = AnimeCore.coordPairs(e["season"].double, e["episode"].double, e["imdbSeason"].double, e["imdbEpisode"].double)
            d.check("$c", AnimeSourceNames.number(maps[c["map"].int!!], pairs), c["number"].int)
        }
        d.none()
    }

    @Test fun anAddonThatFailsIsSaidSoAndSlowOnesGetLonger() = runBlocking {
        val addons = listOf("ok", "bad", "gone").map { Addon("https://$it.test", it, listOf(Addon.Resource("stream", listOf("movie"), listOf("tt"))), it) }
        val http = StubHTTP { r ->
            if ("bad" in r.url) return@StubHTTP HTTPResponse(500, "")
            if ("gone" in r.url) throw Unreachable()
            HTTPResponse(200, """{"streams":[{"url":"https://a.test/1"}]}""")
        }
        val search = AddonClient(http).answers(addons, SourceQuestion("movie", listOf("tt1")), StreamChoices())
        val said = search.answers.toList().associateBy { it.id }
        assertEquals(listOf("ok", "bad", "gone"), search.asked)
        assertEquals(1, said["ok"]?.streams?.size)
        assertEquals(AddonAnswer.Failure.refused, said["bad"]?.failure)
        assertEquals(AddonAnswer.Failure.unreachable, said["gone"]?.failure)
        fun wait(name: String, setting: Double) = AddonRanking.wait(Addon("https://x.test", name, emptyList(), name).ranked, setting)
        assertEquals(
            listOf(60.0, 90.0, 22.0, 30.0, 8.0),
            listOf(wait("AIOStreams", 30.0), wait("AIOStreams", 90.0), wait("Torrentio", 8.0), wait("Torrentio", 30.0), wait("Other", 8.0)),
        )
    }

    @Test fun readsSourcesThatComeWithTheDetails() {
        val hd = AddonStream.of(json("""{"url":"https://a.test/1","name":"HD"}"""))
        val videos = listOf(EmbeddedVideo("own:9", null, null, listOf(hd)))
        val got = embedded(videos, "own:9", null, null, Addon("https://own.test", "Own TV", emptyList(), "org.own")).single()
        assertEquals(listOf("https://a.test/1", "org.own", "Own TV"), listOf(got.url, got.addonId, got.addonName))
        val episodes = listOf(EmbeddedVideo("a", 1, 1, emptyList()), EmbeddedVideo("b", 1, 2, listOf(hd)))
        assertEquals(1, embedded(episodes, "own:9", "b", null, null).size)
        assertEquals(1, embedded(episodes, "own:9", "gone", SeasonEpisode(1, 2), null).size)
        assertEquals(0, embedded(episodes, "own:9", null, null, null).size)
        assertTrue(AskedFacts.isAddonOwn("own:9", "movie", "o"))
        assertFalse(AskedFacts.isAddonOwn("own:9", "movie", null))
        assertFalse(AskedFacts.isAddonOwn("tt9", "movie", "o"))
        assertTrue(AskedFacts.isAddonOwn("x", "channel", null))
    }

    @Test fun anAddonThatCantBeReadIsNone() {
        assertNull(Addon.of(json("""{"transportUrl":"https://a.test/manifest.json"}""")))
        assertNull(Addon.of(json("""{"transportUrl":"https://a.test/manifest.json","manifest":{"name":"A"}}""")))
        val a = Addon.of(json("""{"transportUrl":"https://a.test/manifest.json","manifest":{"types":["movie"],"idPrefixes":null,"resources":["stream"]}}"""))!!
        assertEquals(Addon("https://a.test", "Addon", listOf(Addon.Resource("stream", listOf("movie"), null))), a)
        assertTrue(a.serves("stream", "movie", "anything"))
        assertFalse(a.serves("stream", "series", "anything"))
        // What follows a "?" can be the addon's sign-in.
        val signed = Addon.of(json("""{"transportUrl":"https://a.test/manifest.json?token=x","manifest":{"types":["movie"],"resources":["stream"]}}"""))!!
        assertEquals("https://a.test?token=x", signed.base)
        val http = StubHTTP { HTTPResponse(200, """{"streams":[]}""") }
        runBlocking { AddonClient(http).answers(listOf(signed), SourceQuestion("movie", listOf("tt1")), StreamChoices()).answers.collect() }
        assertEquals(listOf("https://a.test/stream/movie/tt1.json?token=x"), http.sent.map { it.url })
        // The two Harbor asks by itself are nobody's own addon, and an address is only kept as its digest.
        assertNull(Addon.origin("https://v3-cinemeta.strem.io"))
        assertFalse(a.origin!!.contains("a.test"))
    }

    // Anime entries

    @Test fun looksAnimeUpOnceAndThroughItsSeasons() = runBlocking {
        val clock = TestClock()
        val store = MemoryStore()
        val http = StubHTTP { r ->
            val u = r.url
            when {
                "imdb_id=tt1" in u -> HTTPResponse(200, """{"mappings":{"kitsu_id":10,"anidb_id":100,"thetvdb_id":500,"imdb_id":"tt1"},"episodes":{"1":{"seasonNumber":1,"episodeNumber":1}}}""")
                "kitsu_id=20" in u -> HTTPResponse(200, """{"mappings":{"kitsu_id":20},"episodes":{"1":{"seasonNumber":2,"episodeNumber":1},"2":{"seasonNumber":2,"episodeNumber":2}}}""")
                "relations.yuna.moe" in u -> HTTPResponse(200, """{"kitsu":20,"anidb":200}""")
                u.endsWith(".xml") -> HTTPResponse(
                    200, """<anime anidbid="100" tvdbid="500" defaulttvdbseason="1" imdbid="tt1"><name>a</name></anime><anime anidbid="200" tvdbid="500" defaulttvdbseason="2" imdbid=""></anime>""",
                )
                "imdb_id=tt9" in u -> throw Unreachable()
                else -> HTTPResponse(404, "")
            }
        }
        val entries = AnimeSourceNames(http, store, now = clock.read)
        suspend fun find(id: String, s: Int, e: Int) = entries.entry(id, null, StreamEpisode(s, e), "A", known = true)
        assertEquals("kitsu:10:1", find("tt1", 1, 1))
        assertEquals("kitsu:20:2", find("tt1", 2, 2))
        val before = http.sent.size
        assertEquals("kitsu:20:2", find("tt1", 2, 2))
        assertEquals("kitsu:20:2", AnimeSourceNames(http, store, now = clock.read).entry("tt1", null, StreamEpisode(2, 2), "A", known = true))
        assertEquals(before, http.sent.size)
        // A miss is believed for six hours, and one that nobody answered not at all.
        assertNull(find("tt5", 1, 1))
        val missed = http.sent.size
        assertNull(find("tt5", 1, 1))
        assertEquals(missed, http.sent.size)
        clock.advance(7 * 60 * 60 * 1000)
        assertNull(find("tt5", 1, 1))
        assertTrue(http.sent.size > missed)
        assertNull(find("tt9", 1, 1))
        val failed = http.sent.size
        assertNull(find("tt9", 1, 1))
        assertTrue(http.sent.size > failed)
        assertFalse(AnimeSourceNames.eligible("tt1", StreamEpisode(0, 1)))
        assertFalse(AnimeSourceNames.eligible("own:1", StreamEpisode(1, 1)))
    }

    /** Also when the answer was there before anybody could wait for it. */
    @Test fun aLookupNobodyAnsweredIsNotGivenAgain() = runBlocking {
        val http = StubHTTP { throw Unreachable() }
        val entries = AnimeSourceNames(http, MemoryStore(), scope = CoroutineScope(Dispatchers.Unconfined))
        repeat(3) { n ->
            assertNull(entries.entry("tt9", null, StreamEpisode(1, 1), "A", known = false))
            assertEquals(n + 1, http.sent.size)
        }
    }

    @Test fun theListOfSharedShowsIsReadBackAsItWasWritten() {
        val xml = """<anime anidbid="7" tvdbid="5" defaulttvdbseason="1" imdbid="tt3"></anime><anime anidbid="8" tvdbid="movie" tmdbseason="2" imdbid="tt3"/><anime anidbid="9" tvdbid="5" defaulttvdbseason="a" imdbid=""/>"""
        val once = SharedShows.of(xml, at = 5)
        for (s in listOf(once, SharedShows.of(once.json.toString())!!)) {
            assertEquals(5, s.at)
            assertEquals(7, s.anidb("tt3"))
            assertEquals(listOf(7), s.entries("5", season = 1, but = null))
            assertEquals(listOf(8), s.entries("tt3", season = 2, but = 7))
            assertEquals(emptyList<Int>(), s.entries("5", season = 1, but = 7))
        }
        assertNull(SharedShows.of("<html>"))
    }

    @Test fun anAnimesNamesAndItsPlaceOnImdb() = runBlocking {
        val http = StubHTTP { r ->
            when {
                r.url.endsWith("/anime/7") -> HTTPResponse(200, """{"data":{"attributes":{"titles":{"en":"Attack","en_jp":"Shingeki","ja_jp":"進撃"},"canonicalTitle":"attack","abbreviatedTitles":["AoT"]}}}""")
                // Whatever it is asked, the answer is about one show.
                "relations.yuna.moe" in r.url -> HTTPResponse(200, """{"kitsu":7,"myanimelist":16498}""")
                "kitsu_id=7" in r.url -> HTTPResponse(200, """{"mappings":{"imdb_id":"tt2"},"episodes":{"3":{"seasonNumber":1,"episodeNumber":3}}}""")
                "filter%5Btext%5D=New%20Show" in r.url -> HTTPResponse(200, """{"data":[{"id":"5","attributes":{"subtype":"movie","titles":{"en":"New Show"}}},{"id":"6","attributes":{"subtype":"TV","canonicalTitle":"Néw show!"}}]}""")
                else -> HTTPResponse(404, "")
            }
        }
        val a = AnimeSourceNames(http, MemoryStore())
        assertEquals(listOf("Attack", "Shingeki", "進撃", "AoT"), a.names(kitsu = 7))
        assertEquals(listOf(7, 9, null), listOf(a.kitsu("mal:16498"), a.kitsu("kitsu:9:1"), a.kitsu("mal:1")))
        assertEquals(AnimeSourceNames.ImdbPlace("tt2", SeasonEpisode(1, 3)), a.imdb(kitsu = 7, episode = 3))
        assertNull(a.imdb(kitsu = 7, episode = 4))
        assertEquals("kitsu:6:2", a.entry("mal:77", null, StreamEpisode(1, 2), "New Show", known = true))
    }
}
