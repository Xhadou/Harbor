package app.harbor.core.tracking

import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.runBlocking
import okio.Buffer
import org.junit.Assert.assertEquals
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
}
