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
import kotlinx.serialization.json.long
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
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A place left without a connection: here at once, over a new start, and sent once there is one. Harbor and Stremio are in memory. */
@OptIn(ExperimentalCoroutinesApi::class)
class PlacesKeptTest {
    private val main = UnconfinedTestDispatcher()
    private val docs = ConcurrentHashMap<String, Pair<Long, JsonObject>>()
    private val library = ConcurrentHashMap<String, JsonObject>()
    @Volatile private var down = false
    /** The next change of the library gets there, but the answer to it doesn't come back. */
    @Volatile private var losesAnswer = false
    private val models = mutableListOf<AppModel>()

    private val prefs = FakePrefs().apply {
        map["harborUserId"] = "acct"
        map["harborToken"] = "t"
        map["vaultKey.acct"] = VaultCrypto.toBase64(ByteArray(32) { (it * 7 + 3).toByte() })
    }
    private val minute = 60_000L

    private fun answer(url: String, body: String): String? {
        fun said() = Parser.parseToJsonElement(body).jsonObject
        return when {
            "/sync/v1/state" in url -> buildJsonObject {
                put("docs", JsonArray(docs.map { (k, v) -> buildJsonObject { put("key", k); put("rev", v.first); put("value", v.second) } }))
            }.toString()
            "/sync/v1/push" in url -> {
                val w = said()["writes"]!!.jsonArray.first().jsonObject
                val key = w["key"]!!.jsonPrimitive.content
                docs[key] = (docs[key]?.first ?: 0L) + 1 to w["value"]!!.jsonObject
                """{"results":[{"ok":true}]}"""
            }
            url.endsWith("/datastoreMeta") -> """{"result":${JsonArray(library.values.map { JsonArray(listOf(it["_id"]!!, JsonPrimitive(isoMs(it["_mtime"]!!.jsonPrimitive.content)))) })}}"""
            url.endsWith("/datastoreGet") -> """{"result":${JsonArray(said()["ids"]!!.jsonArray.mapNotNull { library[it.jsonPrimitive.content] })}}"""
            url.endsWith("/datastorePut") -> {
                said()["changes"]!!.jsonArray.forEach { library[it.jsonObject["_id"]!!.jsonPrimitive.content] = it.jsonObject }
                if (losesAnswer) { losesAnswer = false; throw java.io.IOException("lost") }
                """{"result":{"success":true}}"""
            }
            else -> null
        }
    }

    private val usual = Net.client

    @Before fun begin() {
        Dispatchers.setMain(main)
        docs["account:profiles"] = 1L to Parser.parseToJsonElement("""{"profiles":[{"syncId":"a","name":"A","isPrimary":true}]}""").jsonObject
        Net.client = OkHttpClient.Builder().addInterceptor { chain ->
            if (down) throw java.io.IOException("offline")
            val said = answer(chain.request().url.toString(), Buffer().also { chain.request().body?.writeTo(it) }.readUtf8())
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(if (said == null) 404 else 200).message("")
                .body((said ?: "{}").toResponseBody("application/json".toMediaType())).build()
        }.build()
    }

    @After fun end() {
        Net.client = OkHttpClient.Builder().addInterceptor { throw java.io.IOException("the test is over") }.build()
        runBlocking { withTimeout(10_000) { models.forEach { it.viewModelScope.coroutineContext.job.cancelAndJoin() } } }
        Net.client = usual
        Dispatchers.resetMain()
    }

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(10_000) { while (!what()) delay(10) } }

    /** Harbor as it starts, and the profile gone into. */
    private fun starts(stremio: Boolean, holds: Set<String> = emptySet()): AppModel {
        if (stremio) prefs.map[DeviceOwner.STREMIO] = "key" else prefs.map["noStremio.a"] = true
        val m = AppModel(Application(), FakeHost(prefs = prefs)).also { models += it }
        m.downloadedTitle = { it in holds }
        until { m.profiles.size == 1 && !m.rosterLoading }
        m.enter(m.profiles.single())
        until { m.libraryState != AppModel.LibraryState.Reading }
        return m
    }

    private fun film(id: String = "tt1") = Screen.Play("https://x/a.mp4", "A", "movie", id, "A", null, id)
    private fun episode(n: Int) = Screen.Play("https://x/a.mp4", "A", "series", "tt9", "A", null, "tt9:1:$n")
    private fun item(id: String, at: Long, t: Long) = buildJsonObject {
        put("_id", id); put("name", "A"); put("type", "movie"); put("removed", false); put("temp", false); put("_mtime", isoOf(t))
        put("state", buildJsonObject { put("timeOffset", at); put("duration", 120 * minute); put("video_id", id) })
    }
    private fun number(id: String, field: String) = library[id]!!["state"]!!.jsonObject[field]!!.jsonPrimitive.long
    private val waits get() = prefs.map.keys.filter { it.startsWith("places") }
    private fun sync(m: AppModel) = runBlocking { m.accountSync.now() }

    @Test fun aPlaceForStremioIsKeptOverAStartAndSentLater() {
        val before = starts(stremio = true)
        down = true
        before.saveProgress(film(), 30 * minute, 120 * minute)
        assertTrue("on disk at once", prefs.map.values.any { it is String && "tt1" in it })
        assertEquals("the same start", 30 * minute, before.placeIn(film()))
        val after = starts(stremio = true)
        assertEquals("the next one, still without a connection", 30 * minute, after.placeIn(film()))
        down = false
        sync(after)
        assertEquals(30 * minute, number("tt1", "timeOffset"))
        until { waits.isEmpty() }
        assertEquals(30 * minute, after.placeIn(film()))
        assertTrue(after.accountSync.standing is AccountSync.Standing.Sent)
    }

    @Test fun aNewerPlaceFromAnotherDeviceStands() {
        val before = starts(stremio = true)
        down = true
        before.saveProgress(film(), 30 * minute, 120 * minute)
        library["tt1"] = item("tt1", 70 * minute, System.currentTimeMillis() + 5 * minute)
        val after = starts(stremio = true)
        down = false
        sync(after)
        assertEquals(70 * minute, number("tt1", "timeOffset"))
        assertTrue(waits.isEmpty())
        assertEquals(70 * minute, after.placeIn(film()))
    }

    @Test fun aProfilesOwnPlaceIsKeptOverAStartAndSentLater() {
        val before = starts(stremio = false)
        down = true
        before.saveProgress(film(), 30 * minute, 120 * minute)
        val after = starts(stremio = false)
        assertEquals(30 * minute, after.placeIn(film()))
        assertNull(docs["a:sealed.watching"])
        down = false
        sync(after)
        assertNotNull(docs["a:sealed.watching"])
        assertEquals(30 * minute, after.vault.privatePlaces("a").single().state?.timeOffset)
        assertTrue(waits.isEmpty())
    }

    @Test fun anEpisodeSeenToItsEndIsToldBesideTheNextOnesPlace() {
        val m = starts(stremio = true)
        down = true
        m.saveProgress(episode(1), 58 * minute, 60 * minute)
        Thread.sleep(5)
        m.saveProgress(episode(2), 10 * minute, 60 * minute)
        down = false
        sync(m)
        assertEquals(1L, number("tt9", "timesWatched"))
        assertEquals(10 * minute, number("tt9", "timeOffset"))
        assertEquals("tt9:1:2", library["tt9"]!!["state"]!!.jsonObject["video_id"]!!.jsonPrimitive.content)
    }

    @Test fun aLostAnswerCountsNothingTwice() {
        val m = starts(stremio = true)
        losesAnswer = true
        m.saveProgress(film(), 115 * minute, 120 * minute)
        until { library.containsKey("tt1") && !losesAnswer }
        until { main.scheduler.advanceTimeBy(6_000); waits.isEmpty() }
        assertEquals(1L, number("tt1", "timesWatched"))
    }

    @Test fun takenOffTheRowItDoesNotComeBack() {
        val m = starts(stremio = true)
        down = true
        m.saveProgress(film(), 30 * minute, 120 * minute)
        m.removeFromContinue(LibItem(_id = "tt1", type = "movie"))
        until { waits.isEmpty() }
        down = false
        sync(m)
        // A save that was already on its way may still arrive; the removal comes after it.
        until { library["tt1"]?.get("state")?.jsonObject?.get("timeOffset")?.jsonPrimitive?.content.let { it == null || it == "0" } }
    }

    private fun clears(m: AppModel) = runBlocking { m.forgetHistory(Meta(id = "tt1", type = "movie", name = "A"), emptyList()) }

    @Test fun clearedFromTheHistoryItDoesNotComeBackEither() {
        val m = starts(stremio = true)
        down = true
        m.saveProgress(film(), 30 * minute, 120 * minute)
        assertFalse(clears(m))
        assertEquals("what couldn't be cleared is still known", 30 * minute, m.placeIn(film()))
        down = false
        assertTrue(clears(m))
        sync(m)
        assertNull(library["tt1"])
        assertTrue(waits.isEmpty())
    }

    @Test fun whereAFilmOnThisDeviceWasLeftElsewhereIsKnownWithoutAConnection() {
        library["tt1"] = item("tt1", 20 * minute, System.currentTimeMillis() - minute)
        library["tt2"] = item("tt2", 25 * minute, System.currentTimeMillis() - minute)
        starts(stremio = true, holds = setOf("tt1"))
        down = true
        val after = starts(stremio = true, holds = setOf("tt1"))
        assertEquals(20 * minute, after.placeIn(film()))
        assertEquals(0L, after.placeIn(film("tt2")))
        // A device that holds nothing writes nothing.
        down = false
        starts(stremio = true)
        until { waits.isEmpty() }
    }
}
