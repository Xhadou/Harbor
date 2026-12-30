package app.harbor.core.picker

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.Codec
import app.harbor.core.streams.Tier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Which sources this phone's decoders manage: they are marked, and never moved in the list. */
class PlayableHereTest {
    /** H.264 and HEVC in ordinary phones: ten bits for HEVC only, AV1 in software up to 1080p. */
    private val phone = PlayableHere(
        listOf(
            VideoDecoder(Codec.avc, 8, 4096, 2176), VideoDecoder(Codec.hevc, 8, 4096, 2176), VideoDecoder(Codec.hevc, 10, 4096, 2176),
            VideoDecoder(Codec.av1, 10, 2048, 2048), VideoDecoder(Codec.vp9, 8, 4096, 2176),
        ),
    )

    private fun stream(title: String, url: String = "https://x.test/$title") = source(AddonStream("a", "A", title = title, url = url), Tier.p1080)
    private fun check(title: String) = phone.check(stream(title).parsed)

    @Test fun tenBitH264NeedsADecoderOfItsOwn() {
        assertEquals(Playable.tooDeep, check("Show.S01E01.1080p.BluRay.x264.10bit-GRP.mkv"))
        assertEquals(Playable.tooDeep, check("[Group] Show - 05 [1080p][Hi10P][x264].mkv"))
        assertEquals(Playable.yes, check("Show.S01E01.1080p.BluRay.x264-GRP.mkv"))
        val more = PlayableHere(listOf(VideoDecoder(Codec.avc, 10, 1920, 1088)))
        assertEquals(Playable.yes, more.check(stream("Show.S01E01.1080p.BluRay.x264.10bit-GRP.mkv").parsed))
        // The bits of a sound are not the picture's, and an HDR name on H.264 says nothing of its depth.
        assertEquals(Playable.yes, check("Film.2020.1080p.BluRay.x264.HDR.mkv"))
        assertEquals(Playable.yes, check("Concert.2020.1080p.BluRay.x264.FLAC.24bit.mkv"))
    }

    @Test fun codecDepthAndSizeAreEachAskedFor() {
        assertEquals(Playable.yes, check("Film.2020.2160p.WEB-DL.DV.HDR.x265.10bit.mkv"))
        assertEquals(Playable.yes, check("Film.2020.2160p.BluRay.REMUX.DV.HEVC.12bit.mkv"))
        assertEquals(Playable.tooDeep, check("Film.2020.1080p.BluRay.x265.12bit.mkv"))
        assertEquals(Playable.noDecoder, check("Film.1999.480p.DVDRip.MPEG2.mkv"))
        assertEquals(Playable.yes, check("Film.2020.1080p.WEB-DL.AV1.10bit.mkv"))
        assertEquals(Playable.tooLarge, check("Film.2020.2160p.WEB-DL.AV1.mkv"))
        assertEquals(Playable.tooDeep, check("Film.2020.2160p.WEB-DL.VP9.HDR10.mkv"))
        // A decoder for ten bits that is too small does not lend its depth to a larger one for eight.
        val mixed = PlayableHere(listOf(VideoDecoder(Codec.hevc, 8, 4096, 2176), VideoDecoder(Codec.hevc, 10, 1920, 1088)))
        assertEquals(Playable.tooLarge, mixed.check(stream("Film.2020.2160p.WEB-DL.HDR10.x265.mkv").parsed))
        assertEquals(Playable.yes, mixed.check(stream("Film.2020.2160p.WEB-DL.x265.mkv").parsed))
    }

    @Test fun whatASourceDoesNotSayIsNotHeldAgainstIt() {
        assertEquals(Playable.yes, check("Some Film"))
        assertEquals(Playable.yes, check("Film.2020.2160p.WEB-DL"))
        assertEquals(Playable.yes, PlayableHere(emptyList()).check(stream("Film.2020.2160p.WEB-DL.AV1.mkv").parsed))
        // An upright size is the same size.
        assertEquals(Playable.yes, PlayableHere(listOf(VideoDecoder(Codec.hevc, 8, 1088, 1920))).check(stream("Film.2020.1080p.WEB-DL.x265.mkv").parsed))
    }

    @Test fun theListKeepsItsOrderAndPlayTakesTheFirstThatPlays() {
        val deep = stream("Show.S01E01.1080p.BluRay.x264.10bit-ONE.mkv")
        val plain = stream("Show.S01E01.1080p.BluRay.x264-TWO.mkv")
        val list = listOf(deep, plain)
        val rows = SourceTable.read(list, isEpisode = true, isAnime = false, here = phone)
        assertEquals(list, rows.map { it.source })
        assertEquals(listOf(Playable.tooDeep, Playable.yes), rows.map { it.playable })
        assertFalse(rows[0].playable.plays)
        assertTrue(rows[1].playable.plays)

        assertEquals(plain, SourcePick.pick(list, preferred = deep, ranked = list, here = phone))
        assertEquals(deep, SourcePick.pick(list, preferred = null, ranked = list))
        // Nothing else to play: it is still offered.
        assertEquals(deep, SourcePick.pick(list, preferred = null, ranked = list, failed = setOf(plain), here = phone))
    }

    @Test fun whatStartsByItselfIsTheFirstThatPlays() {
        val deep = stream("Show.S01E01.1080p.BluRay.x264.10bit-ONE.mkv")
        val plain = stream("Show.S01E01.1080p.BluRay.x264-TWO.mkv")
        val choice = AutoChoice(name = "Show", season = 1, episode = 1)
        assertEquals(listOf(deep, plain), choice.candidates(listOf(deep, plain)))
        assertEquals(listOf(plain, deep), choice.copy(here = phone).candidates(listOf(deep, plain)))
        // What can't be shown is waited out: an addon still to answer may have better.
        val now = AutoSettle.Now(sinceStart = 5.0, sinceFirst = 5.0, asked = listOf("a", "b", "c"), answered = listOf("a"))
        assertTrue(AutoSettle().ready(now, choice, listOf(deep)).go)
        assertFalse(AutoSettle().ready(now, choice.copy(here = phone), listOf(deep)).go)
        assertTrue(AutoSettle().ready(now, choice.copy(here = phone), listOf(plain)).go)
    }
}
