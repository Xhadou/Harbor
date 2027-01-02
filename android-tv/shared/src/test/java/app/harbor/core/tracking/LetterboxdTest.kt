package app.harbor.core.tracking

import app.harbor.core.streams.content
import app.harbor.core.streams.obj
import app.harbor.tv.Addon
import app.harbor.tv.Catalog
import app.harbor.tv.Meta
import app.harbor.tv.Parser
import java.util.Collections
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import okhttp3.Request
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LetterboxdTest {
    private class FakeSignins : Signins {
        val kept = mutableMapOf<Pair<String, String>, String>()
        override fun kept(profile: String, key: String) = kept[profile to key]
        override fun keep(owner: String, key: String, value: String?, quiet: Boolean) {
            if (value == null) kept.remove(owner to key) else kept[owner to key] = value
        }
    }

    private class FakeSend(private val answer: (Request) -> Pair<Int, String>) : Send {
        val sent: MutableList<Request> = Collections.synchronizedList(mutableListOf<Request>())
        override fun invoke(r: Request): Pair<Int, String> {
            sent += r
            return answer(r)
        }
    }

    private val signins = FakeSignins()
    private fun made(http: Send = FakeSend { 404 to "" }) = Letterboxd(signins, http)
    private fun json(text: String): JsonObject = Parser.parseToJsonElement(text).obj!!
    private fun choice(text: String) = LetterboxdChoice(json("""{"letterboxd":$text}"""))

    @Test fun theChoiceKeepsWhatItDoesntKnow() {
        val c = choice("""{"enabled":true,"mode":"full","username":" kay ","encodedConfig":"abc","later":5}""")
        assertTrue(c.enabled)
        assertEquals("kay", c.username)
        c.username = "ann"
        c.enabled = false
        assertEquals(json("""{"enabled":false,"mode":"full","username":"ann","encodedConfig":"abc","later":5}"""), c.stored)
    }

    private fun addon(vararg lists: Catalog) = Addon("https://a.test/x", "Stremboxd", emptyList(), lists.toList())
    private fun list(id: String, browsable: Boolean = true) = Catalog("movie", id, id, emptyList(), browsable)

    @Test fun theWatchlistIsTheListThatSaysSo() {
        assertEquals("letterboxd-Watchlist", Letterboxd.watchlist(addon(list("letterboxd-popular"), list("watchlist-search", false), list("letterboxd-Watchlist")))?.id)
        assertNull(Letterboxd.watchlist(addon(list("letterboxd-popular"))))
    }

    @Test fun itsFilmsAreSavedEachOnce() {
        val films = listOf(Meta("tt1", "movie", "Heat", poster = "p"), Meta("tt2", "movie", "Ran"), Meta("tt1", "movie", "Heat"))
        val saved = Letterboxd.saved(films)
        assertEquals(listOf("tt1", "tt2"), saved.map { it._id })
        assertEquals("p", saved[0].poster)
    }

    // The old sign-in

    private val session = """{"userToken":"tok","userId":"u1","username":"kay","loginAt":1}"""
    private val saved = mutableListOf<JsonObject>()

    private suspend fun drop(own: String?, takes: Boolean = true) = made().dropOldSignIn(
        "me", own = { own?.let(::json) }, seen = { json(own ?: """{"letterboxd":{"enabled":true,"later":5}}""") },
    ) { saved += it; takes }

    @Test fun theOldSignInGoesOnceItsNameIsSaved() = runTest {
        signins.kept["me" to Letterboxd.KEY] = session
        drop("""{"letterboxd":{"enabled":true,"later":5}}""")
        assertEquals(listOf(json("""{"enabled":true,"later":5,"username":"kay"}""")), saved)
        assertNull(signins.kept["me" to Letterboxd.KEY])
    }

    @Test fun aNameAlreadyInTheSettingsStays() = runTest {
        signins.kept["me" to Letterboxd.KEY] = session
        drop("""{"letterboxd":{"username":"ann"}}""")
        assertTrue(saved.isEmpty())
        assertNull(signins.kept["me" to Letterboxd.KEY])
    }

    @Test fun aProfileWithoutSettingsOfItsOwnHasTheNameSaved() = runTest {
        signins.kept["me" to Letterboxd.KEY] = session
        drop(null)
        assertEquals("kay", saved.single()["username"].content)
    }

    @Test fun theSignInStaysWhereItsNameCouldntBeSaved() = runTest {
        signins.kept["me" to Letterboxd.KEY] = session
        drop("""{}""", takes = false)
        assertEquals(session, signins.kept["me" to Letterboxd.KEY])
    }

    @Test fun oneThatCantBeReadGoesAndNoneSavesNothing() = runTest {
        signins.kept["me" to Letterboxd.KEY] = "nonsense"
        drop("""{}""")
        assertNull(signins.kept["me" to Letterboxd.KEY])
        drop("""{}""")
        assertTrue(saved.isEmpty())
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
