package app.harbor.core.browse

import app.harbor.core.base.Words
import app.harbor.tv.Meta
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.concurrent.Executor

/** Rows' headings in the person's language, from the real tables. */
class RowNamesTest {
    private fun speak(code: String) {
        Words.loader = Executor { it.run() }
        Words.language = code
        Words.source = { File("../../macos/Harbor/Strings", it).inputStream() }
    }

    @After fun reset() = Words.reset()

    private fun row(key: String, title: String, n: Int = 3, ranked: Boolean = false) =
        FeedModel.Row(BrowseRow(key, title, items = List(n) { Meta(id = "tt$it") }, ranked = ranked))

    @Test fun aNameMadeOfAPatternIsSaidInGerman() {
        speak("de")
        val names = listOf(
            "Critics' Picks", "Trending in Comedy", "Top Comedy", "Top Rated Comedy", "Top Rated Comedy Movies", "Top Rated Comedy Series", "Popular Comedy Movies",
            "New in Comedy", "Hidden Comedy Gems", "Best of the 1990s", "On Netflix, picked for you", "A Short Tonight: Comedy Under 90", "Comedy + Horror", "Korean Films", "More from Ang Lee",
        )
        val said = names.map(RowNames::shown)
        assertEquals("Komödie", Words.current.text("Comedy"))
        for ((name, now) in names.zip(said)) {
            assertFalse("$name: $now", now.isEmpty() || '{' in now || "Comedy" in now || "Korean" in now || "picked for you" in now)
        }
        assertEquals("Komödie + Horror", said[12])
        assertEquals("Filme aus Südkorea", said[13])
        assertTrue(said[14].endsWith("Ang Lee") && said[14] != names[14])
        assertEquals("the longest pattern is taken", Words.current.text("Top Rated {genre} Series", mapOf("genre" to "Komödie")), said[5])
        assertEquals("nobody's pattern", "Zen and the Art", RowNames.shown("Zen and the Art"))
    }

    @Test fun everyLanguageHasThePatterns() {
        for (l in Words.languages.map { it.code }.filter { it != "en" }) {
            speak(l)
            for (name in listOf("Top Rated Xx Series", "Hidden Gems from the Xx", "On Xx, picked for you", "Quietly great, Xx", "Popular Xx Movies")) {
                val now = RowNames.shown(name)
                assertTrue("$l: $now", "Xx" in now && '{' !in now && now != name)
            }
            assertTrue(l, RowNames.shown("Korean Films").let { it != "Korean Films" && '{' !in it })
        }
    }

    @Test fun inEnglishTheyStayAsTheyCome() {
        speak("en")
        for (n in listOf("Top Rated Comedy Series", "Korean Films", "Comedy + Horror")) assertEquals(n, RowNames.shown(n))
        assertEquals("Clint Eastwood's Westerns", RowNames.title(BrowseRow(GenrePerson.ROW + "Clint Eastwood", "Clint Eastwood's Westerns", items = emptyList())))
    }

    @Test fun whatSomeoneNamedKeepsItsName() {
        speak("de")
        for (key in listOf("collection-1", "addon:a|movie|top")) assertEquals("Top Comedy", RowNames.title(BrowseRow(key, "Top Comedy", items = emptyList())))
        val person = RowNames.title(BrowseRow(GenrePerson.ROW + "Clint Eastwood", "Clint Eastwood's Westerns", items = emptyList()))
        assertEquals(Words.current.text("{name}'s {sub}", mapOf("name" to "Clint Eastwood", "sub" to Words.current.text("Westerns"))), person)
        assertTrue(person != "Clint Eastwood's Westerns")
    }

    @Test fun aNumberedRowSaysThatItHasTen() {
        speak("en")
        fun called(r: FeedModel.Row) = RowNames.called(r, RowNames.title(r.row))
        assertEquals("Top 10 Series on MAL", called(row("top-tv", "Top Series on MAL", 12, ranked = true)))
        assertEquals("nine are no ten", "Top Series on MAL", called(row("top-tv", "Top Series on MAL", 9, ranked = true)))
        assertEquals("Top Series on MAL", called(row("top-tv", "Top Series on MAL", 12)))
        assertEquals("Top 10 Movies Today", called(row("top10", "Top 10 Movies Today", 10, ranked = true)))
        speak("de")
        assertFalse(called(row("top-tv", "Top Series on MAL", 12, ranked = true)).contains("Top Top"))
    }

    /** An addon's row by the name of one of the page's own is that row, in whatever language the page is. */
    @Test fun theAnimePagesOwnRowsAreKnownInEveryLanguage() = runTest {
        val asked = mutableListOf<String>()
        val fetch = Fetch { url, _, _ -> asked += url; Answer(404, "") }
        for (l in listOf("en", "de", "ja")) {
            speak(l)
            val page = AnimePage(BrowseOptions(), AnimeCatalogs(true, fetch = fetch, sleep = {}), AniListBrowse(fetch = fetch), fetch)
            val rows = page.rows()
            assertTrue(rows.any { it.title == "Top Airing on MAL" })
            fun addon(id: String, name: String) = AddonCatalogue(id, "a", "Addon", null, "https://addon.test", "series", id, name)
            val loader = Browsing.of(null, null, fetch = fetch).anime(page, CatalogueClient(fetch), listOf(addon("doubled", "Top Airing on MAL"), addon("mine", "Only Mine")))
            asked.clear()
            loader.load()
            assertTrue("$l: $asked", asked.any { "/mine" in it })
            assertFalse(l, asked.any { "/doubled" in it })
        }
    }
}
