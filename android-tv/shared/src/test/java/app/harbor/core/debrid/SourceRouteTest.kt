package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.DebridSlug
import app.harbor.core.streams.DebridSlug.ad
import app.harbor.core.streams.DebridSlug.rd
import app.harbor.core.streams.DebridSlug.tb
import app.harbor.core.streams.StreamParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val MARKED = "[RD download] Torrentio"

class SourceRouteTest {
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
        assertEquals(SourceRoute.PeersFirst, SourceRoute.of(torrent(MARKED), listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.of(torrent(MARKED), listOf(rd), off))
        assertEquals(SourceRoute.Services(false), SourceRoute.of(torrent(MARKED, seeders = 1), listOf(rd), on))
    }

    @Test fun peersAreAskedAboutAndServicesAreNot() {
        assertTrue(SourceRoute.asks(torrent(), emptyList(), on, consent = false))
        assertFalse(SourceRoute.asks(torrent(), emptyList(), on, consent = true))
        assertFalse(SourceRoute.asks(torrent(), listOf(rd), on, consent = false))
        assertTrue(SourceRoute.asks(torrent(MARKED), listOf(rd), on, consent = false))
        assertFalse(SourceRoute.asks(torrent(MARKED, by = arrayOf(rd)), listOf(rd), on, consent = false))
    }

    @Test fun onlyHeldSourcesStartByThemselves() {
        assertFalse(SourceRoute.startsItself(torrent(), listOf(rd), on, consent = false))
        assertTrue(SourceRoute.startsItself(torrent(), listOf(rd), on, consent = true))
        assertFalse(SourceRoute.startsItself(torrent(), listOf(rd), off, consent = true))
        assertTrue(SourceRoute.startsItself(torrent(by = arrayOf(rd)), listOf(rd), off, consent = false))
        assertTrue(SourceRoute.startsItself(StreamParser.parse(AddonStream("a", "A", url = "https://x.test/f.mkv")), emptyList(), off, consent = false))
    }

    @Test fun aDownloadPrefersPeersForWhatNoServiceHolds() {
        assertEquals(SourceRoute.Peers, SourceRoute.ofDownload(torrent(), false, listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.ofDownload(torrent(), true, listOf(rd), on))
        assertEquals(SourceRoute.Services(false), SourceRoute.ofDownload(torrent(), false, listOf(rd), off))
        assertEquals(SourceRoute.Services(false), SourceRoute.ofDownload(torrent("[RD+] Torrentio"), false, listOf(rd), on))
        assertEquals(SourceRoute.Peers, SourceRoute.ofDownload(torrent(), true, emptyList(), on))
    }

    @Test fun linksToTakeAlong() {
        assertNull(AddonStream("a", "A").link)
        val page = AddonStream("a", "A", externalUrl = "https://www.netflix.com/title/1")
        assertEquals("https://www.netflix.com/title/1", page.link)
        assertEquals("https://www.netflix.com/title/1", page.webAddress)
        assertEquals("https://x.test/f.mkv", page.copy(url = "https://x.test/f.mkv").link)
        val t = AddonStream("a", "A", infoHash = "AB".repeat(20), sources = listOf("tracker:udp://t.test:80/announce", "dht:$hash"))
        assertEquals("magnet:?xt=urn%3Abtih%3A$hash&tr=udp%3A%2F%2Ft.test%3A80%2Fannounce", t.link)
        assertNull(t.webAddress)
        assertNull(t.copy(externalUrl = "file:///etc/hosts").webAddress)
    }

    @Test fun trackersStayOutOfLogs() {
        val passkey = "https://t.test/PASSKEY/announce"
        val stream = AddonStream("a", "A", infoHash = hash, sources = listOf("tracker:$passkey"), addonUrl = "https://a.test/PASSKEY")
        val magnet = MagnetLink(hash, "Film", listOf(passkey))
        val all = listOf(TorrentSource.of(stream), magnet, PastedLink.Magnet(magnet), magnet.stream(), stream, StreamParser.parse(stream), SourceServices(library = listOf(stream)))
        for (it in all) assertFalse("$it", "PASSKEY" in "$it")
    }
}
