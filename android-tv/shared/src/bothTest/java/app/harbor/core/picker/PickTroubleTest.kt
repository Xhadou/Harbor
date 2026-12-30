package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The words around a source that isn't playing: why it can't be opened, and that none did. */
class PickTroubleTest {
    private fun stream(text: String) = AddonStream.of(json(text))

    @Test fun aSourceSaysWhatIsWrongWithIt() {
        fun code(text: String, services: Boolean = false, peers: Boolean = false) = PickTrouble.code(stream(text), services, peers)
        assertNull(code("""{"url":"https://a.test/1"}"""))
        assertEquals("addon-not-configured", code("""{"url":"#"}"""))
        assertEquals("external-url-only", code("""{"externalUrl":"https://a.test"}"""))
        assertNull(code("""{"ytId":"x"}"""))
        assertEquals("nzb-needs-external-player", code("""{"nzbUrl":"https://a.test/1.nzb"}"""))
        assertEquals("no-source", code("""{"name":"x"}"""))
        assertEquals("direct-torrent-disabled", code("""{"infoHash":"aa"}"""))
        assertNull(code("""{"infoHash":"aa"}""", services = true))
        assertNull(code("""{"infoHash":"aa"}""", peers = true))
        assertTrue(PickTrouble.isNzb(stream("""{"nzbUrl":"n"}""")))
        assertFalse(PickTrouble.isNzb(stream("""{"nzbUrl":"n","url":"u"}""")))
        assertEquals("This stream has no playable source.", PickTrouble.key("no-source") { "?" })
        // What it has no words for is the services' to say.
        assertEquals("from the service: not-premium", PickTrouble.key("not-premium") { "from the service: $it" })
    }

    @Test fun countsWhatEachAddonFound() {
        val raw = listOf("b" to "u1", "a" to "u2", "a" to "u3", "c" to null).map { (name, url) ->
            AddonStream("", name, url = url, infoHash = if (url == null) "aa" else null)
        }
        val kept = listOf(raw[1], raw[3]).map { source(it) }
        val t = SourceTally.of(raw, kept)
        assertEquals(listOf(4, 2, 1), listOf(t.total, t.kept, t.cached))
        assertEquals(listOf(SourceTally.Found("a", 2), SourceTally.Found("b", 1), SourceTally.Found("c", 1)), t.found)
        assertEquals(2, SourceTally.of(emptyList(), kept).total)
    }

    /** The address `encodeURIComponent` gives. */
    @Test fun theReportIsTheReleasedOne() {
        assertEquals(
            "https://github.com/Xhadou/Harbor/issues/new?title=Harbor%3A%20no%20working%20stream%20for%20Am%C3%A9lie%20%26%20the%20%229%22%20(2001)&body=Title%3A%20Am%C3%A9lie%20%26%20the%20%229%22%20(2001)%0AIMDb%3A%20tt0211915%0AStreams%20tried%3A%203%0A%0AWhat%20happened%3A%20Harbor%20could%20not%20find%20a%20working%20stream%20automatically.%0A%0A(Add%20any%20extra%20detail%20here)",
            StreamReport("Amélie & the \"9\" (2001)", "tt0211915", 3).url,
        )
    }
}
