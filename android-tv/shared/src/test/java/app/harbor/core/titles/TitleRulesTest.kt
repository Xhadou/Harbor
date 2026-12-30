package app.harbor.core.titles

import app.harbor.tv.Ratings
import app.harbor.tv.TitleRatings
import app.harbor.tv.Video
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TitleRulesTest {
    private val all = TitleRatings(rtCritics = 59, rtAudience = 84, letterboxd = 3.44, metacritic = 40, trakt = 81, mdblist = 73.6)
    private fun line(settings: JsonObject?, movie: Boolean = true, anime: Boolean = false) =
        TitleScore.line("8.5", "7.3", 59, all, 8.25, 7.04, "tt1", movie, anime, settings).map { it.id }

    @Test fun twoScoresAndThreeForAnime() {
        assertEquals(listOf("imdb", "rt"), line(null))
        assertEquals(listOf("mal", "imdb", "rt"), line(null, anime = true))
        val off = JsonObject(mapOf("showImdbDetail" to JsonPrimitive(false), "showRtDetail" to JsonPrimitive(false)))
        assertEquals(listOf("letterboxd", "metacritic"), line(off))
        assertEquals(listOf("tmdb", "trakt"), line(off, movie = false))
    }

    @Test fun mdblistsOwnScoreHasASwitchLikeTheOthers() {
        val others = listOf("Imdb", "Rt", "Letterboxd", "Metacritic", "Tmdb", "Trakt", "RtAudience", "Simkl").associate { "show${it}Detail" to JsonPrimitive(false) }
        val got = Ratings.parse(null, Json.parseToJsonElement("""{"score_average":0,"score":74,"ratings":[]}""").jsonObject)
        fun line(settings: Map<String, JsonPrimitive>) = TitleScore.line(null, "7.3", null, got, imdb = "tt1", movie = true, anime = false, settings = JsonObject(settings))
        assertEquals(listOf("mdblist" to "74"), line(others).map { it.id to it.text })
        assertEquals(emptyList<String>(), line(others + ("showMdblistDetail" to JsonPrimitive(false))).map { it.id })
    }

    @Test fun onlyWhatIsOutCounts() {
        fun v(s: Int, e: Int, released: String?) = Video(id = "tt1:$s:$e", season = s, episode = e, released = released)
        val now = 1_700_000_000_000
        val list = releasedEpisodes(listOf(v(1, 3, "2030-01-01T00:00:00.000Z"), v(1, 2, "2023-02-01T00:00:00.000Z"), v(1, 1, null), v(0, 1, "2020-01-01T00:00:00.000Z"), v(1, 4, null)), now)
        assertEquals(listOf(1, 2), list.map { it.episode })
    }

    @Test fun theNumbersUnderALongSeason() {
        assertEquals(listOf(1, null, 3, 4, 5, null, 8), EpisodePages.window(3, 8).map { p -> p?.plus(1) })
        assertEquals(50 until 73, EpisodePages.range(9, 73))
    }

    @Test fun fillersAreRead() {
        val html = """<div class="filler"><span class="Label">Filler Episodes:</span><span class="Episodes"><a>33</a>, <a>50</a>,&nbsp;<a>64-66</a>, 0, x, 9-7</span></div>"""
        assertEquals(setOf(33, 50, 64, 65, 66), AnimeFillers.read(html))
        assertEquals(listOf("bleach-tv", "bleach"), AnimeFillers.slugs(listOf("Bleach"), null))
    }

    @Test fun aStoryIsTakenInTheLanguageThenInEnglish() {
        val de = SeasonStory.of("Auf Deutsch", "de")
        val en = SeasonStory.of("In English", "en")
        val ja = SeasonStory.of("日本語", "ja")
        assertEquals(en, SeasonStory.best(listOf(ja, en), "de"))
        assertEquals(de, SeasonStory.best(listOf(ja, en, de), "de"))
        assertNull(SeasonStory.best(listOf(ja), "de"))
    }
}
