package app.harbor.tv

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private fun profile(id: String, primary: Boolean = false, linked: Boolean = true) =
    TvProfile(id, id, null, "#000", isPrimary = primary, shareWith = null, settingsLinked = linked)

/** Where each setting goes; the Mac's SettingsStorageTests. */
class SettingsWriterTest {
    private val service = FakeService()
    private val prefs = FakePrefs()
    private val vault = openVault(service, prefs)
    private val device = DeviceSettings(prefs)
    private val store = VaultProfileSettings(vault, { "main" })
    private val writer = SettingsWriter(vault, { store }, device)
    private val list = listOf(profile("main", primary = true), profile("other"), profile("alone", linked = false))

    private fun start(vararg docs: Pair<String, String>) = runBlocking {
        docs.forEach { (id, json) -> service.docs["$id:settings"] = 1L to doc(json) }
        vault.ingest(service.state())
    }
    private fun kept(id: String) = service.docs["$id:settings"]!!.second as JsonObject

    @Test fun eachFieldGoesWhereTheMacKeepsIt() = runBlocking {
        start("main" to """{"theme":"sea","later":[1]}""", "other" to """{"theme":"sea"}""", "alone" to """{"theme":"sea"}""")
        assertTrue(writer.write(mapOf(
            "subFontSize" to JsonPrimitive(40), "pipOnLeave" to JsonPrimitive(false), "rdKey" to JsonPrimitive("made-up-key"),
            "homeRows" to JsonPrimitive("no"), "traktAccessToken" to JsonPrimitive("no"),
        ), "other", list))
        assertEquals(doc("""{"theme":"sea","subFontSize":40}"""), kept("other"))
        assertEquals("the others on the shared settings get it, and keep what isn't known", doc("""{"theme":"sea","later":[1],"subFontSize":40}"""), kept("main"))
        assertEquals("one on its own doesn't", doc("""{"theme":"sea"}"""), kept("alone"))
        assertEquals(doc("""{"pipOnLeave":false}"""), device.document())
        assertEquals("made-up-key", vault.sealedSetting("other", "rdKey"))
        assertNull(vault.sealedSetting("main", "rdKey"))
        assertFalse("no key lies open anywhere", service.docs.values.any { it.second.toString().contains("made-up-key") })
    }

    @Test fun whatCantBeSavedForItsOwnProfileStaysOffTheOthers() = runBlocking {
        val tried = ArrayList<String>()
        val failing = object : ProfileSettingsStore {
            override fun read(syncId: String): JsonObject? = null
            override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean { tried += syncId; return false }
        }
        assertFalse(SettingsWriter(vault, { failing }, device).write(mapOf("subFontSize" to JsonPrimitive(40)), "other", list))
        assertEquals(listOf("other", "other"), tried)
    }

    @Test fun theStreamingServicesGoToTheirOwnSection() = runBlocking {
        start("main" to """{"theme":"sea"}""", "other" to """{"theme":"sea"}""", "alone" to """{"theme":"sea"}""")
        service.docs["main:services"] = 1L to doc("""{"netflix":true,"later":{"x":[1]}}""")
        assertTrue(writer.write(mapOf("streaming" to doc("""{"netflix":false,"tubi":true}""")), "other", list))
        assertEquals(doc("""{"netflix":false,"tubi":true}"""), service.docs["other:services"]?.second)
        assertEquals("the others on the shared settings too", doc("""{"netflix":false,"later":{"x":[1]},"tubi":true}"""), service.docs["main:services"]?.second)
        assertNull(service.docs["alone:services"])
        vault.ingest(service.state())
        assertEquals("they are read as the settings' own field", service.docs["other:services"]?.second, vault.withServices("other", "main", kept("other"))["streaming"])
        assertEquals("the primary's until it has its own", service.docs["main:services"]?.second, vault.withServices("alone", "main", kept("alone"))["streaming"])
        assertEquals("the settings themselves stay as they were", doc("""{"theme":"sea"}"""), kept("other"))
    }

    @Test fun oneOnItsOwnKeepsItsOwnDeviceSettings() = runBlocking {
        start("main" to """{"subFontSize":32}""", "other" to """{"subFontSize":32}""", "alone" to """{"subFontSize":60}""")
        assertTrue(writer.write(mapOf("pipOnLeave" to JsonPrimitive(false)), "other", list))
        // Without a document yet it uses the shared one; its first change is its own.
        assertEquals(doc("""{"pipOnLeave":false}"""), device.document(deviceSettingsOwner(list, "alone")))
        assertTrue(writer.write(mapOf("localPlaybackMode" to JsonPrimitive("local")), "alone", list))
        assertEquals(doc("""{"pipOnLeave":false,"localPlaybackMode":"local"}"""), device.document("alone"))
        assertEquals(doc("""{"pipOnLeave":false}"""), device.document())
        // Joining the shared settings takes them over; leaving starts from them again.
        assertTrue(writer.link("alone", true, list.map { if (it.syncId == "alone") it.copy(settingsLinked = true) else it }))
        assertEquals("32", kept("alone")["subFontSize"].toString())
        assertTrue(writer.link("alone", false, list))
        assertEquals(doc("""{"pipOnLeave":false}"""), device.document("alone"))
        device.forget("alone")
        assertFalse(prefs.map.containsKey("settings.thisDevice.alone"))
    }

    @Test fun aCopyIsAllOfItAndNothingElse() = runBlocking {
        start("main" to """{"subFontSize":32,"theme":"sea"}""", "alone" to """{"subFontSize":60,"autoSkipIntro":true}""")
        assertTrue(writer.copy("main", "alone", list))
        assertEquals(kept("main"), kept("alone"))
    }

    @Test fun aKeyIsTheProfilesOwnOnceItGaveOne() = runBlocking {
        val trackers = Trackers(FakePrefs(), "test", { "main" })
        val keys = ProfileKeys(vault, { trackers }, { list })
        assertTrue(keys.save("main", "tmdbKey", " household "))
        assertEquals("household", keys.inUse("other", "tmdbKey"))
        assertEquals("household", keys.inUse(null, "tmdbKey"))
        assertFalse(keys.state("other", "tmdbKey").own)
        assertTrue(keys.save("other", "tmdbKey", "mine"))
        assertEquals("mine", keys.inUse("other", "tmdbKey"))
        assertTrue(keys.state("other", "tmdbKey").run { own && primaryHas })
        keys.useOwn("other", "tmdbKey", false)
        assertEquals("household", keys.inUse("other", "tmdbKey"))
        keys.useOwn("other", "tmdbKey", true)
        assertTrue(keys.save("other", "tmdbKey", " "))
        assertNull("blank takes it out; it still uses its own", keys.inUse("other", "tmdbKey"))
        assertFalse(keys.state("main", "tmdbKey").toString().contains("household"))
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test fun aSliderIsOneWrite() = runTest {
        val saved = ArrayList<Pair<String, Map<String, JsonElement?>>>()
        val desk = SettingsDesk(this) { p, c -> saved += p to c }
        for (n in 20..40) desk.change("a", mapOf("subFontSize" to JsonPrimitive(n)))
        assertEquals("shown at once", "40", desk.over("a", doc("{}"))["subFontSize"].toString())
        assertNull(desk.over("b", doc("{}"))["subFontSize"])
        assertTrue(saved.isEmpty())
        advanceTimeBy(500)
        assertEquals(listOf("a" to mapOf("subFontSize" to JsonPrimitive(40))), saved)
        // Another profile's change doesn't wait for, or join, the first one's.
        desk.change("a", mapOf("subBold" to JsonPrimitive(true)))
        desk.change("b", mapOf("subBold" to JsonPrimitive(false)))
        desk.flush()
        assertEquals(listOf("a", "a", "b"), saved.map { it.first })
    }
}

/** Every setting the phone shows: the Mac's field, its default and its kind. */
class PhoneSettingsTest {
    private var stored: JsonObject? = null
    private var here = JsonObject(emptyMap())
    private val settings = PhoneSettings({ stored }, { here }) { changes ->
        val device = changes.filterKeys { SettingScope.of(it) == SettingScope.Device }
        here = applied(here, device)
        stored = applied(stored ?: doc("{}"), changes - device.keys)
    }

    private fun all(): List<PhoneSettings.Setting<*>> = PhoneSettings::class.java.methods
        .filter { it.name.startsWith("get") && it.parameterCount == 0 && PhoneSettings.Setting::class.java.isAssignableFrom(it.returnType) }
        .map { it.invoke(settings) as PhoneSettings.Setting<*> } + settings.scores

    @Test fun everyOneIsAFieldTheMacKnowsWithADefaultOfItsKind() {
        val found = all()
        assertTrue("${found.size}", found.size > 110)
        assertEquals("each once", found.size, found.map { it.key }.toSet().size)
        for (s in found) {
            val usual = MacDefaults.settings[s.key] ?: PhoneSettings.deviceDefaults[s.key]
            assertTrue("${s.key} has no default on the Mac", usual != null)
            when (s) {
                is PhoneSettings.Flag, is PhoneSettings.Score -> assertTrue(s.key, usual.toString() in setOf("true", "false"))
                is PhoneSettings.Choice -> assertTrue("${s.key}: ${s.value}", s.value in s.options)
                is PhoneSettings.Pick -> assertTrue("${s.key}: ${s.value}", s.value in s.options)
                is PhoneSettings.Order -> assertTrue(s.key, usual.toString().startsWith("["))
                is PhoneSettings.Point -> assertEquals(s.key, JsonNull, usual)
                is PhoneSettings.Slide -> assertTrue(s.key, usual.toString().toDoubleOrNull() != null)
                else -> Unit
            }
        }
    }

    @Test fun whatIsWrittenIsWhatTheMacWrites() {
        settings.resumePlayback.set(false)
        settings.subSecondaryScale.set(0.7000000000000001)
        settings.subFontSize.set(41.6)
        settings.nonAnimeWatchedThreshold.set(85)
        settings.animeWatchedThreshold.set(null)
        settings.pipOnLeave.set(false)
        settings.blockedWords = "commentary,  descriptive, , commentary"
        assertEquals(doc("""{"resumePlayback":false,"subSecondaryScale":0.7,"subFontSize":42,"nonAnimeWatchedThreshold":85,"animeWatchedThreshold":null,"trackBlockWords":["commentary","descriptive"]}"""), stored)
        assertEquals(doc("""{"pipOnLeave":false}"""), here)
        assertEquals(85, settings.nonAnimeWatchedThreshold.value)
        assertNull(settings.animeWatchedThreshold.value)
    }

    @Test fun onesThatNeedMoreThanTheirField() {
        settings.episodeOrderProvider.set("tmdb")
        settings.libraryPerProfile.set(false)
        settings.subAssOverride.set("scale")
        assertEquals(doc("""{"episodeOrderProvider":"tmdb","tvdbOrderPanel":false,"libraryPerProfile":false,"_libraryPerProfileV1":true,"subAssOverride":"scale","subAssNormalizeSize":false}"""), stored)
        assertFalse(settings.libraryPerProfile.value)
        // Off from an older default doesn't count.
        stored = doc("""{"libraryPerProfile":false,"subAssOverride":"strip"}""")
        assertTrue(settings.libraryPerProfile.value)
        assertEquals("force", settings.subAssOverride.value)
        stored = doc("""{"subAssOverride":"no","subAssNormalizeSize":true}""")
        assertEquals("scale", settings.subAssOverride.value)
    }

    @Test fun aSwitchInsideAnObjectLeavesTheRest() {
        stored = doc("""{"subProvidersEnabled":{"wyzie":false,"new":1},"simklGranularFilters":{"shows":{"watching":false,"x":1},"y":2}}""")
        assertTrue(settings.subtitleSource("addons").value)
        settings.subtitleSource("wyzie").set(true)
        settings.simklRail("shows", "plantowatch").set(false)
        assertEquals(doc("""{"subProvidersEnabled":{"wyzie":true,"new":1},"simklGranularFilters":{"shows":{"watching":false,"x":1,"plantowatch":false},"y":2}}"""), stored)
        assertTrue(settings.simklRail("movies", "plantowatch").value)
        settings.cwPerProfile.set(true)
        assertTrue(settings.continueSourceLocked("trakt") && !settings.continueSourceLocked("local"))
    }

    @Test fun aScoreTurnedOnWhileAllWereHiddenComesAlone() {
        stored = doc("""{"showDetailRatings":false}""")
        assertTrue(settings.scores.none { it.value })
        settings.scores.first { it.key == "showRtDetail" }.set(true)
        assertEquals(listOf("showRtDetail"), settings.scores.filter { it.value }.map { it.key })
    }

    @Test fun aRegionsLanguagesGoFirst() {
        stored = doc("""{"preferredSubLangs":["English","German"]}""")
        settings.use(Region.languages("DE")!!)
        assertEquals(listOf("German", "English"), settings.preferredSubLangs.value)
        assertEquals("de-DE", settings.tmdbLanguage.value)
        assertEquals("de", settings.uiLanguage.value)
        assertNull(Region.languages("US"))
    }

    @Test fun theSubtitleLookGoesBackWhole() {
        settings.subFontSize.set(80.0)
        settings.subBold.set(!settings.subBold.value)
        settings.resetSubtitleLook()
        assertEquals(PhoneSettings.LOOK.associateWith { MacDefaults.settings[it] }.filterValues { it != null }, stored!!.toMap())
    }
}
