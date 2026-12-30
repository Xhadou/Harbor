package app.harbor.tv

import android.app.Application
import androidx.compose.runtime.snapshots.Snapshot
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.job
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.net.ServerSocket
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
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
    private val lines = java.util.concurrent.CopyOnWriteArrayList<java.net.Socket>()
    private val asked = LinkedBlockingQueue<String>()
    private val before = PROXY.associateWith { System.getProperty(it) }
    private val settings = Settings(together())
    private val roster = parseRoster(Parser.parseToJsonElement(
        """{"profiles":[{"syncId":"m","name":"M","isPrimary":true},{"syncId":"s","name":"S","shareStremioWith":"m"}]}""",
    ))

    @Before fun begin() {
        Dispatchers.setMain(main)
        System.setProperty(PROXY[0], "127.0.0.1")
        System.setProperty(PROXY[1], silent.localPort.toString())
        thread(isDaemon = true) {
            runCatching { while (true) silent.accept().let { s -> lines += s; thread(isDaemon = true) { runCatching { asked += s.getInputStream().bufferedReader().readLine() } } } }
        }
    }

    private lateinit var model: AppModel

    private val host = FakeHost(prefs = prefs)

    private fun open(stremio: Boolean = true) {
        if (stremio) prefs.map["authKey"] = "key"
        model = AppModel(Application(), host)
        model.profiles = roster
        model.profileSettings = settings
    }

    @After fun end() {
        val job = model.viewModelScope.coroutineContext.job
        job.cancel()
        silent.close()
        // What was still on its way ends before the main thread is taken away.
        val until = System.nanoTime() + 10_000_000_000
        do { lines.forEach { it.close() }; main.scheduler.runCurrent(); Thread.sleep(20) } while (!job.isCompleted && System.nanoTime() < until)
        Thread.sleep(100)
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

    @Test fun aPlaceTheAccountHasNotGotIsCounted() {
        open()
        settings.doc = together("cwPerProfile" to JsonPrimitive(true))
        model.active = roster[1]
        model.accountSync.count()
        assertEquals(AccountSync.Standing.Automatic, model.accountSync.standing)
        model.saveProgress(play("tt1"), hour / 2, hour)
        model.accountSync.count()
        assertEquals(AccountSync.Standing.Waiting(1), model.accountSync.standing)
        // Another account's profiles: none of it is theirs.
        model.profiles = emptyList()
        model.accountSync.count()
        assertEquals(AccountSync.Standing.Automatic, model.accountSync.standing)
    }

    // ---- the way into Settings

    @Test fun lockedTabsHoldSettingsTillThePinIsTyped() {
        open(stremio = false)
        val locks = roster[0].copy(lockedTabs = setOf("discover"))
        model.active = locks
        assertEquals("a lock without a PIN holds nothing", false, model.settingsLocked)
        model.pins.set("m", "1234")
        assertTrue(model.settingsLocked)
        model.unlockSettings()
        assertEquals(false, model.settingsLocked)
        // Typed for one profile, it opens no other's.
        model.pins.set("s", "4321")
        model.active = roster[1].copy(lockedTabs = setOf("discover"))
        assertTrue(model.settingsLocked)
        model.active = roster[0]
        assertEquals("a PIN without locked tabs", false, model.settingsLocked)
    }

    @Test fun whatTheAccountHasAsSeenIsKnownWhereWatchingIsShared() {
        open()
        model.active = roster[1]
        val read = listOf(
            LibItem("tt1", "Seen", "movie", state = LibState(flaggedWatched = 1)), LibItem("tt2", "Begun", "series", state = LibState(timeOffset = 5_000)),
            LibItem("tt3", "Only saved", "movie", state = LibState()),
        )
        AppModel::class.java.getDeclaredMethod("setLibrary", List::class.java).apply { isAccessible = true }.invoke(model, read)
        assertEquals(listOf("tt1", "tt2"), model.accountHistory.map { it._id })
        settings.doc = together("cwPerProfile" to JsonPrimitive(true))
        assertTrue("its watching is its own", model.accountHistory.isEmpty())
    }

    // ---- the place to the second

    private fun elsewhere(id: String, video: String, type: String, at: Long) =
        LibItem(id, "A", type, _mtime = isoOf(System.currentTimeMillis() + 60_000), state = LibState(timeOffset = at, duration = hour, video_id = video), from = "trakt")

    @Test fun ourOwnPlaceComesBeforeATrackersShareOfAGuess() {
        open(stremio = false)
        model.active = roster[0]
        model.saveProgress(play("tt1"), 1_234_567, hour)
        model.continueWatching = listOf(elsewhere("tt1", "tt1", "movie", 2_000_000))
        assertEquals(1_234_567, model.placeIn(play("tt1")))
        assertEquals(1_234_567L, model.libraryItem("movie", "tt1")?.state?.timeOffset)
    }

    @Test fun eachEpisodeHasThePlaceItWasLeftAt() {
        open(stremio = false)
        model.active = roster[0]
        model.saveProgress(play("tt2", "series", "tt2:1:3"), 1_234_567, hour)
        model.continueWatching = listOf(elsewhere("tt2", "tt2:1:4", "series", 600_000))
        assertEquals("left here", 1_234_567, model.placeIn(play("tt2", "series", "tt2:1:3")))
        assertEquals("left there", 600_000, model.placeIn(play("tt2", "series", "tt2:1:4")))
        assertEquals("the show goes on with the later one", "tt2:1:4", model.libraryItem("series", "tt2")?.state?.video_id)
    }

    @Test fun aPlaceSeenToItsEndGivesWay() {
        open(stremio = false)
        model.active = roster[0]
        model.saveProgress(play("tt1"), hour * 95 / 100, hour)
        model.continueWatching = listOf(elsewhere("tt1", "tt1", "movie", 600_000))
        assertEquals(600_000, model.placeIn(play("tt1")))
    }

    @Test fun aTrackersPlaceIsAShareOfTheVideo() {
        open(stremio = false)
        model.active = roster[0]
        // Half of an episode guessed at 44 minutes.
        val half = LibItem("tt2", "A", "series", state = LibState(timeOffset = 1_320_000, duration = 2_640_000, video_id = "tt2:1:4"), from = "trakt")
        model.continueWatching = listOf(half)
        val guess = model.guessedPlace(play("tt2", "series", "tt2:1:4"))
        assertEquals(1_320_000, model.placeIn(play("tt2", "series", "tt2:1:4")))
        assertEquals("half of a whole hour", hour / 2, guess?.moved(1_320_000, hour))
        assertNull("another episode", model.guessedPlace(play("tt2", "series", "tt2:1:5")))
        model.continueWatching = listOf(half.copy(from = "publicmetadb"))
        assertNull("told as a time", model.guessedPlace(play("tt2", "series", "tt2:1:4")))
        model.continueWatching = listOf(half.copy(from = null))
        assertNull("our own is to the second", model.guessedPlace(play("tt2", "series", "tt2:1:4")))
    }

    // ---- Home

    @Test fun animeUnderWayAloneLeavesHomeBare() {
        open(stremio = false)
        model.active = roster[0]
        assertTrue(model.homeBare)
        val anime = LibItem("kitsu:1", "A", "series", state = LibState(timeOffset = 5_000, duration = hour), anime = true)
        model.continueWatching = listOf(anime)
        assertTrue("it stands on the Anime page", model.homeBare)
        settings.doc = together("animeOnlyInAnimeRoom" to JsonPrimitive(false))
        assertEquals(false, model.homeBare)
        settings.doc = together()
        model.continueWatching = listOf(anime, elsewhere("tt1", "tt1", "movie", 5_000))
        assertEquals(false, model.homeBare)
    }

    @Test fun theDevicesHomeScreenShowsOnlyWhatPlays() {
        open(stremio = false)
        model.active = roster[0]
        AppModel::class.java.getDeclaredMethod("setContinueReady", Boolean::class.javaPrimitiveType).apply { isAccessible = true }.invoke(model, true)
        fun waits(id: String, airs: String?) = LibItem(id, "A", "series", upNext = true, airs = airs)
        model.continueWatching = listOf(
            waits("tt1", null), waits("tt2", "2099-01-01T00:00:00.000Z"), waits("tt3", ""), waits("tt4", "2020-01-01T00:00:00.000Z"), elsewhere("tt5", "tt5", "movie", 5_000),
        )
        main.scheduler.runCurrent()
        Snapshot.sendApplyNotifications()
        main.scheduler.advanceTimeBy(2_000)
        main.scheduler.runCurrent()
        assertEquals(listOf("tt1", "tt4", "tt5"), host.published.last().map { it._id })
        assertEquals("the row itself keeps them", 5, model.continueWatching.size)
    }

    // ---- told elsewhere

    private fun signedIn(key: String, value: String) {
        prefs.map["signins.v2"] = buildJsonObject { putJsonObject("m") { putJsonObject(key) { put("t", 1); put("v", value) } } }.toString()
    }

    @Test fun aSlowTrackerDoesNotHoldUpTheProfilesOwnRemoval() {
        signedIn(Tracker.Trakt.key, MacSession.encode(Tracker.Trakt, TrackerSession("a", "r", System.currentTimeMillis() + 30 * 86_400_000L)))
        open()
        settings.doc = together("cwSources" to Parser.parseToJsonElement("""{"trakt":true}""").jsonObject, "cwClearProviderProgress" to JsonPrimitive(true))
        model.active = roster[0]
        val card = elsewhere("tt2", "tt2:1:4", "series", 0).copy(upNext = true)
        model.keptPlaces["m" to "trakt"] = listOf(TrackerPlace(card, Tracker.Trakt, "77"))
        model.removeFromContinue(card)
        main.scheduler.runCurrent()
        assertNotNull("taken off here", prefs.map["continueGone.m"])
        assertTrue("and the tracker is told beside it", asks("api.trakt.tv"))
    }

    @Test fun aMarkMadeByHandIsSentWhateverPlaybackSends() {
        signedIn(PublicMetaDb.KEY, """{"apiKey":"k","validatedAt":1}""")
        open()
        settings.doc = together("publicmetadbScrobbleEnabled" to JsonPrimitive(false))
        model.active = roster[0]
        assertNull("nothing while playing", model.placeKeeper(play("tmdb:movie:5")))
        model.setWatched("movie", "tmdb:movie:5", "A", null, null, null, true)
        assertTrue(asks("publicmetadb.com"))
    }

    /** Whether `host` was asked within a few seconds. */
    private fun asks(host: String): Boolean {
        val until = System.nanoTime() + 4_000_000_000
        while (true) {
            val line = asked.poll(until - System.nanoTime(), TimeUnit.NANOSECONDS) ?: return false
            if (host in line) return true
        }
    }

    // ---- the card's picture

    @Test fun aCardForTheNextEpisodeShowsItsStill() {
        open()
        model.active = roster[0]
        val card = LibItem("tt2", type = "series", still = "s", upNext = true)
        assertEquals("s", model.continuePicture(card))
        assertNull("one not out yet has none", model.continuePicture(card.copy(airs = "2099-01-01T00:00:00.000Z")))
        assertNull(model.continuePicture(card.copy(upNext = false)))
    }

    private companion object { val PROXY = listOf("https.proxyHost", "https.proxyPort") }
}
