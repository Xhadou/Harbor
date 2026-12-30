package app.harbor.core.tracking

import app.harbor.core.Fixtures
import app.harbor.core.streams.array
import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.core.titles.SeasonEpisode
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AnimeEntriesTest {
    private val asked = mutableListOf<String>()
    private val now = java.time.Instant.parse("2026-01-01T00:00:00Z").toEpochMilli()

    /** ani.zip and AniList stood in for: a first entry of two seasons of three, and a third season of its own. */
    private val entries = AnimeEntries { r ->
        val url = r.url.toString()
        val body = r.body?.let { b -> Buffer().also(b::writeTo).readUtf8() }.orEmpty()
        asked += url
        fun episodes(vararg at: Pair<Int, Int>) = at.withIndex().joinToString(",") { (i, e) -> """"${i + 1}":{"seasonNumber":${e.first},"episodeNumber":${e.second}}""" }
        when {
            "imdb_id=tt1" in url || "anilist_id=10" in url ->
                200 to """{"mappings":{"kitsu_id":1,"anilist_id":10,"mal_id":100},"episodes":{${episodes(1 to 1, 1 to 2, 1 to 3, 2 to 1, 2 to 2, 2 to 3)}}}"""
            "anilist_id=30" in url -> 200 to """{"mappings":{"kitsu_id":3,"anilist_id":30,"mal_id":300},"episodes":{"1":{},"2":{}}}"""
            "graphql.anilist.co" in url -> 200 to if ("\"id\":10" in body) """{"data":{"Media":{"relations":{"edges":[
                {"relationType":"SEQUEL","node":{"id":30,"format":"TV","seasonYear":2025}},{"relationType":"SEQUEL","node":{"id":99,"format":"MOVIE","seasonYear":2024}}]}}}}""" else """{"data":{"Media":{"relations":{"edges":[]}}}}"""
            else -> 404 to "{}"
        }
    }

    private fun video(s: Int, e: Int, day: String = "2025-01-01") = Video(id = "tt1:$s:$e", season = s, episode = e, released = "${day}T00:00:00.000Z")
    private val show = Meta(id = "tt1", type = "series", name = "Anime", videos = listOf(video(0, 1), video(1, 1), video(1, 2), video(2, 1), video(3, 1), video(3, 2, "2026-06-01")))
    private fun ticked(vararg at: Pair<Int, Int>) = runBlocking { entries.ticked(show, at.toList(), now).map { it.ids.mal to it.episode } }

    @Test fun eachEntryStandsAtItsFurthestEpisode() {
        assertEquals(listOf(100 to 4), ticked(1 to 1, 2 to 1, 1 to 2))
        assertEquals(listOf(100 to 2, 300 to 1), ticked(1 to 2, 3 to 1))
    }

    @Test fun whatIsNotOutAndExtrasDontCount() {
        assertEquals(emptyList<Any>(), ticked(0 to 1, 3 to 2))
        assertEquals(emptyList<String>(), asked)
    }

    @Test fun whatNoListHasMovesNothing() = runBlocking {
        assertEquals(emptyList<AnimeAt>(), entries.ticked(show.copy(id = "tt2", videos = listOf(video(1, 1).copy(id = "tt2:1:1"))), listOf(1 to 1), now))
    }

    // What is played, by the title's IMDb or TMDB number.

    /** `pages` by what is asked of ani.zip, `sequels` by AniList's numbers; what is in neither isn't known there, `broken` can't be reached. */
    private fun played(
        pages: Map<String, String>, sequels: Map<Int, List<Int>>, ids: List<String>, at: Pair<Int, Int>?, film: Boolean = false, videoId: String = ids[0], broken: String? = null,
        aired: Pair<Int, Int>? = null, arm: String? = null,
    ): AnimeAt? = runBlocking {
        val entries = AnimeEntries { r ->
            val url = r.url.toString()
            if (broken != null && broken in url) throw java.io.IOException("no answer")
            when {
                "api.ani.zip" in url -> pages[url.substringAfter('?')]?.let { 200 to it } ?: (404 to "{}")
                "graphql.anilist.co" in url -> {
                    val n = Regex("\"id\":(\\d+)").find(Buffer().also { r.body!!.writeTo(it) }.readUtf8())!!.groupValues[1].toInt()
                    val edges = sequels[n].orEmpty().withIndex().joinToString(",") { (i, id) -> """{"relationType":"SEQUEL","node":{"id":$id,"format":"TV","seasonYear":${2014 + i}}}""" }
                    200 to """{"data":{"Media":{"relations":{"edges":[$edges]}}}}"""
                }
                arm != null && url == "https://relations.yuna.moe/api/ids" && r.method == "POST" -> 200 to arm
                else -> 404 to "{}"
            }
        }
        entries.at(ids, videoId, at?.let { SeasonEpisode(it.first, it.second) }, film, aired?.let { SeasonEpisode(it.first, it.second) })
    }

    private fun page(n: Int, type: String, imdb: String?, season: Int?, from: Int, count: Int) =
        """{"mappings":{"anilist_id":$n,"mal_id":${n * 10},"type":"$type","imdb_id":${imdb?.let { "\"$it\"" }}},"episodes":{${(0 until count).joinToString(",") { """"${it + 1}":{${season?.let { s -> "\"seasonNumber\":$s,\"episodeNumber\":${from + it}" }.orEmpty()}}""" }}}}"""

    private val first = page(1, "TV", "tt1", 1, 1, 25)
    private val seasons = mapOf(
        "imdb_id=tt1" to first, "themoviedb_id=7" to first,
        "anilist_id=2" to page(2, "TV", "tt1", 2, 1, 12),
        // The third season in two parts, as they aired.
        "anilist_id=3" to page(3, "TV", "tt1", 3, 1, 12), "anilist_id=4" to page(4, "TV", "tt1", 3, 13, 10),
        "anilist_id=5" to page(5, "TV", "tt1", 4, 1, 16),
        "imdb_id=tt5" to page(50, "MOVIE", "tt5", 0, 2, 1),
    )
    private val line = mapOf(1 to listOf(2, 3, 4, 5))
    private fun mal(at: AnimeAt?) = at?.let { it.ids.mal to it.episode }

    @Test fun anEpisodePlayedIsCountedInTheEntryOfItsSeason() {
        for (id in listOf("tt1", "tmdb:tv:7")) {
            assertEquals(10 to 5, mal(played(seasons, line, listOf(id), 1 to 5)))
            assertEquals(20 to 3, mal(played(seasons, line, listOf(id), 2 to 3)))
        }
    }

    @Test fun aSeasonInTwoPartsAndTheOneAfterItAreFoundByWhatTheEntriesSay() {
        assertEquals(30 to 12, mal(played(seasons, line, listOf("tt1"), 3 to 12)))
        assertEquals(40 to 1, mal(played(seasons, line, listOf("tt1"), 3 to 13)))
        assertEquals(50 to 1, mal(played(seasons, line, listOf("tt1"), 4 to 1)))
    }

    @Test fun aFilmOfTheSeriesIsItsOwnEntry() {
        assertEquals(500 to 1, mal(played(seasons, line, listOf("tmdb:movie:7", "tt5"), null, film = true)))
        assertNull("a film IMDb's number of which is a whole show's", played(seasons, line, listOf("tt1"), null, film = true))
        assertNull("only its TMDB number, which may be a show's", played(seasons, line, listOf("tmdb:movie:7"), null, film = true))
        assertNull("a show found as a film", played(seasons, line, listOf("tt5"), 1 to 1))
    }

    @Test fun whatIsNotCertainMovesNothing() {
        assertNull("an extra", played(seasons, line, listOf("tt1"), 0 to 2))
        assertNull("no number", played(seasons, line, listOf("tt1"), null))
        assertNull("past the first season's end", played(seasons, line, listOf("tt1"), 1 to 26))
        assertNull("a season nobody has", played(seasons, line, listOf("tt1"), 5 to 1))
        assertNull("not an anime", played(seasons, line, listOf("tt9"), 1 to 1))
        assertNull("the sequel's page out of reach", played(seasons, line, listOf("tt1"), 2 to 3, broken = "anilist_id=2"))
        val shared = mapOf("themoviedb_id=8" to page(9, "OVA", null, null, 1, 1), "themoviedb_id=7" to page(9, "TV", "tt4", 1, 1, 12))
        assertNull("a film's TMDB number is this show's too", played(shared, line, listOf("tmdb:tv:8"), 1 to 1))
        assertNull("IMDb says it is another", played(shared, line, listOf("tmdb:tv:7", "tt1"), 1 to 1))
    }

    /** The addon counts on through the seasons, and says where IMDb has the episode. */
    @Test fun whereAnEpisodeAiredDecidesUnlessItsNumberLeadsElsewhere() {
        assertEquals(20 to 3, mal(played(seasons, line, listOf("tt1"), 1 to 28, aired = 2 to 3)))
        assertEquals(20 to 3, mal(played(seasons, line, listOf("tt1"), 2 to 3, aired = 2 to 3)))
        assertNull("its own number is another episode's", played(seasons, line, listOf("tt1"), 1 to 3, aired = 2 to 3))
        assertNull("not yet listed where it aired, and its own number is another episode's", played(seasons, line, listOf("tt1"), 2 to 3, aired = 2 to 13))
        assertNull("nobody has it where it aired", played(seasons, line, listOf("tt1"), 2 to 3, aired = 5 to 1))
        assertEquals("where its own number would only be guessed at", 20 to 3, mal(played(seasons, line, listOf("tt1"), 3 to 40, aired = 2 to 3)))
        assertNull("aired as an extra", played(seasons, line, listOf("tt1"), 1 to 3, aired = 0 to 3))
        assertEquals("an entry counts for itself", 20 to 5, mal(played(seasons, line, listOf("anilist:2"), 1 to 5, videoId = "anilist:2:5", aired = 1 to 1)))
    }

    @Test fun anEpisodeTickedIsCountedWhereItAired() = runBlocking {
        val counted = video(1, 7).copy(imdbSeason = 3, imdbEpisode = 1)
        assertEquals(listOf(300 to 1), entries.furthest(listOf("tt1"), listOf(counted)).map { it.ids.mal to it.episode })
    }

    @Test fun aSequelTooNewToBePlacedIsTakenByItsTurn() {
        val new = seasons + ("anilist_id=2" to page(2, "TV", null, null, 1, 3))
        assertEquals(20 to 2, mal(played(new, line, listOf("tt1"), 2 to 2)))
        assertEquals(2 to 4, played(seasons - "anilist_id=2", line, listOf("tt1"), 2 to 4)?.let { it.ids.aniList to it.episode })
    }

    @Test fun anEpisodeJustOutIsCountedOnFromItsSeasonsLastEntry() {
        assertEquals(20 to 13, mal(played(seasons, line, listOf("tt1"), 2 to 13)))
        assertEquals(40 to 11, mal(played(seasons, line, listOf("tt1"), 3 to 23)))
    }

    @Test fun theNumbersAPageLacksAreTakenOnlyFromAnAnswerAboutTheSameShow() {
        val lacking = mapOf("kitsu_id=7" to """{"mappings":{"kitsu_id":7,"mal_id":70}}""")
        fun ids(arm: String) = played(lacking, emptyMap(), listOf("kitsu:7"), 1 to 5, videoId = "kitsu:7:5", arm = arm)
        assertEquals(AnimeAt(AnimeEntryIds(7, 77, 70), 5), ids("""{"kitsu":7,"anilist":77,"myanimelist":71}"""))
        assertEquals(AnimeAt(AnimeEntryIds(7, null, 70), 5), ids("""{"kitsu":11200,"anilist":21264,"myanimelist":31223}"""))
        assertEquals(AnimeAt(AnimeEntryIds(7, null, 70), 5), ids("null"))
    }

    // What the walk through a show's entries does when it can't see all of them (AnimeChainTests).

    /** Attack on Titan of the golden file: its third and fourth seasons are two entries each, 146 isn't listed yet. */
    private fun titan(down: Int? = null, gap: Boolean = false): AnimeEntries {
        val pages = Fixtures.json("anime-entries").obj!!["pages"].obj!!
        return AnimeEntries { r ->
            val url = r.url.toString()
            when {
                "graphql.anilist.co" in url -> {
                    val first = "\"id\":140" in Buffer().also { r.body!!.writeTo(it) }.readUtf8()
                    val edges = if (first) (141..146).joinToString(",") { """{"relationType":"SEQUEL","node":{"id":$it,"format":"TV","seasonYear":${2000 + it}}}""" } else ""
                    if (gap && !first) 503 to "" else 200 to """{"data":{"Media":{"relations":{"edges":[$edges]}}}}"""
                }
                "imdb_id=" in url -> 200 to pages["40"].toString()
                down != null && "anilist_id=$down" in url -> 503 to ""
                else -> pages["${(url.substringAfterLast('=').toIntOrNull() ?: 0) - 100}"]?.let { 200 to it.toString() } ?: (404 to "{}")
            }
        }
    }
    private suspend fun AnimeEntries.at(s: Int, e: Int) = at(listOf("tt1"), "tt1:$s:$e", SeasonEpisode(s, e), film = false)

    @Test fun aPageOutOfReachIsNoReasonToGuess() = runBlocking {
        val e = titan(down = 144)
        assertNull(e.at(4, 1))
        assertNull(e.at(5, 1))
        // What is found is certain all the same.
        assertEquals(245, e.at(4, 17)?.ids?.mal)
    }

    @Test fun aChainWithGapsOnlyFinds() = runBlocking {
        val e = titan(gap = true)
        assertEquals(244, e.at(4, 1)?.ids?.mal)
        assertNull(e.at(5, 1))
    }

    @Test fun aSeasonOfTwoEntriesIsTickedByEach() = runBlocking {
        assertEquals(listOf(242 to 12, 243 to 1, 244 to 1), titan().furthest(listOf("tt1"), listOf(video(3, 12), video(3, 13), video(4, 1))).map { it.ids.mal to it.episode })
    }

    @Test fun whatHasNoYearYetComesLast() = runBlocking {
        fun node(id: Int, year: Int?) = """{"relationType":"SEQUEL","node":{"id":$id,"format":"TV","seasonYear":$year}}"""
        val edges = mapOf(1 to node(5, null) + "," + node(2, 2020), 2 to node(3, 2021))
        fun ask(id: Int) = Json.parseToJsonElement("""{"relations":{"edges":[${edges[id].orEmpty()}]}}""").obj
        assertEquals(AnimeChain(listOf(2, 3, 5)), AnimeSequels.after(1) { ask(it) })
        assertEquals(AnimeChain(listOf(2, 5), whole = false), AnimeSequels.after(1) { if (it == 2) null else ask(it) })
    }

    @Test fun aTitleOfTheAnimeSitesIsItsOwnEntry() {
        assertEquals(20 to 5, mal(played(seasons, line, listOf("anilist:2"), 1 to 5, videoId = "anilist:2:5")))
        assertEquals(20 to 1, mal(played(seasons, line, listOf("anilist:2"), null, film = true)))
        assertNull(played(seasons, line, listOf("anilist:2"), null))
    }

    /** The Mac's answers, but where the episode's own number leads elsewhere than where it aired. */
    @Test fun theMacsAnswers() {
        val f = Fixtures.json("anime-entries").obj!!
        val pages = f["pages"].obj!!
        val byAniList = pages.values.associate { "anilist_id=${it.path("mappings", "anilist_id").looseInt}" to it.toString() }
        val sequels = f["sequels"].obj!!.map { (k, v) -> k.toInt() to v.array!!.map { it.looseInt!! } }.toMap()
        var asked = 0
        for (a in f["asks"].array!!) {
            val aired = a.path("aired").array?.map { it.looseInt!! }?.let { (s, e) -> s to e }
            val (s, e) = a.path("listed").array!!.map { it.looseInt!! }
            val base = a.path("base").looseInt
            val got = played(byAniList + ("imdb_id=tt1" to pages["$base"].toString()), sequels, listOf("tt1"), s to e, videoId = "tt1:$s:$e", aired = aired)
            val want = a.path("entry", "id").content?.let { it to a.path("entry", "episode").looseInt }
            assertEquals("$a", want.takeUnless { base == 1 && aired != null }, got?.let { (it.ids.kitsu?.let { k -> "kitsu:$k" } ?: "anilist:${it.ids.aniList}") to it.episode })
            asked++
        }
        assertEquals(33, asked)
    }
}
