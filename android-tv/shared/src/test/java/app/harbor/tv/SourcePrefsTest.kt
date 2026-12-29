package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Test

class SourcePrefsTest {
    private fun tv(hevc: Boolean = true, hevc10: Boolean = true, av1: Boolean = false, maxVideoHeight: Int = 2160) = DeviceProfile(
        tier = Tier.STANDARD, ramMb = 2000, cores = 4, sdk = 30, glEs = 3, displayHeight = 2160, refreshHz = 60,
        maxVideoHeight = maxVideoHeight, hevc = hevc, hevc10 = hevc10, av1 = av1, dolbyVision = false,
        displayHdr10 = true, displayDolbyVision = false, passthroughEac3 = false, passthroughAc3 = false,
        passthroughDts = false, passthroughTrueHd = false,
    )

    private fun stream(name: String, url: String? = "u") = Stream(name, "", url, null, "a")

    @Test fun qualityOrdersFirst() {
        val list = listOf(
            stream("2160p one"), stream("1080p one"), stream("720p one"),
            stream("1080p torrent", url = null), stream("1080p two"), stream("4K two"),
        )
        val device = tv()
        // Best keeps the TV's own ranking.
        assertEquals(ranked(list, device).map { it.name }, ranked(list, device, SourceChoice()).map { it.name })
        // 1080p: those first, in the order they were ranked; the rest after, as ranked; torrents still last.
        assertEquals(
            listOf("1080p one", "1080p two", "2160p one", "4K two", "720p one", "1080p torrent"),
            ranked(list, device, SourceChoice(quality = PreferredQuality.Fhd)).map { it.name },
        )
        assertEquals(
            listOf("720p one", "2160p one", "4K two", "1080p one", "1080p two", "1080p torrent"),
            ranked(list, device, SourceChoice(quality = PreferredQuality.Hd)).map { it.name },
        )
    }

    @Test fun hidesUnplayable() {
        val list = listOf(
            stream("1080p x264"), stream("1080p torrent", url = null), stream("1080p HEVC 10bit"),
            stream("1080p AV1"), stream("2160p x264"), stream("720p x265"),
        )
        val shown = { device: DeviceProfile -> ranked(list, device, SourceChoice(hideUnplayable = true)).map { it.name }.sorted() }
        // Torrents and AV1 on a TV without its decoder.
        assertEquals(listOf("1080p HEVC 10bit", "1080p x264", "2160p x264", "720p x265"), shown(tv()))
        // No HEVC at all, no 10-bit HEVC, and nothing taller than the decoder takes.
        assertEquals(listOf("1080p x264"), shown(tv(hevc = false, hevc10 = false, maxVideoHeight = 1080)))
        assertEquals(listOf("1080p x264", "2160p x264", "720p x265"), shown(tv(hevc10 = false)))
        // Off, nothing is left out.
        assertEquals(list.size, ranked(list, tv(), SourceChoice()).size)
    }
}
