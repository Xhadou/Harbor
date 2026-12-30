package app.harbor.core.debrid

import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.EpisodeHint
import java.io.IOException
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PastedLinkTest {
    private val hex = "0123456789abcdef0123456789abcdef01234567"

    @Test fun knowsAMagnetAndAHashInBothSpellings() {
        val long = "magnet:?xt=urn:btih:${hex.uppercase()}&dn=Dune.2021.1080p.WEB-DL.mkv&tr=udp%3A%2F%2Ftracker.example%3A80&tr=https://two.example/a"
        assertEquals(
            PastedLink.Magnet(MagnetLink(hex, "Dune.2021.1080p.WEB-DL.mkv", listOf("udp://tracker.example:80", "https://two.example/a"))), PastedLink.of("  $long\n"),
        )
        val bare = PastedLink.Magnet(MagnetLink(hex))
        assertEquals(bare, PastedLink.of(hex.uppercase()))
        // The same twenty bytes in letters.
        assertEquals(hex, MagnetLink.hash("AERUKZ4JVPG66AJDIVTYTK6N54ASGRLH"))
        assertEquals(hex, MagnetLink.hash("aerukz4jvpg66ajdivtytk6n54asgrlh"))
        assertEquals(bare, PastedLink.of("magnet:?xt=urn:btih:AERUKZ4JVPG66AJDIVTYTK6N54ASGRLH"))
        assertEquals(PastedLink.Magnet(null), PastedLink.of("magnet:?dn=nothing"))
        assertEquals(PastedLink.Magnet(null), PastedLink.of("MAGNET:"))
        for (no in listOf("dune", "", hex.dropLast(1))) assertNull(PastedLink.of(no))
        // What isn't percent-encoded stays as it is.
        assertEquals("100% Film", MagnetLink.of("magnet:?xt=urn:btih:$hex&dn=100%+Film")?.name)
    }

    @Test fun knowsAVideosAddress() {
        val a = "https://films.example/a/The%20Film.mkv?token=1#t"
        assertEquals(PastedLink.Video(a), PastedLink.of(a))
        assertEquals("The Film.mkv", PastedLink.fileName(a))
        assertNotNull(PastedLink.of("HTTP://films.example/x.M3U8"))
        for (no in listOf("https://films.example/page.html", "https://films.mp4", "ftp://a.example/x.mp4", "x.mp4")) assertNull(PastedLink.of(no))
        assertNull(PastedLink.fileName("https://films.example/"))
    }

    @Test fun goesByAnIdThatSaysNothingOfTheLink() {
        val a = PastedLink.of("https://films.example/a/one.mkv?token=secret")!!
        assertTrue(PastedLink.isOwnId(a.ownId))
        assertFalse("$a", "secret" in "$a" || "films" in "$a")
        assertEquals(39, a.ownId.length)
        assertEquals(a.ownId, PastedLink.of("https://films.example/a/one.mkv?token=secret")!!.ownId)
        assertNotEquals(a.ownId, PastedLink.of("https://films.example/a/one.mkv?token=other")!!.ownId)
        assertFalse("films" in a.ownId || hex in PastedLink.of(hex)!!.ownId || PastedLink.isOwnId("tt1") || PastedLink.isOwnId("local:x"))
    }

    @Test fun readsTheReleasesName() {
        assertEquals(MagnetLink.Reading("Dune", year = 2021, resolution = "1080p"), MagnetLink(hex, "Dune.2021.1080p.WEB-DL.x264-GRP").reading)
        assertEquals(MagnetLink.Reading("The Show", season = 2, episode = 5, resolution = "720p"), MagnetLink(hex, "The.Show.S02E05.720p.mkv").reading)
        assertNull(MagnetLink(hex).reading)
        assertNull(MagnetLink(hex).plainName)
        assertEquals("Some Name", MagnetLink(hex, "[Group] Some_Name.mkv").plainName)
        assertEquals(68, MagnetLink(hex, "a".repeat(90)).plainName?.length)
    }

    @Test fun becomesASource() {
        val s = MagnetLink(hex, "x", listOf("udp://t.example:1")).stream(TorrentSource.File(3, "Pack/Two.mkv", 9))
        assertEquals(AddonStream("", "", title = "x", infoHash = hex, fileIdx = 3.0, sources = listOf("tracker:udp://t.example:1"), behaviorHints = AddonStream.BehaviorHints(filename = "Two.mkv")), s)
        val files = listOf(TorrentSource.File(0, "a.nfo", 99), TorrentSource.File(1, "a.mkv", 5), TorrentSource.File(2, "b.mp4", 8))
        assertEquals(listOf(2, 1), TorrentSource.videos(files).map { it.index })
    }

    private class Title(val id: String, val name: String, val year: String? = null)
    private fun search(films: suspend (String) -> List<Title> = { emptyList() }, shows: suspend (String) -> List<Title> = { emptyList() }) =
        MagnetSearch(films, shows, { it.name }, { it.year })

    @Test fun findsTheTitleItBelongsTo() = runBlocking {
        val list = listOf(Title("tt1", "Dune Drifter", "2020"), Title("tt2", "Dune", "1984"), Title("tt3", "Dune", "2021"))
        val s = search()
        assertEquals(listOf("tt3", "tt2", null, null), listOf(s.magnetBest(list, "Dune", 2021), s.magnetBest(list, "Dune", null), s.magnetBest(list, "Arrival", null), s.magnetBest(list, "!", null)).map { it?.id })
        val both = search({ listOf(Title("tt8", "The Show")) }, { listOf(Title("tt9", "The Show")) })
        fun link(name: String?) = MagnetLink(hex, name)
        both.title(link("The.Show.S02E05.720p")).let { assertEquals(Triple("tt9", 2, 5), Triple(it?.meta?.id, it?.season, it?.episode)) }
        // A whole season is a show's.
        both.title(link("The.Show.S02.1080p")).let { assertEquals(Triple("tt9", 2, null), Triple(it?.meta?.id, it?.season, it?.episode)) }
        assertEquals("tt8", both.title(link("The.Show.2020"))?.meta?.id)
        assertNull(both.title(link(null)))
        assertEquals("tt9", search({ throw IOException() }, { listOf(Title("tt9", "The Show")) }).title(link("The.Show.2020"))?.meta?.id)
        assertEquals(EpisodeHint(1, 2), MagnetLink.episode("Pack/S01E02.mkv"))
    }
}
