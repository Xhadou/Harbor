package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class AddonManagerTest {
    private fun addon(id: String, url: String = "https://$id.example/manifest.json", protected: Boolean = false, extra: String? = null): JsonObject =
        buildJsonObject {
            put("transportUrl", url)
            put("transportName", "")
            putJsonObject("manifest") { put("id", id); put("name", id.uppercase()); put("version", "1.0.0") }
            putJsonObject("flags") { put("official", false); put("protected", protected) }
            if (extra != null) put("extra", extra)
        }

    private fun ids(list: List<JsonObject>?) = list?.map { AddonManager.idOf(it) }

    @Test fun moveKeepsOthers() {
        val list = listOf(addon("a"), addon("b"), addon("c"), addon("d"))
        assertEquals(listOf("a", "c", "b", "d"), ids(AddonManager.move(list, AddonManager.urlOf(list[2])!!, -1)))
        assertEquals(listOf("a", "b", "d", "c"), ids(AddonManager.move(list, AddonManager.urlOf(list[2])!!, 1)))
        // At either end, or for an address not installed, nothing moves.
        assertEquals(listOf("a", "b", "c", "d"), ids(AddonManager.move(list, AddonManager.urlOf(list[0])!!, -1)))
        assertEquals(listOf("a", "b", "c", "d"), ids(AddonManager.move(list, AddonManager.urlOf(list[3])!!, 1)))
        assertEquals(listOf("a", "b", "c", "d"), ids(AddonManager.move(list, "https://gone.example/manifest.json", 1)))
        // The descriptors themselves are untouched.
        assertSame(list[1], AddonManager.move(list, AddonManager.urlOf(list[2])!!, -1)[2])
    }

    @Test fun removeRefusesProtected() {
        val cinemeta = addon(AddonManager.CINEMETA_ID, url = "https://v3-cinemeta.strem.io/manifest.json")
        val local = addon("org.stremio.local", url = "http://127.0.0.1:11470/local-addon/manifest.json", protected = true)
        val list = listOf(cinemeta, addon("a"), local, addon("b"))
        // Cinemeta even when Stremio doesn't flag it, and whatever Stremio flags protected.
        assertNull(AddonManager.remove(list, AddonManager.urlOf(cinemeta)!!))
        assertNull(AddonManager.remove(list, AddonManager.urlOf(local)!!))
        assertNull(AddonManager.remove(list, "https://gone.example/manifest.json"))
        assertEquals(listOf(AddonManager.CINEMETA_ID, "org.stremio.local", "b"), ids(AddonManager.remove(list, AddonManager.urlOf(list[1])!!)))
    }

    @Test fun replaceInPlace() {
        val list = listOf(addon("a", extra = "kept"), addon("b"), addon("c"))
        val configured = addon("b", url = "https://b.example/opts=xyz/manifest.json")
        val out = AddonManager.replace(list, AddonManager.urlOf(list[1])!!, configured)
        assertEquals(listOf("a", "b", "c"), ids(out))
        assertEquals("https://b.example/opts=xyz/manifest.json", AddonManager.urlOf(out[1]))
        // Fields this app doesn't know survive the write.
        assertEquals("kept", out[0]["extra"]!!.jsonPrimitive.content)
        // The new address already installed further down: one copy, in the old one's place.
        val twice = listOf(addon("a"), addon("b"), addon("c"), configured)
        assertEquals(
            listOf("https://a.example/manifest.json", "https://b.example/opts=xyz/manifest.json", "https://c.example/manifest.json"),
            AddonManager.replace(twice, AddonManager.urlOf(twice[1])!!, configured).map { AddonManager.urlOf(it) },
        )
    }

    @Test fun normalisesStremioScheme() {
        assertEquals("https://torrentio.strem.fun/abc/manifest.json", AddonManager.normalise("stremio://torrentio.strem.fun/abc/manifest.json"))
        assertEquals("https://torrentio.strem.fun/manifest.json", AddonManager.normalise("  https://torrentio.strem.fun/configure "))
        assertEquals("https://addon.example/x/manifest.json", AddonManager.normalise("https://addon.example/x/#/configure"))
        assertEquals("https://addon.example/manifest.json", AddonManager.normalise("addon.example/"))
        assertEquals("https://addon.example/manifest.json?k=1", AddonManager.normalise("https://addon.example/manifest.json?k=1"))
        assertNull(AddonManager.normalise("not an address"))
        assertNull(AddonManager.normalise(""))
        assertNull(AddonManager.normalise("ftp://addon.example/manifest.json"))
        // And back: where an addon's options are set. Only the addon's own page: the configured
        // path can hold a debrid key, and this address goes to the phone through Harbor's service.
        assertEquals(
            "https://torrentio.strem.fun/configure",
            AddonManager.configurePage("https://torrentio.strem.fun/providers=yts,eztv|sort=qualitysize|realdebrid=ABCDEF0123456789/manifest.json"),
        )
        assertEquals("https://torrentio.strem.fun/configure", AddonManager.configurePage("https://torrentio.strem.fun/manifest.json?k=1"))
        assertEquals("http://127.0.0.1:7000/configure", AddonManager.configurePage("http://user:secret@127.0.0.1:7000/abc/manifest.json"))
    }
}
