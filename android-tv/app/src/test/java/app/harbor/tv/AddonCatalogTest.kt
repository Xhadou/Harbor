package app.harbor.tv

import kotlinx.coroutines.test.runTest
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AddonCatalogTest {
    private val official = """
        {"addons":[
          {"transportUrl":"https://v3-cinemeta.strem.io/manifest.json","transportName":"http",
           "manifest":{"id":"com.linvo.cinemeta","name":"Cinemeta","version":"3.0.12","description":"The official addon for movie and series catalogs"},
           "flags":{"official":true,"protected":true}},
          {"transportUrl":"https://opensubtitles.strem.io/manifest.json","transportName":"http",
           "manifest":{"id":"org.stremio.opensubtitles","name":"OpenSubtitles","version":"1.0.0","description":"Subtitles"},
           "flags":{"official":true}}
        ]}
    """.trimIndent()

    private val community = """
        {"addons":[
          {"transportUrl":"https://torrentio.strem.fun/manifest.json","transportName":"http",
           "manifest":{"id":"com.stremio.torrentio.addon","name":"Torrentio","version":"0.0.15","description":"Provides torrent streams from scraped torrent providers.",
             "behaviorHints":{"configurable":true}}},
          {"transportUrl":"https://needs.example/manifest.json","transportName":"http",
           "manifest":{"id":"example.needs","name":"Needs setup","version":"1.0.0",
             "behaviorHints":{"configurable":true,"configurationRequired":true}}},
          {"transportUrl":"https://v3-cinemeta.strem.io/manifest.json","manifest":{"id":"com.linvo.cinemeta","name":"Cinemeta again"}},
          {"manifest":{"id":"no.address","name":"No address"}},
          "not an addon"
        ]}
    """.trimIndent()

    private fun serving(vararg bodies: Pair<String, String?>): OkHttpClient = OkHttpClient.Builder().addInterceptor(Interceptor { chain ->
        val url = chain.request().url.toString()
        val body = bodies.firstOrNull { url.endsWith(it.first) }?.second
        Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1)
            .code(if (body == null) 500 else 200).message("")
            .body((body ?: "").toResponseBody("application/json".toMediaType()))
            .build()
    }).build()

    @Test fun parsesCatalogue() = runTest {
        val got = AddonCatalog.fetch(serving("official.json" to official, "community.json" to community))
        assertTrue(got is CatalogResult.Loaded)
        val list = (got as CatalogResult.Loaded).addons
        // Official first, each addon once, nothing without an address.
        assertEquals(listOf("com.linvo.cinemeta", "org.stremio.opensubtitles", "com.stremio.torrentio.addon", "example.needs"), list.map { it.id })
        assertEquals(listOf(true, true, false, false), list.map { it.official })
        val torrentio = list[2]
        assertEquals("Torrentio", torrentio.name)
        assertTrue(torrentio.configurable)
        assertFalse(torrentio.needsSetup)
        assertTrue(list[3].needsSetup)
        // What gets installed is the catalogue's descriptor, whole.
        assertEquals("https://torrentio.strem.fun/manifest.json", AddonManager.urlOf(torrentio.descriptor))
        // Installed ones are marked by the addon, whatever options their address carries.
        val installed = setOf("com.stremio.torrentio.addon")
        assertEquals(listOf(false, false, true, false), list.map { it.installedIn(installed) })
    }

    @Test fun failureIsReported() = runTest {
        val down = OkHttpClient.Builder().addInterceptor(Interceptor { throw java.io.IOException("offline") }).build()
        val none = AddonCatalog.fetch(down)
        assertTrue(none is CatalogResult.Failed)
        assertTrue((none as CatalogResult.Failed).note.isNotBlank())
        // A server error or a page that isn't the catalogue is a failure too, never an empty list.
        assertTrue(AddonCatalog.fetch(serving()) is CatalogResult.Failed)
        assertTrue(AddonCatalog.fetch(serving("official.json" to "<html>", "community.json" to "{}")) is CatalogResult.Failed)
        // One half reached still shows that half.
        val half = AddonCatalog.fetch(serving("official.json" to official))
        assertEquals(2, (half as CatalogResult.Loaded).addons.size)
    }
}
