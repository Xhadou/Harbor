package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StreamTagsTest {
    @Test fun torrentioCached1080p() {
        val t = streamTags("[TB+] Torrentio\n1080p", "X-Men (2000) 1080p BrRip x264 - 1.3GB - YIFY\n👤 52 💾 1.3 GB ⚙️ ThePirateBay")
        assertEquals("1080p", t.resolution)
        assertTrue(t.instant)
        assertEquals("1.3 GB", t.size)
        assertEquals(52, t.seeders)
        assertTrue(t.badges.isEmpty())
    }

    @Test fun uhdDolbyVisionAtmos() {
        val t = streamTags("Torrentio 4k DV", "Dune.2021.2160p.UHD.BluRay.REMUX.DV.HDR.HEVC.TrueHD.Atmos 7.1 💾 78,2 GB")
        assertEquals("4K", t.resolution)
        assertEquals(listOf("Dolby Vision", "Atmos", "HEVC", "Remux"), t.badges)
        assertEquals("78.2 GB", t.size)
        assertFalse(t.instant)
        assertEquals(null, t.seeders)
    }

    @Test fun sourceDropsCacheMarkAndResolution() {
        assertEquals("Torrentio", streamSource("[TB+] Torrentio 1080p"))
        assertEquals("Comet", streamSource("[RD+] Comet 4K"))
        assertEquals("MediaFusion", streamSource("MediaFusion"))
    }

    @Test fun dvIsAWordNotALetterPair() {
        // "dvd" must not read as Dolby Vision.
        assertTrue("Dolby Vision" !in streamTags("Addon", "Movie.1999.DVDRip.x264").badges)
    }
}
