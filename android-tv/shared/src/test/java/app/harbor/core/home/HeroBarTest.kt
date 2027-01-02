package app.harbor.core.home

import app.harbor.core.browse.Answer
import app.harbor.core.browse.BrowseClock
import app.harbor.core.browse.Browsing
import app.harbor.core.browse.Fetch
import app.harbor.core.browse.HeroFeed
import app.harbor.tv.Meta
import java.time.ZoneOffset
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Test

class HeroBarTest {
    private val asked = ArrayList<String>()

    /** 2 January 2027, and `days` after. */
    private fun clock(days: Int = 0) = BrowseClock({ 1_798_891_200_000L + days * 86_400_000L }, ZoneOffset.UTC)

    private fun title(id: Int, name: String, date: String, score: Double = 7.5, votes: Int = 900, genre: Int = 18) =
        """{"id":$id,"title":"$name","name":"$name","backdrop_path":"/b","release_date":"$date","first_air_date":"$date","vote_average":$score,"vote_count":$votes,"genre_ids":[$genre]}"""

    private fun dates(vararg of: Pair<Int, String>) =
        """{"release_dates":{"results":[{"iso_3166_1":"US","release_dates":[${of.joinToString(",") { """{"type":${it.first},"release_date":"${it.second}T00:00:00.000Z"}""" }}]}]}}"""

    private fun lists(key: String?, days: Int = 0, answer: (String) -> String?) = HeroLists(
        Browsing.of(null, key, null, Fetch { url, _, _ -> asked += url; answer(url)?.let { Answer(200, it) } ?: Answer(404, "") }, clock(days)),
        { null }, Fetch { _, _, _ -> Answer(404, "") }, "",
    )

    @Test
    fun `only what can be watched at home and is well thought of stands large`() = runTest {
        val films = listOf(
            title(1, "Old", "2024-05-01"), title(2, "In cinemas", "2026-12-18"), title(3, "Home already", "2026-11-01"),
            title(4, "Home next week", "2026-11-02"), title(5, "Not out", "2027-05-01"), title(6, "Disliked", "2024-05-01", score = 5.9),
            title(7, "Hardly seen", "2024-05-01", votes = 12),
        )
        val shows = listOf(
            title(11, "Drama", "2020-01-01"), title(12, "Talk", "2020-01-01", genre = 10767), title(13, "Soap", "2020-01-01", genre = 10766),
            title(14, "New series", "2026-12-01", votes = 25), title(15, "Old and unseen", "2020-01-01", votes = 25), title(16, "Not aired", "2027-02-01"),
        )
        val got = lists("k") { url ->
            when {
                "/trending/movie/" in url -> """{"results":[${films.joinToString(",")}]}"""
                "/trending/tv/" in url -> """{"results":[${shows.joinToString(",")}]}"""
                "/movie/2?" in url -> dates(3 to "2026-12-18")
                "/movie/3?" in url -> dates(3 to "2026-11-01", 4 to "2026-12-20")
                "/movie/4?" in url -> dates(4 to "2027-01-09")
                else -> null
            }
        }.of(HeroFeed.TRENDING)
        assertEquals(listOf(setOf("Old", "Home already"), setOf("Drama", "New series"), emptySet<String>()), got.map { l -> l.map(Meta::name).toSet() })
        assertFalse(asked.any { "/movie/1?" in it })
    }

    @Test
    fun `another day starts at another title`() = runTest {
        val films = (1..5).joinToString(",") { title(it, "F$it", "2024-05-01") }
        suspend fun first(days: Int) = lists("k", days) { url -> """{"results":[$films]}""".takeIf { "/trending/movie/" in url } }.of(HeroFeed.TRENDING)[0].first().name
        assertEquals(first(0), first(0))
        assertNotEquals(first(0), first(1))
    }

    @Test
    fun `without TMDB a film has to have been out for a while and not be rated badly`() = runTest {
        fun film(id: Int, name: String, extra: String) = """{"id":"tt$id","type":"movie","name":"$name",$extra}"""
        val metas = listOf(
            film(1, "Old", """"released":"2024-05-01T00:00:00.000Z""""), film(2, "New", """"released":"2026-12-18T00:00:00.000Z""""),
            film(3, "This year", """"releaseInfo":"2027""""), film(4, "Years ago", """"releaseInfo":"2019""""),
            film(5, "Poor", """"releaseInfo":"2019","imdbRating":"4.8""""),
        ).joinToString(",")
        val got = lists(null) { url -> """{"metas":[$metas]}""".takeIf { "/movie/" in url } }.of(HeroFeed.TRENDING)
        assertEquals(setOf("Old", "Years ago"), got[0].map(Meta::name).toSet())
    }
}
