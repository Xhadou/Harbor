package app.harbor.tv

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** One field that isn't what it should be costs that field alone, as on the Mac (Models.swift). */
class ReadingTest {
    private fun meta(json: String) = metaOf(Parser.parseToJsonElement(json))
    private fun item(json: String) = libItemOf(Parser.parseToJsonElement(json))

    @Test fun aTitleAsItShouldBe() {
        val m = meta("""{"id":"tt1","type":"series","name":"A","poster":"p","imdbRating":"8.1","imdb_id":"tt1","genres":["Drama"],"cast":["X"],
            "videos":[{"id":"tt1:1:2","title":"Two","season":1,"episode":2,"released":"2020-01-01T00:00:00.000Z"}],"trailerStreams":[{"ytId":"y","title":"T"}],"new":{"x":1}}""")!!
        assertEquals(Meta("tt1", "series", "A", poster = "p", imdbRating = "8.1", imdb_id = "tt1", genres = listOf("Drama"), cast = listOf("X"),
            videos = listOf(Video("tt1:1:2", "Two", season = 1, episode = 2, released = "2020-01-01T00:00:00.000Z")), trailerStreams = listOf(TrailerStream("y", "T"))), m)
    }

    @Test fun numbersStandForTexts() {
        val m = meta("""{"id":7,"name":1917,"imdbRating":8.2,"runtime":119,"releaseInfo":2019}""")!!
        assertEquals(listOf("7", "1917", "8.2", "119", "2019"), listOf(m.id, m.name, m.imdbRating, m.runtime, m.releaseInfo))
    }

    @Test fun aFieldOfAnotherKindIsItsDefault() {
        val m = meta("""{"id":"tt1","name":"A","poster":{"url":"p"},"description":["x"],"releaseInfo":null,"genres":"Drama","cast":[null,"X",{"name":"Y"}],"videos":{},"trailerStreams":null}""")!!
        assertEquals(Meta("tt1", "", "A", cast = listOf("X")), m)
    }

    @Test fun oneBadEpisodeDoesNotLoseThePage() {
        val m = meta("""{"id":"tt1","videos":[{"id":"a","season":"2","episode":"3"},{"id":"b","season":null,"episode":{}},"c",{"id":"d","season":1.0,"episode":4,"thumbnail":[]}]}""")!!
        assertEquals(listOf("a" to "2:3", "b" to "0:0", "d" to "1:4"), m.videos.map { it.id to it.key })
    }

    @Test fun sourcesThatComeWithAnEpisodeAreRead() {
        val m = meta("""{"id":"own:1","videos":[{"id":"a","streams":[{"url":"https://a.test/1","name":"HD"}]},{"id":"b","streams":"x"},{"id":"c"},{"id":"d","streams":[]}]}""")!!
        assertEquals(listOf(listOf("https://a.test/1"), null, null, emptyList<String>()), m.videos.map { v -> v.streams?.map { it.url } })
    }

    @Test fun whatIsNoObjectIsNoTitle() {
        assertNull(meta("null")); assertNull(meta("[]")); assertNull(metaOf(null))
    }

    @Test fun aLibraryItemWithOddFieldsIsStillThere() {
        val i = item("""{"_id":"tt1","name":null,"type":"movie","removed":"false","temp":true,"_mtime":"2026-01-01T00:00:00Z","state":{"timeOffset":"5000","duration":7200000.0,"flaggedWatched":true,"season":"x","video_id":12}}""")!!
        assertEquals(LibItem("tt1", "", "movie", temp = true, _mtime = "2026-01-01T00:00:00Z", state = LibState(timeOffset = 5000, duration = 7_200_000, video_id = "12")), i)
        assertNull(item("""{"_id":"tt1","state":[]}""")!!.state)
        assertNull(item("""{"name":"A"}"""))
        assertNull(item("""{"_id":null}"""))
    }

    @Test fun aNumberTooLargeIsNone() {
        assertEquals("0:1", meta("""{"id":"a","videos":[{"season":99999999999,"episode":1}]}""")!!.videos.single().key)
        assertTrue(meta("""{"id":"a","videos":[]}""")!!.videos.isEmpty())
    }
}
