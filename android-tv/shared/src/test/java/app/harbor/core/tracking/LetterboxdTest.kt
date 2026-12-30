package app.harbor.core.tracking

import app.harbor.core.streams.array
import app.harbor.core.streams.content
import app.harbor.core.streams.looseInt
import app.harbor.core.streams.obj
import app.harbor.tv.Parser
import java.util.Base64
import java.util.Collections
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import okhttp3.Request
import okio.Buffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LetterboxdTest {
    private class FakeSignins : Signins {
        val kept = mutableMapOf<Pair<String, String>, String>()
        private val sources = mutableMapOf<Pair<String, String>, String>()
        override fun signin(profile: String, key: String) = kept[profile to key]
        override fun source(profile: String, key: String) = sources[profile to key] ?: "own"
        override fun keep(owner: String, key: String, value: String?, quiet: Boolean) {
            if (value == null) kept.remove(owner to key) else kept[owner to key] = value
        }
        override fun connectOwn(profile: String, key: String, value: String) {
            sources[profile to key] = "own"
            keep(profile, key, value)
        }
    }

    private class FakeSend(private val answer: (Request) -> Pair<Int, String>) : Send {
        val sent: MutableList<Request> = Collections.synchronizedList(mutableListOf<Request>())
        val last: String get() = sent.last().url.toString()
        override fun invoke(r: Request): Pair<Int, String> {
            sent += r
            return answer(r)
        }
    }

    private val clock = 1_800_000_000_000L
    private val signins = FakeSignins()
    private fun made(http: Send) = Letterboxd(signins, http) { clock }
    private fun json(text: String): JsonObject = Parser.parseToJsonElement(text).obj!!
    private fun choice(text: String) = LetterboxdChoice(json("""{"letterboxd":$text}"""))

    @Test fun theChoiceKeepsWhatItDoesntKnow() {
        val c = choice("""{"enabled":true,"mode":"public","username":"kay","selectedCatalogs":["letterboxd-watchlist","letterboxd-top250"],"listRefs":[],"hiddenCatalogs":[],"catalogOrder":[],"later":5}""")
        assertTrue(c.enabled && !c.full && c.ratingsOnPosters)
        c.add(LetterboxdChoice.List("42", "Best", "ann", 12))
        assertEquals("letterboxd-list-42", c.picked.last())
        val o = c.stored
        assertEquals(5, o["later"].looseInt)
        // The address the released app builds from the same choice.
        val text = String(Base64.getUrlDecoder().decode(o["encodedConfig"].content!!))
        assertEquals(json("""{"u":"kay","c":{"popular":false,"top250":true,"watchlist":true},"l":["42"],"r":true}"""), json(text))
        c.remove(c.lists[0])
        assertTrue(c.lists.isEmpty())
        assertEquals(listOf("letterboxd-watchlist", "letterboxd-top250"), c.picked)
    }

    @Test fun signingInAsksForTheCodeAndKeepsNoPassword() = runTest {
        val http = FakeSend { r ->
            if (r.url.encodedPath.endsWith("/auth/login")) {
                val body = Buffer().also { r.body!!.writeTo(it) }.readUtf8()
                if ("totp" in body) 200 to """{"userToken":"tok","user":{"id":"u1","username":"kay","displayName":"Kay"},"lists":[{"id":"1"}]}"""
                else 401 to """{"code":"2FA_REQUIRED","error":"code"}"""
            } else 200 to "{}"
        }
        val l = made(http)
        val c = choice("""{"enabled":true,"mode":"full","selectedCatalogs":["letterboxd-diary"]}""")
        assertEquals(Letterboxd.SignIn.NeedsCode, l.signIn("me", "kay", "secret", null, c))
        assertEquals(Letterboxd.SignIn.Done("kay"), l.signIn("me", "kay", "secret", "123456", c))
        val kept = signins.kept["me" to Letterboxd.KEY]!!
        assertFalse("secret" in kept)
        assertEquals(json("""{"userToken":"tok","userId":"u1","username":"kay","displayName":"Kay","loginAt":$clock,"lists":[{"id":"1"}]}"""), json(kept))
        assertEquals("https://api.stremboxd.com/auth/preferences", http.last)
        // Told once; the same again is nothing new.
        l.tell("me", c)
        assertEquals(3, http.sent.size)
        assertTrue(l.active("me", c))
        l.disconnect("me")
        assertFalse(l.active("me", c))
    }

    @Test fun rowsComeInTheOrderArranged() = runTest {
        val http = FakeSend { r ->
            val url = r.url.toString()
            if (url.endsWith("manifest.json")) 200 to """{"id":"community.stremboxd","catalogs":[{"id":"letterboxd-watchlist","name":"kay's Watchlist"}]}"""
            else 200 to """{"metas":[${(1..if ("popular" in url) 3 else 5).joinToString(",") { """{"id":"tt$it","name":"F$it","year":2001}""" }}]}"""
        }
        val l = made(http)
        val c = choice("""{"enabled":true,"mode":"public","username":"kay","selectedCatalogs":["letterboxd-top250","letterboxd-popular","letterboxd-diary","letterboxd-watchlist","letterboxd-list-9"]}""")
        c.lists = listOf(LetterboxdChoice.List("9", "Best", "ann"))
        // Popular has too few films; the diary needs signing in.
        val rows = l.rows("me", c)
        assertEquals(listOf("kay's Watchlist", "Top 250", "Best · ann"), rows.map { it.name })
        assertEquals(listOf("letterboxd-letterboxd-watchlist", "letterboxd-letterboxd-top250", "letterboxd-letterboxd-list-9"), rows.map { it.id })
        assertEquals("2001", rows[0].items[0].releaseInfo)
        c.hidden = listOf("letterboxd-watchlist")
        assertEquals(2, l.rows("me", c).size)
        c.enabled = false
        assertTrue(l.rows("me", c).isEmpty())
    }

    @Test fun aFilmsStandingIsReadFromTheBridge() {
        val streams = Parser.parseToJsonElement("""[{"name":"Letterboxd","externalUrl":"https://letterboxd.com/film/heat/","description":"★ 4.27 / 5 (1.2M ratings)\n✓ Watched · ♥ Liked\nYour rating: ★★★★½ 4.5"},{"name":"Rate","externalUrl":"https://api.stremboxd.com/action/rate/x"},{"name":"W","externalUrl":"https://api.stremboxd.com/action/watchlist/x"}]""").array!!
        val f = Letterboxd.film(streams)
        assertEquals(4.27, f.rating!!, 1e-9)
        assertEquals(1_200_000, f.ratings)
        assertEquals(4.5, f.mine!!, 1e-9)
        assertTrue(f.watched && f.liked && !f.inWatchlist)
        assertEquals("https://letterboxd.com/film/heat/", f.page)
        assertNotNull(f.rate)
        assertNotNull(f.save)
        assertNull(f.like)
    }

    @Test fun marksAndRatingsGoToTheBridgeAlone() = runTest {
        val http = FakeSend { r -> (if ("/liked/" in r.url.encodedPath) 500 else 200) to "<p>ok</p>" }
        val l = made(http)
        val f = LetterboxdFilm()
        f.watch = "https://api.stremboxd.com/action/u1/watched/9?tok=a%2Bb&imdb=tt1&set=true"
        f.like = "https://api.stremboxd.com/action/u1/liked/9?tok=a"
        f.save = "https://elsewhere.test/action/u1/watchlist/9?tok=a"
        f.rate = "https://api.stremboxd.com/action/u1/rate/9?tok=a&imdb=tt1&more=1"
        assertTrue(l.set(Letterboxd.Mark.watched, false, f))
        assertEquals("https://api.stremboxd.com/action/u1/watched/9?tok=a%2Bb&imdb=tt1&set=false", http.last)
        assertFalse(l.set(Letterboxd.Mark.liked, true, f))
        assertFalse(l.set(Letterboxd.Mark.watchlist, true, f))
        assertEquals(2, http.sent.size)
        assertTrue(l.rate(3.5, f))
        assertEquals("https://api.stremboxd.com/action/u1/rate/9/submit?tok=a&imdb=tt1&rating=3.5", http.last)
        assertTrue(l.rate(null, f))
        assertTrue(http.last.endsWith("&rating=remove"))
        f.rate = "https://api.stremboxd.com/action/rate/x"
        assertFalse(l.rate(1.0, f))
    }

    private val review = """
        <article class="production-viewing -viewing"><a class="avatar -a40" href="/ann/"><img src="https://a.test/ann.jpg" alt="Ann"></a>
        <strong class="displayname">Ann &amp; Co</strong><span class="rating inline-rating"><svg class="glyph" aria-label="★★★½"></svg></span><time datetime="2026-01-02">2 Jan</time>
        <div class="body-text js-review-body" lang="en" data-full-text-url="/s/full-text/viewing:1/"><p>One<br>two&#8217;s</p><div>in</div><p>Three…</p></div></article>
    """.trimIndent()

    @Test fun reviewsAreReadFromThePage() = runTest {
        val http = FakeSend { r ->
            val url = r.url.toString()
            when {
                "/imdb/" in url -> 200 to "<a href=\"https://letterboxd.com/film/heat/\">x</a>$review"
                "full-text" in url -> 200 to "<p>One</p><p>Whole</p>"
                "by/added" in url -> 403 to ""
                // One written meanwhile moves the last of a page to the next.
                "page/2" in url -> 200 to review
                "page/" in url -> 200 to "<p>none</p>"
                else -> 200 to review
            }
        }
        val l = made(http)
        val all = l.reviews("tt1", LetterboxdReviews.Sort.popular)
        val one = all.list.first()
        assertTrue(all.list.size == 1 && !all.partial && !all.unsorted)
        assertEquals("Ann & Co", one.author)
        assertEquals("https://letterboxd.com/ann/", one.authorPage)
        assertEquals("https://a.test/ann.jpg", one.avatar)
        assertEquals(3.5, one.score!!, 1e-9)
        assertEquals("en", one.language)
        assertEquals(1_767_312_000_000L, one.date)
        // It was cut short, and the rest fetched.
        assertEquals("One\n\nWhole", one.text)
        // Refused in the order asked for: the film's own page, which has no dates.
        assertTrue(l.reviews("tt1", LetterboxdReviews.Sort.newest).unsorted)
        assertEquals("a <b>\n\nc\u00a0d", Markup.text("<p>a &lt;b&gt;</p>\n<p>c&nbsp;d</p>"))
    }
}
