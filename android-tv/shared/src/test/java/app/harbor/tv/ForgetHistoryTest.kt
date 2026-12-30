package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A title taken out of the history, against an account and a Stremio login in memory. */
@OptIn(ExperimentalCoroutinesApi::class)
class ForgetHistoryTest {
    private val docs = ConcurrentHashMap<String, Pair<Long, JsonObject>>()
    /** What Stremio has, by id. */
    private val cloud = ConcurrentHashMap<String, JsonObject>()
    @Volatile private var down = ""
    private val prefs = FakePrefs().apply {
        map["harborUserId"] = "acct"
        map["harborToken"] = "t"
        map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { (it * 7 + 3).toByte() })
    }
    private val a = TvProfile("a", "A", null, "#888888", isPrimary = true)
    private val film = Meta(id = "tt5", type = "movie", name = "Film")
    private lateinit var model: AppModel

    private fun json(text: String) = Parser.parseToJsonElement(text).jsonObject

    private fun answer(url: String, body: String): String? = when {
        url.startsWith("$HARBOR_SERVICE/sync/v1/state") -> buildJsonObject {
            put("docs", JsonArray(docs.map { (k, v) -> buildJsonObject { put("key", k); put("rev", v.first); put("value", v.second) } }))
        }.toString()
        url.startsWith("$HARBOR_SERVICE/sync/v1/push") -> {
            val w = json(body)["writes"]!!.jsonArray.first().jsonObject
            val key = w["key"]!!.jsonPrimitive.content
            docs[key] = (docs[key]?.first ?: 0L) + 1 to w["value"]!!.jsonObject
            """{"results":[{"ok":true}]}"""
        }
        url.endsWith("/datastoreMeta") -> """{"result":[${cloud.values.joinToString(",") { "[${it["_id"]},${it["_mtime"]}]" }}]}"""
        url.endsWith("/datastoreGet") -> json(body)["ids"]!!.jsonArray.mapNotNull { cloud[it.jsonPrimitive.content] }.let { """{"result":${JsonArray(it)}}""" }
        url.endsWith("/datastorePut") -> {
            json(body)["changes"]!!.jsonArray.forEach { cloud[it.jsonObject["_id"]!!.jsonPrimitive.content] = it.jsonObject }
            """{"result":{"success":true}}"""
        }
        else -> null
    }

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        docs["account:profiles"] = 1L to json("""{"profiles":[{"syncId":"a","name":"A","isPrimary":true}]}""")
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            val url = chain.request().url.toString()
            if (down.isNotEmpty() && down in url) throw java.io.IOException("offline")
            val said = answer(url, Buffer().also { chain.request().body?.writeTo(it) }.readUtf8())
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(if (said == null) 404 else 200).message("")
                .body((said ?: "{}").toResponseBody("application/json".toMediaType())).build()
        }.build()
    }

    private fun open(stremio: Boolean) {
        if (stremio) prefs.map["authKey"] = "key"
        model = AppModel(Application(), FakeHost(prefs = prefs))
        runBlocking { withTimeout(10_000) { while (model.profiles.isEmpty() || model.rosterLoading) delay(10) } }
        model.active = a
        assertEquals(stremio, model.hasStremioLogin)
    }

    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        if (::model.isInitialized) runBlocking { withTimeout(10_000) { model.viewModelScope.coroutineContext.job.cancelAndJoin() } }
        Dispatchers.resetMain()
    }

    private suspend fun left(id: String, type: String, key: String, at: Long = System.currentTimeMillis() - 1_000) = assertTrue(model.vault.recordWatching(
        "a", buildJsonObject { put("id", id); put("type", type); put("name", id); put("positionMs", 60_000); put("durationMs", 600_000); put("t", at) },
        key, buildJsonObject { put("ms", 60_000); put("t", at) }, finishedMovie = false,
    ))
    private fun places() = model.vault.privatePlaces("a").map { it._id }.toSet()

    @Test fun aHistoryOfItsOwnLosesTheTitleByAnyOfItsIds() = runBlocking {
        open(stremio = false)
        left("tt5", "movie", "tt5"); left("tmdb:7", "series", "tmdb:7|s1e2"); left("tt6", "movie", "tt6")
        model.continueWatching = listOf(LibItem("tt5", type = "movie"), LibItem("tt6", type = "movie"))
        assertTrue(model.forgetHistory(film, listOf("tt5")))
        assertEquals(setOf("tmdb:7", "tt6"), places())
        assertTrue(model.continueWatching.none { it._id == "tt5" })
        assertTrue(model.forgetHistory(Meta(id = "tt8", type = "series", name = "Show"), listOf("tmdb:7")))
        assertEquals(setOf("tt6"), places())
    }

    @Test fun whatCouldntBeKeptIsSaidAndChangesNothing() = runBlocking {
        open(stremio = false)
        left("tt5", "movie", "tt5")
        model.continueWatching = listOf(LibItem("tt5", type = "movie"))
        down = "/sync/"
        assertFalse(model.forgetHistory(film, emptyList()))
        assertEquals(setOf("tt5"), places())
        assertTrue(model.continueWatching.any { it._id == "tt5" })
    }

    @Test fun stremiosOwnHistoryIsClearedAndTheTitleStaysOnTheWatchlist() = runBlocking {
        val state = """{"timeOffset":5,"duration":9,"video_id":"tt5","timesWatched":2,"flaggedWatched":1,"timeWatched":5,"overallTimeWatched":7,"lastWatched":"2026-01-01T00:00:00.000Z","watched":"x","noNotif":false}"""
        for ((id, type) in listOf("tt5" to "movie", "tmdb:5" to "movie", "tt6" to "movie"))
            cloud[id] = json("""{"_id":"$id","type":"$type","name":"$id","removed":false,"temp":false,"_mtime":"2026-01-01T00:00:00.000Z","state":$state}""")
        open(stremio = true)
        assertTrue("reads the library", model.forgetHistory(Meta(id = "tt404", type = "movie", name = "-"), emptyList()))
        assertTrue(model.forgetHistory(film, listOf("tmdb:5")))
        for (id in listOf("tt5", "tmdb:5")) {
            val s = cloud[id]!!["state"]!!.jsonObject
            for (k in listOf("timeOffset", "timesWatched", "flaggedWatched", "timeWatched", "overallTimeWatched")) assertEquals("$id $k", JsonPrimitive(0), s[k])
            for (k in listOf("lastWatched", "video_id")) assertNull(s[k])
            assertEquals("its length and what else is there stay", listOf(JsonPrimitive(9), JsonPrimitive(false)), listOf(s["duration"], s["noNotif"]))
            assertEquals(JsonPrimitive(false), cloud[id]!!["removed"])
        }
        assertEquals("another title isn't touched", JsonPrimitive(2), cloud["tt6"]!!["state"]!!.jsonObject["timesWatched"])
        down = "strem.io"
        assertFalse(model.forgetHistory(Meta(id = "tt6", type = "movie", name = "-"), emptyList()))
    }

    @Test fun aPlaceAnotherDeviceWroteSinceStays() {
        val watched = JsonObject(mapOf("ms" to JsonPrimitive(1)))
        val next = mutableMapOf<String, kotlinx.serialization.json.JsonElement>(
            "cw" to keyedWith(keyedWith(null, "tt5", 10, watched), "tt6", 10, watched),
            "resume" to listOf("tt5" to 10L, "tt5|s1e1" to 10L, "tt5|s1e2" to 30L, "tt55|s1e1" to 10L).fold(JsonObject(emptyMap())) { s, (k, t) -> keyedWith(s, k, t, watched) },
        )
        assertTrue(editCleared(next, listOf("tt5"), 20))
        assertEquals(setOf("tt6"), storeItems(JsonObject(next), "cw").keys)
        assertEquals(setOf("tt5|s1e2", "tt55|s1e1"), storeItems(JsonObject(next), "resume").keys)
        assertFalse("nothing of it left", editCleared(next, listOf("tt5"), 20))
    }
}
