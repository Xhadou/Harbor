package app.harbor.tv

import android.app.Application
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Updated from TV 0.11.0: until the account was read once, its saved roster doesn't say who has settings of their own. */
@OptIn(ExperimentalCoroutinesApi::class)
class OldRosterTest {
    /** Word for word what 0.11.0 keeps of the household below. */
    private val saved = """[{"syncId":"m","name":"M","color":"#7dd3fc","isPrimary":true},{"syncId":"s","name":"S","color":"#60a5fa","isPrimary":false,"shareStremioWith":"m"},""" +
        """{"syncId":"own","name":"O","color":"#a78bfa","isPrimary":false,"kid":{"age":8},"lockedTabs":{"discover":true}}]"""
    private val household = parseRoster(doc("""{"profiles":[{"syncId":"m","name":"M","color":"#7dd3fc","isPrimary":true,"settingsLinked":true},
        {"syncId":"s","name":"S","color":"#60a5fa","shareStremioWith":"m"},{"syncId":"own","name":"O","color":"#a78bfa","kid":{"age":8},"lockedTabs":{"discover":true},"settingsLinked":false}]}"""))

    private class Kept : ProfileSettingsStore {
        val docs = mutableMapOf("m" to doc("""{"cropMode":"fit"}"""), "s" to doc("""{"cropMode":"fit"}"""), "own" to doc("""{"cropMode":"fit"}"""))
        var fails = emptySet<String>()
        override fun read(syncId: String): JsonObject? = docs[syncId]
        override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean {
            if (syncId in fails) return false
            docs[syncId] = applied(docs.getValue(syncId), changes)
            return true
        }
        fun all(field: String) = docs.mapValues { (_, d) -> (d[field] as? JsonPrimitive)?.content }
    }

    private val prefs = FakePrefs().apply { map["roster"] = saved }
    private val store = Kept()
    private lateinit var model: AppModel

    @Before fun begin() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        model = AppModel(Application(), FakeHost(prefs = prefs))
        model.profileSettings = store
    }

    @After fun end() {
        runBlocking { model.viewModelScope.coroutineContext.job.cancelAndJoin() }
        Dispatchers.resetMain()
    }

    private fun changed(who: Int, value: String) { model.active = model.profiles[who]; model.setSetting("cropMode" to JsonPrimitive(value)) }

    @Test fun aChangeWaitsForWhoSharesAndGoesToThemOnly() = runBlocking {
        assertTrue(model.profiles.size == 3 && model.profiles.none { it.settingsKnown })
        changed(1, "fill")
        assertEquals(mapOf("m" to "fit", "s" to "fill", "own" to "fit"), store.all("cropMode"))
        // What the profile has by the time it is known is what counts, and the app may have been closed in between.
        store.docs["s"] = doc("""{"cropMode":"stretch"}""")
        val later = ChangesToShare(prefs)
        later.spread(store, model.tvSettings, model.profiles)
        assertEquals("still not known", "fit", store.all("cropMode")["m"])
        model.profiles = household
        model.shareChanges()
        assertEquals(mapOf("m" to "stretch", "s" to "stretch", "own" to "fit"), store.all("cropMode"))
        store.docs["m"] = doc("""{"cropMode":"fit"}""")
        model.shareChanges()
        assertEquals("once", "fit", store.all("cropMode")["m"])
    }

    @Test fun aChangeOfOneOnItsOwnStaysThere() = runBlocking {
        changed(2, "fill")
        model.profiles = household
        model.shareChanges()
        assertEquals(mapOf("m" to "fit", "s" to "fit", "own" to "fill"), store.all("cropMode"))
        assertFalse(prefs.map.containsKey("settingsToShare"))
    }

    @Test fun whatCouldntBeSavedForTheOthersIsTriedAgain() = runBlocking {
        changed(0, "fill")
        model.profiles = household
        store.fails = setOf("s")
        model.shareChanges()
        assertEquals("fit", store.all("cropMode")["s"])
        store.fails = emptySet()
        model.shareChanges()
        assertEquals("fill", store.all("cropMode")["s"])
    }

    @Test fun onceItIsKnownAChangeReachesTheOthersAtOnce() {
        // The copy this version keeps says it of everybody.
        prefs.map["roster"] = encodeRoster(household)
        assertEquals(household, HarborAccount(prefs).cachedRoster())
        model.profiles = HarborAccount(prefs).cachedRoster()
        changed(1, "fill")
        assertEquals(mapOf("m" to "fill", "s" to "fill", "own" to "fit"), store.all("cropMode"))
        assertNull(prefs.map["settingsToShare"])
    }
}
