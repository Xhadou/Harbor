package app.harbor.core.library

import app.harbor.core.titles.AnimeIds
import app.harbor.core.titles.HttpReply
import app.harbor.core.titles.Send
import app.harbor.core.titles.animeIds
import app.harbor.tv.Meta
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OtherIdsTest {
    /** Whatever it is asked, the answer is about MyAnimeList's 5. */
    private val send: Send = { r ->
        if (r.url == "https://relations.yuna.moe/api/ids" && r.method == "POST") HttpReply(200, """{"kitsu":42,"myanimelist":5,"anilist":7}""") else HttpReply(404, "{}")
    }

    @Test fun anAnimeCardIsKnownByItsKitsuEntry() = runBlocking {
        val ids = OtherIds(null, { error("not asked") }, send)
        assertEquals("kitsu:42", ids.addonId("mal:5"))
        assertEquals("kitsu:42", ids.addonId("anilist:7"))
        assertNull(ids.addonId("mal:6"))
        assertNull(ids.addonId("anilist:5"))
    }

    @Test fun aTitlesPageTakesNoOtherShowsNumbers() = runBlocking {
        suspend fun of(id: String) = animeIds(Meta(id = id, type = "series", name = "A"), isAnime = true, fetch = { "{}" }, send = send)
        assertEquals(AnimeIds(42, 7, 5), of("kitsu:42"))
        assertEquals(AnimeIds(43, null, null), of("kitsu:43"))
    }
}
