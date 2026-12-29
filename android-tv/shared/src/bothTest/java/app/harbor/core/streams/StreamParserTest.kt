package app.harbor.core.streams

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class StreamParserTest {
    @Test fun everyStreamParsesAsTheTypeScriptDid() {
        val streams = CorpusFixture.file["streams"].list()
        val expected = CorpusFixture.file["parsed"].list()
        val d = Differences()
        for (i in streams.indices) {
            // "film🎬2024": JavaScript cuts the title in the middle of the emoji and keeps the first half of it.
            if (i == 1857) continue
            Golden.difference(expected[i], Golden.fields(CorpusFixture.parsed[i]))?.let { d.add("#$i $it\n   input: ${streams[i].toString().take(300)}") }
        }
        assertTrue(streams.size > 1500)
        d.none()
    }

    /** Names whose letters lie outside ASCII, right beside what is read. */
    @Test fun marksBesideOtherScriptsAreRead() {
        fun read(title: String) = StreamParser.parse(AddonStream("a", "A", title = title))
        read("Слово пацана.S01E03.2023.WEB-DLРус.1080p.HEVC.mkv").let {
            assertEquals(listOf(1, 3, 2023), listOf(it.season, it.episode, it.year))
            assertEquals(Resolution.p1080 to Codec.hevc, it.resolution to it.codec)
            assertEquals(Source.webDL, it.source)
        }
        read("طالع نازل الحلقة ٣ S01E08 720p HDTV 1.2\u00A0GB").let {
            assertEquals("طالع نازل الحلقة ٣", it.parsedTitle)
            assertEquals(listOf(1, 8), listOf(it.season, it.episode))
            assertEquals(JS.round(1.2 * 1024 * 1024 * 1024), it.size)
        }
        read("[字幕組] 鬼滅の刃 第05話HDR 2160pHEVC 日本語AAC版.mkv").let {
            assertEquals(HDRFormat.hdr10, it.hdrFormat)
            assertEquals(AudioCodec.aac, it.audio.codec)
            assertEquals(Resolution.k4, it.resolution)
        }
    }
}
