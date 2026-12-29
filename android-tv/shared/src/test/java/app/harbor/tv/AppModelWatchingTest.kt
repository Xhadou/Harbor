package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.net.ServerSocket
import java.util.concurrent.LinkedBlockingQueue
import kotlin.concurrent.thread

/**
 * Whose place counts, and what is told to whom, by the settings as they are at that moment. Every
 * address the model asks for ends at a server here that notes it and never answers.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class AppModelWatchingTest {
    private class Settings(var doc: JsonObject) : ProfileSettingsStore {
        override fun read(syncId: String): JsonObject = doc
        override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean = true
    }

    private val main = StandardTestDispatcher()
    private val prefs = FakePrefs()
    private val silent = ServerSocket(0)
    private val asked = LinkedBlockingQueue<String>()
    private val before = PROXY.associateWith { System.getProperty(it) }
    private val settings = Settings(together())
    private val roster = parseRoster(Parser.parseToJsonElement(
        """{"profiles":[{"syncId":"m","name":"M","isPrimary":true},{"syncId":"s","name":"S","shareWith":"m"}]}""",
    ))

    @Before fun begin() {
        Dispatchers.setMain(main)
        System.setProperty(PROXY[0], "127.0.0.1")
        System.setProperty(PROXY[1], silent.localPort.toString())
        thread(isDaemon = true) {
            runCatching { while (true) silent.accept().let { s -> thread(isDaemon = true) { runCatching { asked += s.getInputStream().bufferedReader().readLine() } } } }
        }
    }

    private lateinit var model: AppModel

    private fun open(stremio: Boolean = true) {
        if (stremio) prefs.map["authKey"] = "key"
        model = AppModel(Application(), FakeHost(prefs = prefs))
        model.profiles = roster
        model.profileSettings = settings
    }

    @After fun end() {
        model.viewModelScope.cancel()
        silent.close()
        // What was still on its way ends before the main thread is taken away.
        Thread.sleep(200)
        Dispatchers.resetMain()
        before.forEach { (k, v) -> if (v == null) System.clearProperty(k) else System.setProperty(k, v) }
    }

    /** One library for both, and nothing kept apart. */
    private fun together(vararg more: Pair<String, JsonElement>) =
        JsonObject(mapOf("_libraryPerProfileV1" to JsonPrimitive(true), "libraryPerProfile" to JsonPrimitive(false)) + more)

    private fun play(id: String, type: String = "movie", video: String = id) = Screen.Play("https://x/a.mp4", "A", type, id, "A", null, video)
    private val hour = 3_600_000L

    // ---- whose place it is

    @Test fun keepingApartCountsFromTheMomentItIsSet() {
        open()
        model.enter(roster[1])
        model.saveProgress(play("tt1"), hour / 2, hour)
        assertTrue("in the shared library", model.continueWatching.isEmpty())
        // Another device set it, or a change here didn't save.
        settings.doc = together("cwPerProfile" to JsonPrimitive(true))
        model.saveProgress(play("tt1"), hour / 2, hour)
        assertEquals("the profile's own", listOf("tt1"), model.continueWatching.map { it._id })
    }

    @Test fun theProfileBeforeSaysNothingAboutThisOne() {
        open()
        settings.doc = JsonObject(emptyMap())
        model.enter(roster[0])
        // Shares the login and keeps to itself; its Home isn't loaded yet.
        model.enter(roster[1])
        model.saveProgress(play("tt1"), hour / 2, hour)
        assertEquals(listOf("tt1"), model.continueWatching.map { it._id })
    }

    private companion object { val PROXY = listOf("https.proxyHost", "https.proxyPort") }
}
