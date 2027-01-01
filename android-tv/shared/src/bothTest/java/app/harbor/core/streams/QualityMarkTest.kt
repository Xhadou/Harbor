package app.harbor.core.streams

import app.harbor.core.streams.QualityMark.Channels
import app.harbor.core.streams.QualityMark.From
import app.harbor.core.streams.QualityMark.Heard
import app.harbor.core.streams.QualityMark.Imax
import app.harbor.core.streams.QualityMark.Light
import app.harbor.core.streams.QualityMark.Picture
import app.harbor.core.streams.QualityMark.Range
import app.harbor.core.streams.QualityMark.Release
import app.harbor.core.streams.QualityMark.Sound
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** QualityMarkTests.swift. */
class QualityMarkTest {
    private fun parsed(name: String) = StreamParser.parse(AddonStream("a", "Addon", title = name, url = "http://x/film"))

    @Test fun aSourceIsMarkedForWhatItSays() {
        assertEquals(listOf(Picture("4K"), Release(From.Disc, "Remux"), Range(Light.DolbyVision), Sound(Heard.Atmos), Channels("7.1")), QualityMark.of(parsed("Film.2020.2160p.UHD.BluRay.REMUX.DV.HEVC.TrueHD.7.1.Atmos")))
        assertEquals(listOf(Picture("1080p"), Release(From.Web, "WEB-DL"), Sound(Heard.DigitalPlus), Channels("5.1")), QualityMark.of(parsed("Film.2020.1080p.WEB-DL.DDP5.1.H.264")))
        assertTrue(Imax in QualityMark.of(parsed("Film.2020.IMAX.2160p.BluRay.HDR10.DTS-HD.MA.5.1")))
        assertTrue(QualityMark.of(parsed("Film.2020.HDCAM")).any { it is Release && it.from == From.Camera })
        assertTrue(QualityMark.of(parsed("Film")).isEmpty())
    }

    @Test fun whatHasNoMarkIsLeftForWords() {
        assertEquals(listOf("HEVC"), SourceDescription.unmarked(parsed("Film.2020.2160p.WEB-DL.DV.HEVC.DDP5.1.Atmos")))
        assertEquals(listOf("H.264", "AAC"), SourceDescription.unmarked(parsed("Film.2020.1080p.WEBRip.x264.AAC")))
    }

    @Test fun aFilmIsMarkedForWhatPlays() {
        val said = parsed("Film.2020.2160p.WEB-DL.DV.HEVC.DDP5.1.Atmos")
        assertEquals(listOf(Picture("4K"), Release(From.Web, "WEB-DL"), Range(Light.DolbyVision), Sound(Heard.Atmos), Channels("5.1")), QualityMark.playing(3840, 1600, Light.Hdr, Heard.DigitalPlus, 6, said))
        // It said more than there is.
        assertEquals(listOf(Picture("1080p"), Release(From.Web, "WEB-DL")), QualityMark.playing(1920, 1080, null, null, 2, said))
        assertEquals(listOf(Picture("4K"), Range(Light.Hlg), Sound(Heard.Dts), Channels("7.1")), QualityMark.playing(3840, 2160, Light.Hlg, Heard.Dts, 8, null))
        assertTrue(QualityMark.playing(0, 0, null, null, 0, null).isEmpty())
    }

    @Test fun threeAtMostWhileItPlays() {
        assertEquals(listOf(Picture("4K"), Range(Light.DolbyVision), Sound(Heard.Atmos)),
            QualityMark.brief(listOf(Picture("4K"), Release(From.Disc, "Remux"), Range(Light.DolbyVision), Imax, Sound(Heard.Atmos), Channels("7.1"))))
        assertTrue(QualityMark.brief(listOf(Release(From.Web, "WEB-DL"), Channels("5.1"))).isEmpty())
    }

    @Test fun theWordManIsNoLanguage() {
        for (name in listOf("Spider-Man.Brand.New.Day.2026.2160p.WEB-DL.DDP5.1.Atmos-FLUX.mkv", "Iron Man 3 2013 1080p BluRay x264", "SPIDER-MAN.NO.WAY.HOME.2021.1080p.WEB-DL"))
            assertFalse(name, "Chinese" in parsed(name).audioLanguages)
        assertTrue("Chinese" in parsed("Hero 2002 1080p BluRay MANDARIN x264").audioLanguages)
    }

    @Test
    fun aPictureIsNamedAfterTheNearestSize() {
        for ((size, name) in listOf((3840 to 1600) to "4K", (3832 to 1596) to "4K", (2880 to 2160) to "4K", (2560 to 1440) to "1440p", (2048 to 858) to "1080p", (1920 to 1080) to "1080p", (1920 to 800) to "1080p", (1916 to 796) to "1080p", (1800 to 1080) to "1080p", (1440 to 1080) to "1080p", (1280 to 720) to "720p", (1276 to 532) to "720p", (960 to 720) to "720p", (854 to 480) to "480p", (720 to 576) to "480p", (640 to 360) to "SD")) {
            assertEquals("$size", listOf(Picture(name)), QualityMark.playing(size.first, size.second, null, null, 0, null))
        }
    }
}
