package app.harbor.core.picker

import app.harbor.core.streams.CustomStreamFilter
import app.harbor.core.streams.CustomStreamFilters
import app.harbor.core.streams.StreamClock
import app.harbor.core.streams.at
import app.harbor.core.streams.double
import app.harbor.core.streams.get
import app.harbor.core.streams.list
import app.harbor.core.streams.string
import app.harbor.core.streams.texts
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.TimeZone

class StreamChoicesTest {
    private fun addon(id: String, name: String) = Addon("https://$id.example.invalid", name, listOf(Addon.Resource("stream", null, listOf("tt"))), id)
    private val addons = listOf(addon("one", "One"), addon("two", "Two"))
    private val clock = StreamClock(1_700_000_000_000, 2023, TimeZone.getTimeZone("UTC"))
    private val film = StreamChoices.Asked(type = "movie", id = "tt1", name = "Harbour Lights", year = 2020)

    private fun stream(file: String, path: String) = """{"name":"x","title":"$file","url":"https://x/$path"}"""
    private val http = StubHTTP { r ->
        HTTPResponse(
            200,
            if ("one." in r.url) """{"streams":[${stream("Harbour.Lights.2020.720p.WEB-DL.x264.GERMAN", "a")},${stream("Another.Film.2020.1080p.WEB-DL", "b")}]}"""
            else """{"streams":[${stream("Harbour.Lights.2020.1080p.WEB-DL.x265", "c")}]}""",
        )
    }

    private fun ranked(settings: String): String = runBlocking {
        val choices = StreamChoices.of(settings(settings))
        val streams = AddonClient(http).addonStreams(addons, "movie", "tt1", choices)
        RankedSources.rank(streams, film, choices, clock = clock).joinToString("") { it.stream.url!!.takeLast(1) }
    }

    @Test fun strictDropsAnotherFilmAndOffKeepsIt() {
        assertEquals("ac", ranked("{}"))
        assertEquals("abc", ranked("""{"streamFilterLevel":"off"}"""))
    }

    @Test fun orderIsTheAddonsOrTheScore() {
        assertEquals("ca", ranked("""{"streamSort":"harbor"}"""))
        assertEquals("ca", ranked("""{"streamPriority":[{"key":"two","name":"Two"},{"key":"one","name":"One"}]}"""))
    }

    @Test fun aFilterNarrowsUnlessNothingMatches() {
        fun filter(resolution: String) = """{"customStreamFilters":[{"id":"f","name":"F","resolution":["$resolution"]}],"activeStreamFilterId":"f"}"""
        assertEquals("c", ranked(filter("1080p")))
        assertEquals("ac", ranked(filter("4K")))
    }

    @Test fun onlyMyLanguages() {
        assertEquals("c", ranked("""{"requirePreferredLanguage":true,"preferredLanguages":["French"]}"""))
        assertEquals(2, ranked("""{"requirePreferredLanguage":false,"preferredLanguages":["French"]}""").length)
        assertTrue(StreamChoices.speaks(listOf("Multi"), listOf("French")))
        assertTrue(StreamChoices.speaks(emptyList(), listOf("French")))
        assertFalse(StreamChoices.speaks(listOf("German"), listOf("French")))
    }

    @Test fun waitIsHeldWithinReason() {
        assertEquals(8.0, StreamChoices.of(settings("""{"addonTimeoutSec":1}""")).addonTimeout, 0.0)
        assertEquals(120.0, StreamChoices.of(settings("""{"addonTimeoutSec":900}""")).addonTimeout, 0.0)
        assertEquals(StreamChoices(), StreamChoices.of(null))
    }

    /** A document from a newer build, or a damaged one, takes nothing else down with it. */
    @Test fun whatIsUnknownOrOfTheWrongKindIsPassedOver() {
        val choices = StreamChoices.of(settings("""{"streamFilterLevel":"paranoid","preferredLanguages":"English","bandwidthMbps":"40","streamPriority":[7],"later":{"a":1}}"""))
        assertEquals(StreamChoices(bandwidth = 40.0), choices)
    }

    // The saved filters

    @Test fun filtersRoundTrip() {
        val old = settings("""{"customStreamFilters":[{"id":"a","name":"Small","maxSizeGb":4,"badge":"gold"}],"activeStreamFilterId":"a"}""")
        val f = CustomStreamFilters.saved(old).single()
        assertEquals(4.0, f.maxSizeGb)
        assertEquals("a", CustomStreamFilters.active(old)?.id)
        val after = JsonObject(old + CustomStreamFilters.saving(f.copy(resolution = listOf("1080p"), maxSizeGb = 2.5), old))
        val doc = after["customStreamFilters"].list()[0]
        assertEquals("gold", doc.at("badge").string)
        assertEquals(listOf("1080p"), doc["resolution"].texts())
        assertEquals(2.5, doc["maxSizeGb"].double)
        val none = emptyList<String>()
        assertEquals(
            listOf(CustomStreamFilter("a", "Small", listOf("1080p"), none, none, none, requireHdr = false, cachedOnly = false, maxSizeGb = 2.5)),
            CustomStreamFilters.saved(after),
        )
        val gone = after + CustomStreamFilters.removing("a", after)
        assertEquals(JsonArray(emptyList()), gone["customStreamFilters"])
        assertEquals(JsonNull, gone["activeStreamFilterId"])
    }

    @Test fun anEmptyFilterIsNeverInUse() {
        val after = JsonObject(CustomStreamFilters.saving(CustomStreamFilter("x", "Any"), null))
        assertEquals(JsonNull, after["activeStreamFilterId"])
        assertNull(CustomStreamFilters.active(after))
        assertEquals(1, CustomStreamFilters.saved(after).size)
    }

    @Test fun streamPriorityRoundTrips() {
        val list = listOf(StreamPriorityList.Entry("one", "One"), StreamPriorityList.Entry("host:two.example", "Two"))
        assertEquals(list, StreamPriorityList.read(JsonObject(mapOf("streamPriority" to StreamPriorityList.json(list)))))
    }
}
