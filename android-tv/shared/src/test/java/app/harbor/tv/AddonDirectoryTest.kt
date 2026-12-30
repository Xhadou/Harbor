package app.harbor.tv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The community's directory: read once an hour, shown from what is kept, Stremio's list when it is away. */
class AddonDirectoryTest {
    private val server = MockWebServer()
    @Volatile private var down = false
    @Volatile private var more = false

    init {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty()
                return when {
                    down -> MockResponse().setResponseCode(500)
                    "/categories" in path -> MockResponse().setBody("""{"categories":[{"name":"Live TV","slug":"live+tv"}]}""")
                    "/addons/addon-1" in path -> MockResponse().setBody(entry(1, ""","documentation":" Read me. """"))
                    else -> MockResponse().setBody(
                        """{"addons":[${entry(1)},${entry(2)},{"slug":"broken"},${entry(3).replace("Addon 3", "Hentai 3")}],"pagination":{"hasNextPage":$more}}""",
                    )
                }
            }
        }
        server.start()
    }

    @After fun stop() = server.shutdown()

    private fun entry(i: Int, extra: String = ""): String =
        """{"uuid":"u$i","slug":"addon-$i","stars":${100 - i},"manifestUrl":"https://d$i.example/manifest.json","createdAt":"2026-12-20T10:00:00.000Z",""" +
            """"categories":[{"name":"anime","slug":"anime"}],"manifest":{"id":"d.$i","name":"Addon $i","version":"1","resources":["stream"],"types":["movie"]}$extra}"""

    private val stremio = """{"addons":[{"transportUrl":"https://s.example/manifest.json","transportName":"http","manifest":{"id":"s.1","name":"Stremio one","description":"x"}},""" +
        """{"transportUrl":"https://d1.example/manifest.json","transportName":"http","manifest":{"id":"d.1","name":"Addon 1"}}]}"""

    private fun directory(store: FakePrefs? = null, now: () -> Long = System::currentTimeMillis) = AddonDirectory(
        store, base = server.url("/api/v0").toString(), now = now,
        stremioLists = { CatalogResult.Loaded(AddonCatalog.parse(stremio, false)) },
    )

    private fun names(list: List<DirectoryAddon>) = list.map { it.name }

    @Test fun listsAPageAndStremiosOwnAfterTheLast(): Unit = runBlocking {
        val last = directory().list(AddonDirectory.Order.Top)
        assertEquals(listOf("Addon 1", "Addon 2", "Stremio one"), names(last.addons))
        assertFalse(last.more)
        more = true
        val first = directory().list(AddonDirectory.Order.Top, adult = true)
        assertEquals(listOf("Addon 1", "Addon 2", "Hentai 3"), names(first.addons))
        assertTrue(first.more)
        val a = first.addons[0]
        assertEquals(99, a.stars)
        assertEquals("addon-1", a.slug)
        assertEquals(listOf("anime"), a.categories.map { it.slug })
        assertEquals("d.1", a.manifestId)
        assertTrue(a.isNew(1_797_800_000_000))
        assertFalse(a.isNew(1_800_000_000_000))
    }

    @Test fun asksAsTheReleasedAppDoes(): Unit = runBlocking {
        val d = directory()
        d.list(AddonDirectory.Order.New, page = 2, limit = 20, search = "a b", category = "live+tv")
        assertEquals("/api/v0/addons?page=2&limit=20&search=a%20b&nsfw=exclude&sort_by=createdAt&order=desc&category=live+tv", server.takeRequest().path)
        assertEquals(listOf("Live TV"), d.categories().map { it.name })
        assertEquals("Read me.", d.detail("addon-1")?.documentation)
    }

    @Test fun standsInWithStremiosList(): Unit = runBlocking {
        down = true
        val d = directory()
        assertEquals(listOf("Stremio one", "Addon 1"), names(d.list(AddonDirectory.Order.Top).addons))
        assertEquals(listOf("Stremio one"), names(d.list(AddonDirectory.Order.Top, search = "STREMIO").addons))
        assertEquals(AddonDirectory.known, d.categories())
        assertTrue(d.rising().isEmpty())
    }

    @Test fun keepsAnswersForTheNextStart(): Unit = runBlocking {
        val store = FakePrefs()
        more = true
        directory(store).list(AddonDirectory.Order.Top)
        down = true
        assertEquals(2, directory(store).list(AddonDirectory.Order.Top).addons.size)
        assertEquals(1, server.requestCount)
        // A week later what is kept no longer counts.
        val later = directory(store) { System.currentTimeMillis() + 8 * 86_400_000L }
        assertEquals(listOf("Stremio one", "Addon 1"), names(later.list(AddonDirectory.Order.Top).addons))
    }

    @Test fun tellsWhoRose(): Unit = runBlocking {
        val index = directory().index()
        val store = FakePrefs()
        val start = 1_800_000_000_000
        assertEquals(3, index.size)
        assertTrue(StarHistory.movers(index, store, start).isEmpty())
        val one = entry(1).replace(""""stars":99""", """"stars":120""")
        val later = index + ("d.1" to DirectoryAddon.of(Json.parseToJsonElement(one).jsonObject)!!)
        val up = StarHistory.movers(later, store, start + 2 * 86_400_000L)
        assertEquals(listOf(21), up.map { it.gained })
        assertEquals(2, up.first().days)
        assertEquals("Addon 1", up.first().addon.name)
    }

    @Test fun addressesForPeople() {
        assertEquals("https://a.example/key=1/configure", AddonManager.optionsPage("https://a.example/key=1/manifest.json"))
        assertEquals("https://a.example/configure", AddonManager.optionsPage("https://a.example/manifest.json?x=1"))
        assertNull(AddonManager.optionsPage("https://a.example/other.json"))
        assertEquals("https://a.example/…/manifest.json", AddonManager.maskedUrl("https://a.example/secret/manifest.json"))
        assertFalse("secret" in AddonManager.maskedUrl("https://user:secret@a.example/x/manifest.json"))
        assertEquals("stremio://a.example/manifest.json", AddonManager.stremioLink("https://a.example/manifest.json"))
    }
}
