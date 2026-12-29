package app.harbor.core.debrid

import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.DebridSlug.ad
import app.harbor.core.streams.DebridSlug.rd
import app.harbor.core.streams.DebridSlug.tb
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SourceRouteTest {
    private fun torrent(marked: Boolean = false, seeders: Double = 40.0, p2p: Boolean = true, vararg by: DebridSlug) =
        TestSource(seeders = seeders, cached = by.associateWith { true }, hasUncachedMarker = marked, isP2p = p2p)
    private val on = TorrentRules(true)
    private val off = TorrentRules()

    @Test fun withoutAServiceATorrentComesFromPeers() {
        assertEquals(SourceRoute.Peers, SourceRoute.of(torrent(), emptyList(), on))
        assertEquals(SourceRoute.Peers, SourceRoute.of(torrent(), emptyList(), off))
    }

    @Test fun whatAServiceHoldsNeverGoesToPeers() {
        assertEquals(SourceRoute.Services(false), SourceRoute.of(torrent(by = arrayOf(tb)), listOf(rd, tb), on))
        assertEquals(SourceRoute.Services(true), SourceRoute.of(torrent(), listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.of(torrent(), listOf(rd), off))
        // Held by a service the viewer doesn't have.
        assertEquals(SourceRoute.Services(true), SourceRoute.of(torrent(by = arrayOf(ad)), listOf(rd), on))
    }

    @Test fun aSourceMarkedAsHeldNowhereTriesPeersFirst() {
        assertEquals(SourceRoute.PeersFirst, SourceRoute.of(torrent(marked = true), listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.of(torrent(marked = true), listOf(rd), off))
        assertEquals(SourceRoute.Services(false), SourceRoute.of(torrent(marked = true, seeders = 1.0), listOf(rd), on))
    }

    @Test fun peersAreAskedAboutAndServicesAreNot() {
        assertTrue(SourceRoute.asks(torrent(), emptyList(), on, consent = false))
        assertFalse(SourceRoute.asks(torrent(), emptyList(), on, consent = true))
        assertFalse(SourceRoute.asks(torrent(), listOf(rd), on, consent = false))
        assertTrue(SourceRoute.asks(torrent(marked = true), listOf(rd), on, consent = false))
        assertFalse(SourceRoute.asks(torrent(marked = true, by = arrayOf(rd)), listOf(rd), on, consent = false))
    }

    @Test fun onlyHeldSourcesStartByThemselves() {
        assertFalse(SourceRoute.startsItself(torrent(), listOf(rd), on, consent = false))
        assertTrue(SourceRoute.startsItself(torrent(), listOf(rd), on, consent = true))
        assertFalse(SourceRoute.startsItself(torrent(), listOf(rd), off, consent = true))
        assertTrue(SourceRoute.startsItself(torrent(by = arrayOf(rd)), listOf(rd), off, consent = false))
        assertTrue(SourceRoute.startsItself(TestSource(infoHash = null, url = "https://x.test/f.mkv"), emptyList(), off, consent = false))
    }

    @Test fun aDownloadPrefersPeersForWhatNoServiceHolds() {
        assertEquals(SourceRoute.Peers, SourceRoute.ofDownload(torrent(), false, listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.ofDownload(torrent(), true, listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.ofDownload(torrent(), false, listOf(rd), off))
        assertEquals(SourceRoute.Services(false), SourceRoute.ofDownload(torrent(p2p = false), false, listOf(rd), on))
        assertEquals(SourceRoute.Peers, SourceRoute.ofDownload(torrent(), true, emptyList(), on))
    }

    @Test fun linksToTakeAlong() {
        assertNull(TestSource(infoHash = null).link)
        val page = TestSource(infoHash = null, externalUrl = "https://www.netflix.com/title/1")
        assertEquals("https://www.netflix.com/title/1", page.link)
        assertEquals("https://www.netflix.com/title/1", page.webAddress)
        assertEquals("https://x.test/f.mkv", page.copy(url = "https://x.test/f.mkv").link)
        val t = TestSource(infoHash = "AB".repeat(20), sources = listOf("tracker:udp://t.test:80/announce", "dht:$hash"))
        assertEquals("magnet:?xt=urn%3Abtih%3A$hash&tr=udp%3A%2F%2Ft.test%3A80%2Fannounce", t.link)
        assertNull(t.webAddress)
        assertNull(t.copy(externalUrl = "file:///etc/hosts").webAddress)
    }
}
