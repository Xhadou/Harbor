package app.harbor.tv

import java.io.IOException
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Addons' addresses and the ids they take, as the Mac has them, and what an opened title that has no page says. */
class AddonAddressTest {
    @Test fun theManifestIsTakenOffAnAddress() {
        assertEquals("https://a.test", addonBase("https://a.test/manifest.json"))
        assertEquals("https://a.test/x=1|y=2", addonBase("https://a.test/x=1|y=2/Manifest.JSON"))
        assertEquals("https://a.test", addonBase("https://a.test/manifest.json/#top"))
        assertEquals("https://a.test/b", addonBase("https://a.test/b/"))
    }

    @Test fun whatFollowsItStaysAtTheEnd() {
        val base = addonBase("https://a.test/u/manifest.json?token=a/b")
        assertEquals("https://a.test/u?token=a/b", base)
        assertEquals("https://a.test/u/catalog/movie/top.json?token=a/b", addonUrl(base, "catalog/movie/top.json"))
        assertEquals("https://a.test/meta/movie/tt1.json", addonUrl("https://a.test", "meta/movie/tt1.json"))
    }

    private fun addon(manifest: String) = Stremio.addonOf(Parser.parseToJsonElement("""{"transportUrl":"https://a.test/manifest.json?k=1","manifest":$manifest}""").jsonObject)!!

    @Test fun anAddonThatNamesNoIdsTakesAny() {
        val any = addon("""{"name":"A","types":["movie"],"idPrefixes":[],"resources":["meta",{"name":"stream","types":["movie"],"idPrefixes":["tt"]}]}""")
        assertEquals("https://a.test?k=1", any.base)
        assertTrue(any.serves("meta", "movie", "mal:1"))
        assertFalse(any.serves("meta", "series", "mal:1"))
        assertTrue(any.serves("stream", "movie", "tt1"))
        assertFalse(any.serves("stream", "movie", "mal:1"))
        assertTrue(addon("""{"name":"A","resources":["meta"]}""").serves("meta", "movie", "x"))
    }

    @Test fun animeOfOtherLists() {
        assertEquals(Anime.Entry("myanimelist", 5), Anime.entryOf("mal:5"))
        assertEquals(Anime.Entry("anilist", 21), Anime.entryOf("anilist:21"))
        assertNull(Anime.entryOf("kitsu:5")); assertNull(Anime.entryOf("mal:x")); assertNull(Anime.entryOf("tt5"))
    }

    @Test fun aTitleNobodyHasIsNotAFailure() {
        assertTrue(Stremio.saysNo(HttpError(404)))
        assertTrue(Stremio.saysNo(NoDetails()))
        assertFalse(Stremio.saysNo(HttpError(503)))
        assertFalse(Stremio.saysNo(HttpError(429)))
        assertFalse(Stremio.saysNo(IOException("offline")))
    }
}
