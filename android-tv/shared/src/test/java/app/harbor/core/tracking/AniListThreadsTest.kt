package app.harbor.core.tracking

import app.harbor.core.titles.CommentFailure
import app.harbor.core.titles.TrackedIds
import app.harbor.core.streams.at
import app.harbor.core.streams.looseInt
import app.harbor.tv.FakePrefs
import app.harbor.tv.Parser
import app.harbor.tv.Tracker
import app.harbor.tv.TrackerSession
import app.harbor.tv.Trackers
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonElement
import okhttp3.Request
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AniListThreadsTest {
    private val film = TrackedIds(imdb = "tt1", tmdb = 5, isMovie = true, isAnime = false)
    private val sent = mutableListOf<Request>()

    private fun calls(vararg signedIn: Tracker, answer: (Request) -> Pair<Int, String>): TrackerCalls {
        val trackers = Trackers(FakePrefs(), "test")
        val later = System.currentTimeMillis() + 100L * 24 * 3600 * 1000
        signedIn.forEach { trackers.save("me", it, TrackerSession("old", expiresAt = later, username = "me", userId = 7)) }
        return TrackerCalls(trackers, "test", { r -> sent += r; answer(r) })
    }

    private fun text(r: Request): String = Buffer().also { r.body?.writeTo(it) }.readUtf8()
    private fun body(r: Request): JsonElement = Parser.parseToJsonElement(text(r))

    private inline fun <reified T : Throwable> thrown(block: () -> Unit): T {
        try {
            block()
        } catch (e: Throwable) {
            if (e is T) return e
            throw e
        }
        throw AssertionError("nothing thrown")
    }

    @Test fun anAnimeHasAniListsThreadsInstead() = runTest {
        val anime = TrackedIds(imdb = "tt9", aniList = 20958, isMovie = false, isAnime = true)
        val calls = calls(Tracker.AniList) { r ->
            if ("threads(" in text(r)) {
                200 to """{"data":{"Page":{"threads":[{"id":1,"title":"T","bodyHtml":"<p>Hi</p>","replyCount":3,"viewCount":8,"isLocked":true,"isSticky":false,"createdAt":10,"siteUrl":"https://anilist.co/x","user":{"id":2,"name":"n"}},{"id":2}],"pageInfo":{"hasNextPage":true}}}}"""
            } else {
                200 to """{"data":{"Page":{"threadComments":[{"id":4,"commentHtml":"<p>A</p>","likeCount":1,"isLiked":true,"createdAt":11,"user":{"id":7,"name":"me"}}]}}}"""
            }
        }
        assertNull(AniListThreads.of(calls, "me", film))
        val t = AniListThreads.of(calls, "me", anime)!!
        val (threads, more) = t.list(1)
        assertTrue(more)
        assertTrue(threads.single().locked)
        assertEquals(10_000L, threads.single().at)
        assertEquals("Hi", threads.single().text?.plain)
        assertEquals(20958, body(sent.last()).path("variables", "media").looseInt)
        val c = t.comments(1).single()
        assertTrue(c.liked && c.mine)
    }

    /** GraphQL refuses with a 200. */
    @Test fun aniListsRefusalSaysWhy() = runTest {
        val calls = calls(Tracker.AniList) { 200 to """{"data":{"SaveThreadComment":null},"errors":[{"message":"validation","validation":{"comment":["Too short."]}}]}""" }
        val t = AniListThreads.of(calls, "me", TrackedIds(aniList = 1, isMovie = false, isAnime = true))!!
        assertEquals("Too short.", thrown<CommentFailure> { t.write("a", 1) }.said)
    }
}
