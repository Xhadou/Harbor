package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Fields made by the Mac's stremio-watched.ts, so both apps tick the same episodes. */
class WatchedBitsTest {
    // Seasons 0 (two specials) to 3, ten episodes each, given in reverse to check the ordering.
    private val videos = (0..3).flatMap { s ->
        (1..(if (s == 0) 2 else 10)).map { e ->
            Video(id = "tt0903747:$s:$e", season = s, episode = e, released = "20${10 + s}-01-${"%02d".format(e)}T00:00:00.000Z")
        }
    }.reversed()

    private val macField = "tt0903747:3:10:32:eJyTY2BsAAAA/gCg"
    private val macKeys = setOf("1:1", "1:2", "1:3", "2:5", "3:10", "0:2")

    @Test fun readsTheMacsField() {
        assertEquals(macKeys, WatchedBits.decode(macField, videos))
    }

    @Test fun readsAFieldWrittenBeforeANewSeason() {
        // Encoded on the Mac against seasons 0-2 only; season 3 came out later.
        assertEquals(setOf("1:1", "2:10"), WatchedBits.decode("tt0903747:2:10:22:eJxjYVAAAAAvACU=", videos))
    }

    @Test fun writesWhatItReads() {
        val field = WatchedBits.encode(macKeys, videos)!!
        assertEquals("tt0903747:3:10:32", field.substringBeforeLast(':'))
        assertEquals(macKeys, WatchedBits.decode(field, videos))
    }

    @Test fun ticksOneEpisode() {
        val field = WatchedBits.withWatched(macField, videos, "tt0903747:2:6")!!
        assertEquals(macKeys + "2:6", WatchedBits.decode(field, videos))
        assertEquals(field, WatchedBits.withWatched(field, videos, "tt0903747:2:6"))
        assertEquals(setOf("1:4"), WatchedBits.decode(WatchedBits.withWatched(null, videos, "tt0903747:1:4"), videos))
    }

    @Test fun leavesAFieldItCannotLineUp() {
        assertNull(WatchedBits.withWatched("tt9999999:1:1:32:eJyTY2BsAAAA/gCg", videos, "tt0903747:1:4"))
        assertNull(WatchedBits.decode("garbage", videos))
    }
}
