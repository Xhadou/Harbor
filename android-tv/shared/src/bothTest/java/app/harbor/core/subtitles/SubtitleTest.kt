package app.harbor.core.subtitles

import app.harbor.core.Fixtures
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.util.Base64
import java.util.Collections
import java.util.zip.GZIPOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.math.abs

private val JsonElement?.o: JsonObject get() = this as JsonObject
private val JsonElement?.a: JsonArray get() = this as JsonArray
private val JsonElement?.s: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
private val JsonElement?.d: Double? get() = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.toDoubleOrNull()
private val JsonElement?.i: Int? get() = d?.toInt()
private val JsonElement?.b: Boolean? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toBooleanStrictOrNull()
private val JsonElement?.strings: List<String> get() = (this as? JsonArray)?.map { it.s!! }.orEmpty()

/** The providers' network: answers by address, and what was asked. */
private class Stub(val answer: (SubtitleRequest) -> SubtitleAnswer?) : SubtitleHTTP {
    val asked: MutableList<SubtitleRequest> = Collections.synchronizedList(mutableListOf())
    override suspend fun get(request: SubtitleRequest, timeout: Double, limit: Int, local: Boolean): SubtitleAnswer {
        asked += request
        return answer(request) ?: throw SubtitleProblem.Unreachable()
    }
}

private fun body(text: String) = SubtitleAnswer(body = text.toByteArray())

/** The result as the released app writes it. */
private fun subtitle(o: JsonObject): OnlineSubtitle = OnlineSubtitle(
    o["id"].s!!, o["url"].s!!, o["lang"].s!!, OnlineSubtitle.Source.valueOf(o["source"].s!!),
    langName = o["langName"].s, title = o["title"].s, displayTitle = o["displayTitle"].s, format = o["format"].s,
    encoding = o["encoding"].s, fps = o["fps"].d, hearingImpaired = o["hearingImpaired"].b, forced = o["forced"].b,
    foreignOnly = o["foreignOnly"].b, machineTranslated = o["machineTranslated"].b, fromTrusted = o["fromTrusted"].b, release = o["release"].s,
    downloads = o["downloads"].d, author = o["author"].s, uploadedAt = o["uploadedAt"].s, productionType = o["productionType"].s,
    releaseType = o["releaseType"].s, archive = o["archive"].b, rawFilename = o["rawFilename"].s, fileSize = o["fileSize"].d,
    checksum = o["checksum"].s, season = o["season"].d, episode = o["episode"].d, langConfirmed = o["langConfirmed"].b,
    episodeConfirmed = o["episodeConfirmed"].b, idConfirmed = o["idConfirmed"].b, exactFile = if (o["hash"].s == "moviehash") true else null,
    needsKey = if (o["downloadAuth"] == null) null else true,
    rating = (o["rating"] as? JsonObject)?.let { OnlineSubtitle.Rating(it["score"].d, it["good"].d, it["bad"].d, it["total"].d) },
    match = (o["providerMatch"] as? JsonObject)?.let { m ->
        OnlineSubtitle.Match(m["score"].d, OnlineSubtitle.Match.Sure.of(m["confidence"].s), m["matchedBy"]?.strings, m["reasons"]?.strings, m["degraded"].b)
    },
)

private fun query(o: JsonObject) = SubtitleQuery(
    o["type"].s!!, imdb = o["imdbId"].s, title = o["title"].s, year = o["year"].i, season = o["season"].i, episode = o["episode"].i,
    langs = o["langs"].strings, file = o["filename"].s,
)

class SubtitleTest {
    private val sources = Fixtures.json("subtitles-sources").o
    private val words = Fixtures.json("subtitles-words").o

    @Test fun providersAskAndReadAsTheReleasedApp() = runBlocking {
        val bodies = sources["bodies"].a.map { if (it.s != null) it.s!! else it.toString() }
        val differ = mutableListOf<String>()
        for (p in sources["providers"].a.map { it.o }) {
            val q = query(p["query"].o)
            for (r in p["results"].a.map { it.o }) {
                val id = r["id"].s!!
                val asked = r["asked"].a
                val answers = asked.associate { it.a[0].s!! to bodies[it.a[1].i!!] }
                val stub = Stub { req -> answers[req.url.substringBefore("&api_key=")]?.let(::body) }
                val all = SubtitleProviders(stub, SubtitleKeys(subdl = "KEY", subsource = " KEY "), SubtitleProviderMemory())
                val want = r["out"].a.map { subtitle(it.o) }
                val got = when (id) {
                    "wyzie" -> all.wyzie(q)
                    "podnapisi" -> all.podnapisi(q)
                    "gestdown" -> all.gestdown(q)
                    "subdl" -> all.subdl(q)
                    "subsource" -> all.subsource(q)
                    else -> {
                        val last = OnlineSubtitles(SubtitleSourcePrefs(addons = false), SubtitleProviderMemory(), stub).run(q, emptyList(), null).toList().lastOrNull().orEmpty()
                        assertEquals(want.toSet(), last.toSet())
                        continue
                    }
                }
                val urls = stub.asked.map { it.url.replace("&api_key=KEY", "") }.toSet()
                if (urls != asked.map { it.a[0].s!! }.toSet()) differ += "${p["name"].s} $id asked $urls"
                if (got != want) differ += "${p["name"].s} $id\n got $got\n want $want"
                for (a in stub.asked) {
                    assertEquals(id == "subsource", "X-API-Key" in a.headers)
                    assertEquals(id == "subdl", "KEY" in a.url)
                }
            }
        }
        assertTrue(differ.take(4).joinToString("\n"), differ.isEmpty())
    }

    @Test fun listsInTheReleasedOrder() {
        sources["orders"].a.map { it.o }.forEachIndexed { i, o ->
            val film = o["film"].s
            val list = SubtitleOrder.list(o["list"].a.map { subtitle(it.o) }, o["langs"].strings, if (film != null || i < 4) ReleaseTags(film) else null)
            assertEquals("case $i", o["out"].a.map { it.strings }, list.map { listOf(it.source.name, it.id) })
        }
    }

    @Test fun whatThePlayerStartsWithByItself() {
        val c = Fixtures.json("subtitles-choice").o
        c["choices"].a.map { it.o }.forEachIndexed { i, o ->
            val got = SubtitleChoice.automatic(
                o["list"].a.map { subtitle(it.o) }, o["langs"].strings, ReleaseTags(o["film"].s, o["season"].i, o["episode"].i), o["season"].i, o["episode"].i,
            )
            assertEquals("case $i", o["out"].strings, got.map { it.id })
        }
        for (o in c["offers"].a) assertEquals("${o.a[0]}", o.a[1].s, SubLang.offered(o.a[0].s) ?: "")
    }

    @Test fun wordsAddressesAndLabels() {
        for (r in words["normalize"].a.map { it.a }) {
            val l = r[0].s!!
            assertEquals(l, r[1].s, SubLang.normalize(l))
            assertEquals(l, r[2].s, SubLang.name(l))
            assertEquals(l, r[3].b, SubLang.isKnown(l))
            assertEquals(l, r[4].b, SubLang.isPlausible(l))
            assertEquals(l, r[5].b, SubLang.isOffer(l))
        }
        for (r in words["offers"].a.map { it.a }) {
            assertEquals("${r[0]}", r[1].b, SubLang.isPlausible(r[0].s))
            assertEquals("${r[0]}", r[2].b, SubLang.isOffer(r[0].s))
        }
        for (r in words["score"].a.map { it.a }) assertEquals("$r", r[2].i, SubLang.score(r[0].s!!, r[1].strings))
        for (r in words["addresses"].a.map { it.a }) assertEquals("${r[0]}", r[1].b, SubtitleAddress.isSafe(r[0].s!!))
        for (r in words["local"].a.map { it.a }) assertEquals("$r", r[2].b, SubtitleAddress.isLocalAddon(r[0].s!!, r[1].s!!))
        for (r in words["upstream"].a.map { it.a }) assertEquals("$r", r[1].s, OnlineSubtitles.upstream(listOf(r[0].s)))
        for (r in words["fps"].a.map { it.a }) assertEquals("$r", r[2].d, OnlineSubtitles.fps(r[0], r[1].s))
        for (r in words["classify"].a.map { it.a }) {
            val s = OnlineSubtitles.classify(OnlineSubtitle("", "", "", OnlineSubtitle.Source.addon), r[0].o, r[1].strings)
            val o = r[2].o
            assertEquals("$r", listOf(o["hearingImpaired"].b, o["forced"].b, o["foreignOnly"].b, o["machineTranslated"].b), listOf(s.hearingImpaired, s.forced, s.foreignOnly, s.machineTranslated))
        }
    }

    @Test fun filesReadAndWriteTheSame() {
        for (r in words["files"].a.map { it.a }) {
            val cues = SubtitleFile.cues(r[0].s!!)
            assertEquals(r[1].a.map { SubCue(it.o["start"].d!!, it.o["end"].d!!, it.o["text"].s!!) }, cues)
            assertEquals(r[2].s, SubtitleFile.srt(cues))
            assertEquals(r[3].s, SubtitleFile.vtt(cues))
        }
        for (r in words["encoding"].a.map { it.a }) {
            val t = SubtitleText(Base64.getDecoder().decode(r[0].s!!), r[1].s, r[2].s)
            assertEquals("${r[4]}", listOf(r[3].s, r[4].s, r[6].b), listOf(t.text, t.encoding, t.healthy))
            assertTrue("${r[4]} ${t.score}", abs(t.score - r[5].d!!) < 1e-9)
        }
        for (r in words["prepare"].a.map { it.a }) {
            val o = r[3].o
            try {
                val s = SubtitleDownload.read(r[1].s!!.toByteArray(), r[0].s!!, SubtitleHints(duration = r[2].d))
                assertEquals("${r[0]}", o["format"].s to o["cues"].i, s.format.name to s.cues.size)
            } catch (e: SubtitleProblem) {
                val names = mapOf("decode-unhealthy" to "unreadable", "invalid-cues" to "noLines", "unsupported-format" to "noSubtitle")
                assertEquals("${r[0]}", names[o["error"].s], e.message)
            }
        }
    }

    @Test fun aKeyGoesToItsOwnProviderOnly() {
        val keys = SubtitleKeys(subdl = "a b", subsource = "s")
        assertEquals("https://api.subdl.com/x?q=1&api_key=a%20b", keys.signed("https://api.subdl.com/x?q=1", emptyMap()).url)
        assertEquals("https://dl.subdl.com/x", keys.signed("https://dl.subdl.com/x", emptyMap()).url)
        for (u in listOf("http://api.subsource.net/x", "https://api.subsource.net:8443/x", "https://api.subsource.net.evil.example/x", "https://u@api.subsource.net/x", "https://subsource.net/x")) {
            assertNull(u, keys.signed(u, emptyMap()).headers["X-API-Key"])
        }
        assertEquals("s", keys.signed("https://API.subsource.net:443/x", emptyMap()).headers["X-API-Key"])
        assertEquals("SubtitleKeys SubtitleRequest", "$keys ${keys.signed("https://api.subdl.com/x", emptyMap())}")
    }

    @Test fun onlyWhatIsSwitchedOnIsAsked() = runBlocking {
        val q = SubtitleQuery("series", imdb = "tt1", id = "tt1:1:2", title = "Show", season = 1, episode = 2, langs = listOf("en"))
        suspend fun hosts(settings: String?, keys: SubtitleKeys = SubtitleKeys(), everywhere: Boolean = false): Set<String> {
            val stub = Stub { body("{}") }
            val prefs = SubtitleSourcePrefs.of(settings?.let { Json.parseToJsonElement(it).o }, keys)
            OnlineSubtitles(prefs, SubtitleProviderMemory(), stub).run(q, emptyList(), null, everywhere).toList()
            return stub.asked.map { java.net.URI(it.url).host }.toSet()
        }
        assertEquals(setOf("opensubtitles-v3.strem.io"), hosts(null))
        assertEquals(emptySet<String>(), hosts("""{"subProvidersEnabled":{"opensubtitles":false}}"""))
        assertEquals(setOf("opensubtitles-v3.strem.io"), hosts("""{"subProvidersEnabled":{"subdl":true}}"""))
        assertEquals(
            setOf("opensubtitles-v3.strem.io", "sub.wyzie.io", "api.subdl.com", "www.podnapisi.net", "api.gestdown.info"),
            hosts("""{"subProvidersEnabled":{"wyzie":true,"subdl":true}}""", SubtitleKeys(subdl = "k")),
        )
        assertEquals(setOf("opensubtitles-v3.strem.io", "www.podnapisi.net", "api.gestdown.info"), hosts(null, SubtitleKeys(subdl = "k"), true))
    }

    @Test fun whereOpenSubtitlesCantBeAskedOthersAre() = runBlocking {
        fun episode(hash: String? = null) = SubtitleQuery("series", imdb = "tt1", id = "tt1:1:2", title = "Show", season = 1, episode = 2, langs = listOf("en"), hash = hash)
        val show = episode()
        suspend fun hosts(q: SubtitleQuery, prefs: SubtitleSourcePrefs = SubtitleSourcePrefs(), everywhere: Boolean = false, answer: () -> SubtitleAnswer): List<String> {
            val stub = Stub { if ("opensubtitles" in it.url) answer() else body("{}") }
            OnlineSubtitles(prefs, SubtitleProviderMemory(), stub).run(q, emptyList(), null, everywhere).toList()
            return stub.asked.map { java.net.URI(it.url).host }.distinct().sorted()
        }
        val open = "opensubtitles-v3.strem.io"
        val all = listOf("api.gestdown.info", open, "www.podnapisi.net")
        assertEquals(all, hosts(show) { throw java.io.IOException("away") })
        assertEquals(all, hosts(show) { SubtitleAnswer(503, body = ByteArray(0)) })
        assertEquals(all, hosts(episode(hash = "abc")) { SubtitleAnswer(503, body = ByteArray(0)) })
        assertEquals(listOf(open, "www.podnapisi.net"), hosts(SubtitleQuery("movie", imdb = "tt1", title = "F", langs = listOf("en"))) { SubtitleAnswer(503, body = ByteArray(0)) })
        assertEquals(all, hosts(show, everywhere = true) { SubtitleAnswer(503, body = ByteArray(0)) })
        // It answered, and has none.
        assertEquals(listOf(open), hosts(show) { body("""{"subtitles":[]}""") })
        assertEquals(emptyList<String>(), hosts(show, SubtitleSourcePrefs(openSubtitles = false)) { throw java.io.IOException("away") })
    }

    @Test fun aProviderThatAsksForRestGetsIt() = runBlocking {
        val memory = SubtitleProviderMemory()
        val stub = Stub { if ("subdl.com" in it.url) SubtitleAnswer(429, mapOf("Retry-After" to "120"), ByteArray(0)) else body("{}") }
        val prefs = SubtitleSourcePrefs(subdl = true, keys = SubtitleKeys(subdl = "k"))
        val q = SubtitleQuery("movie", imdb = "tt1", title = "F", langs = listOf("en"))
        repeat(2) { OnlineSubtitles(prefs, memory, stub).run(q, emptyList(), null).toList() }
        assertEquals(1, stub.asked.count { "subdl.com" in it.url })
        assertEquals(1, stub.asked.count { "podnapisi" in it.url })
        assertEquals(7.0, SubtitleAnswer(429, mapOf("RateLimit-Reset" to "7"), ByteArray(0)).pause(), 0.0)
        assertEquals(60.0, SubtitleAnswer(429, mapOf("x-ratelimit-reset" to "1000000060"), ByteArray(0)).pause(1_000_000_000_000), 0.0)
        assertEquals(30.0, SubtitleAnswer(429, body = ByteArray(0)).pause(), 0.0)
    }

    private fun Addon(base: String, name: String, resource: String, types: List<String>?, prefixes: List<String>?) =
        app.harbor.tv.Addon(base, name, listOf(app.harbor.tv.Addon.Resource(resource, types, prefixes)))

    @Test fun addonsAreAskedWithTheFilmAndThenWithout() = runBlocking {
        val own = "http://127.0.0.1:7000"
        val addons = listOf(
            Addon(own, "My Subs", "subtitles", listOf("movie"), null), Addon("https://a.example/cfg", "Sub DL proxy", "subtitles", null, listOf("tt")),
            Addon("https://b.example", "Streams", "stream", null, null),
        )
        val stub = Stub {
            if ("videoHash" in it.url) body("""{"subtitles":[]}""") else body(
                """{"subtitles":[{"id":"1","url":"http://localhost:7000/1.srt","lang":"eng"},{"id":"2","url":"http://192.168.0.9/2.srt","lang":"eng"},{"id":"3","url":"https://s.example/3.srt","lang":"error: no"},{"id":"4","url":"https://s.example/4.srt","lang":"Make Hindi"}]}""",
            )
        }
        val q = SubtitleQuery("movie", imdb = "tt1", id = "tt1", langs = listOf("en"), hash = "abc", size = 5, file = "A b.mkv")
        val last = OnlineSubtitles(SubtitleSourcePrefs(openSubtitles = false), SubtitleProviderMemory(), stub).run(q, addons, null).toList().last()
        assertEquals(
            setOf(
                "$own/subtitles/movie/tt1/videoHash=abc&videoSize=5&filename=A%20b.mkv.json", "$own/subtitles/movie/tt1.json",
                "https://a.example/cfg/subtitles/movie/tt1/videoHash=abc&videoSize=5&filename=A%20b.mkv.json", "https://a.example/cfg/subtitles/movie/tt1.json",
            ),
            stub.asked.map { it.url }.filter { "podnapisi" !in it }.toSet(),
        )
        assertEquals(listOf("My Subs"), last.filter { "localhost" in it.url }.map { it.from })
        assertTrue(last.none { "192.168" in it.url || "/3.srt" in it.url })
    }

    @Test fun animeEpisodesUseImdbsNumbers() {
        val q = SubtitleQuery("series", imdb = "tt5", id = "kitsu:1:14", ids = listOf("kitsu:1:14", "tt5:2:3"), season = 1, episode = 14)
        assertEquals(2 to 3, q.byImdb.season to q.byImdb.episode)
        val two = SubtitleQuery("series", imdb = "tt5", id = "kitsu:1:14", ids = listOf("tt5:2:3", "tt5:4:4"), season = 1, episode = 14)
        assertEquals(two, two.byImdb)
    }

    // Archives

    private fun srt(word: String) = "1\n00:00:01,000 --> 00:00:02,000\n$word\n\n2\n00:00:03,000 --> 00:00:04,000\nmore\n".toByteArray()

    private fun zip(vararg files: Pair<String, ByteArray>): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { z ->
            for ((name, data) in files) {
                z.putNextEntry(ZipEntry(name))
                z.write(data)
                z.closeEntry()
            }
        }
        return out.toByteArray()
    }

    @Test fun theEpisodesOwnFileComesOutOfASeasonsArchive() {
        val pack = zip("Show.S01E01.srt" to srt("one"), "Show.S01E02.srt" to srt("two"), "Show.S01E02.txt" to "x".toByteArray(), "poster.jpg" to byteArrayOf(1, 2))
        val r = SubtitleDownload.read(pack, "x.zip", SubtitleHints(lang = "en", season = 1, episode = 2))
        assertEquals(listOf("two", true, "Show.S01E02.srt"), listOf(r.cues[0].text, r.fromArchive, r.name))
        assertEquals("noLines", problem(pack, SubtitleHints(season = 1, episode = 9)))
        assertEquals("d", SubtitleDownload.read(zip("a/en.srt" to srt("e"), "a/German.srt" to srt("d")), "x", SubtitleHints(lang = "de")).cues[0].text)
        val gz = ByteArrayOutputStream().also { o -> GZIPOutputStream(o).use { it.write(srt("g")) } }.toByteArray()
        assertEquals("g", SubtitleDownload.read(gz, "a.srt.gz", SubtitleHints(file = "a.srt")).cues[0].text)
    }

    private fun problem(d: ByteArray, hints: SubtitleHints = SubtitleHints()): String? =
        try { SubtitleDownload.read(d, "x", hints); null } catch (e: SubtitleProblem) { e.message }

    @Test fun unsafeArchivesAreRefused() {
        val ok = srt("a")
        assertEquals("badArchive", problem(zip("../a.srt" to ok)))
        assertEquals("badArchive", problem(zip("/etc/a.srt" to ok)))
        assertEquals("badArchive", problem(zip("C:\\a.srt" to ok)))
        assertEquals("badArchive", problem(zip("b.zip" to ok, "a.srt" to ok)))
        assertEquals("badArchive", problem(zip("a.srt" to zip("b.srt" to ok))))
        assertEquals("badArchive", problem(zip(*Array(101) { "$it.srt" to ok })))
        assertEquals("tooLarge", problem(zip("a.srt" to ByteArray(5 shl 20) { 0x20 })))
        assertEquals("noSubtitle", problem(zip("a.nfo" to ok)))
        assertEquals("badArchive", problem(zip("a.srt" to ok).let { it.copyOf(it.size - 30) }))
        assertNull(problem(ok))
    }

    @Test fun theNetworkKeepsKeysAtHomeAndStopsAtTheLimit() = runBlocking {
        val server = MockWebServer()
        val other = MockWebServer()
        val seen = Collections.synchronizedList(mutableListOf<Pair<String, String?>>())
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                "/api.subsource.net/away" -> MockResponse().setResponseCode(302).addHeader("Location", other.url("/there"))
                else -> MockResponse().setBody("x".repeat(100))
            }
        }
        other.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                seen += request.path!! to request.getHeader("X-API-Key")
                return MockResponse().setBody("ok")
            }
        }
        server.start()
        other.start()
        val http = OkHttpSubtitleHTTP(server.url("/").toString().trimEnd('/'))
        val keys = SubtitleKeys(subsource = "k")
        assertEquals("ok", String(http.get(keys.signed("https://api.subsource.net/away", emptyMap()), 5.0, 1000, false).body))
        assertEquals(listOf<Pair<String, String?>>("/there" to null), seen.toList())
        val big = try { http.get(SubtitleRequest("https://api.subsource.net/big"), 5.0, 10, false); null } catch (e: SubtitleProblem) { e.message }
        assertEquals("tooLarge", big)
        server.shutdown()
        other.shutdown()
    }
}
