package app.harbor.phone

import app.harbor.core.library.LocalStore
import app.harbor.phone.pages.settings.RecentChanges
import app.harbor.phone.pages.settings.keepChanges
import app.harbor.phone.pages.settings.Control
import app.harbor.phone.pages.settings.Row
import app.harbor.phone.pages.settings.SettingsCatalog
import app.harbor.phone.pages.settings.SettingsFacts
import app.harbor.phone.pages.settings.SettingsNav
import app.harbor.phone.pages.settings.Stop
import app.harbor.tv.PhoneSettings
import app.harbor.tv.Tracker
import app.harbor.tv.keyFields
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Every row of Settings, turned once: it writes the Mac's field, in the Mac's kind, and nothing else. */
class SettingsRowsTest {
    private var document = JsonObject(emptyMap())
    private var written = emptyMap<String, JsonElement?>()
    private val settings = PhoneSettings({ document }, { JsonObject(emptyMap()) }) { changes ->
        written = written + changes
        document = JsonObject(document + changes.mapValues { it.value ?: JsonNull })
    }
    private val facts = object : SettingsFacts {
        override val sharesStremio = true
        override fun connected(t: Tracker) = true
        override val publicMetaConnected = true
    }
    private val catalog = SettingsCatalog(settings, facts)
    private val rows get() = catalog.pages.flatMap { p -> p.sections.flatMap { it.rows } }

    /** The fields that go along with a row's own. */
    private val along = setOf("_macDetailTopV1", "_macPosterEffectV1", "_macShowQualityInfoV1", "_libraryPerProfileV1", "showDetailRatings", "tvdbOrderPanel", "subAssNormalizeSize")

    private fun fresh() { document = JsonObject(emptyMap()); written = emptyMap() }

    private fun kind(v: JsonElement?): String = when {
        v == null || v is JsonNull -> "null"
        v is JsonArray -> "list"
        v is JsonObject -> "object"
        (v as JsonPrimitive).isString -> "text"
        v.content == "true" || v.content == "false" -> "switch"
        else -> "number"
    }

    /** Does to a row what a finger would, choosing something it isn't at; false where nothing is chosen there. */
    private fun turn(row: Row): Boolean {
        when (val c = row.control) {
            is Control.Toggle -> c.set(!c.get())
            is Control.Menu -> c.set(c.options().first { it.value != c.get() }.value)
            is Control.Check -> {
                if (c.on()) return false
                c.select()
                assertTrue(row.id, c.on())
            }
            is Control.Slide -> c.set(if (c.get() == c.range.start) c.range.endInclusive else c.range.start)
            is Control.Colour -> c.set("#123456")
            is Control.Typed -> c.set("commentary, forced")
            is Control.Pick -> c.set(c.options().first { it.value != c.get() }.value)
            is Control.Order -> c.set(listOf("French", "German"))
            is Control.Action -> c.go()
            is Control.Lead, Control.Key, Control.Adult, Control.Place -> return false
        }
        return true
    }

    /** The player writes a subtitle's look the same way, with Settings never opened. */
    @Test fun aChangeIsRememberedBeforeSettingsWasEverOpened() {
        val values = HashMap<String, String>()
        val store = object : LocalStore {
            override fun string(key: String) = values[key]
            override fun set(value: String, key: String) { values[key] = value }
            override fun remove(key: String) { values.remove(key) }
        }
        var who: String? = "me"
        keepChanges(settings, store, { who }) { catalog }
        val row = rows.first { it.control is Control.Toggle }
        turn(row)
        assertEquals(listOf(row.id), RecentChanges(store, "me").ids)
        who = null
        turn(row)
        assertEquals(1, values.size)
    }

    @Test fun everyRowWritesTheMacsFieldInTheMacsKind() {
        var turned = 0
        for (row in rows) {
            fresh()
            if (!turn(row)) continue
            turned++
            assertTrue("${row.id} wrote nothing", written.isNotEmpty())
            val own = row.id.substringBefore('=').substringBefore('.')
            if (row.control !is Control.Action) assertTrue("${row.id} wrote ${written.keys}", own in written && written.keys.all { it == own || it in along })
            val wrote = written
            fresh()
            for ((key, value) in wrote) {
                // The Mac has no usual value for the streaming catalogs: absent is all of them.
                if (key.startsWith("_") || key == "streaming") continue
                val usual = settings.raw(key)
                assertNotNull("${row.id}: the Mac has no $key", usual)
                if (kind(usual) != "null" && kind(value) != "null") assertEquals("${row.id}: $key", kind(usual), kind(value))
            }
        }
        assertTrue("$turned rows", turned > 120)
    }

    private fun written(id: String, turn: (Control) -> Unit): String {
        fresh()
        turn(catalog.row(id)!!.control)
        return JsonObject(written.mapValues { it.value ?: JsonNull }).toString()
    }

    @Test fun oneOfEachKindWritesWhatTheMacWrites() {
        assertEquals("""{"autoSkipIntro":true}""", written("autoSkipIntro") { (it as Control.Toggle).set(true) })
        assertEquals("""{"instantPlay":false}""", written("instantPlay") { c -> c as Control.Menu; c.set(c.options()[1].value) })
        assertEquals("""{"stillWatchingAfter":4}""", written("stillWatchingAfter") { c -> c as Control.Menu; c.set(c.options()[2].value) })
        assertEquals("""{"nonAnimeWatchedThreshold":null}""", written("nonAnimeWatchedThreshold") { c -> c as Control.Menu; c.set(c.options()[0].value) })
        assertEquals("""{"streamSort":"harbor"}""", run { document = JsonObject(mapOf("streamSort" to JsonPrimitive("addon"))); written = emptyMap(); (catalog.row("streamSort=harbor")!!.control as Control.Check).select(); JsonObject(written.mapValues { it.value ?: JsonNull }).toString() })
        assertEquals("""{"subBold":false}""", written("subBold") { (it as Control.Toggle).set(false) })
        assertEquals("""{"subFontSize":40}""", written("subFontSize") { (it as Control.Slide).set(40.0) })
        assertEquals("""{"subBoxOpacity":0.55}""", written("subBoxOpacity") { (it as Control.Slide).set(0.55) })
        assertEquals("""{"subFontColor":"#ffb000"}""", written("subFontColor") { (it as Control.Colour).set("#ffb000") })
        assertEquals("""{"preferredSubLangs":["French"]}""", written("preferredSubLangs") { (it as Control.Order).set(listOf("French")) })
        assertEquals("""{"secondarySubLang":"French"}""", written("secondarySubLang") { (it as Control.Pick).set("French") })
    }

    @Test fun aSwitchInsideAnObjectKeepsTheOthers() {
        document = JsonObject(mapOf("subProvidersEnabled" to JsonObject(mapOf("later" to JsonPrimitive(true)))))
        (catalog.row("subProvidersEnabled.wyzie")!!.control as Control.Toggle).set(true)
        assertEquals("""{"later":true,"wyzie":true}""", written["subProvidersEnabled"].toString())
    }

    @Test fun keysAreTheOnesThatTravelAndLeadsGoSomewhere() {
        for (row in rows) {
            if (row.control == Control.Key) {
                assertTrue(row.id, row.id in keyFields)
                assertNotNull(row.id, SettingsCatalog.keyRow(row.id))
            }
            val to = (row.control as? Control.Lead)?.to
            if (to is Stop.Page) assertNotNull(row.id, catalog.page(to.id))
        }
        for (id in listOf("profiles", "harbor", "stremio", "addons", "sources", "metadata", "trackers", "playback", "subtitles", "languages", "home", "titles", "storage", "usage", "advanced", "about"))
            assertNotNull(id, catalog.page(id))
        val ids = rows.map { it.id }.filterNot { it.startsWith("#") }
        assertEquals(ids.size, ids.toSet().size)
    }

    @Test fun searchLeadsToTheRowsPage() {
        val hits = catalog.search(catalog.hits(), "skip intro")
        assertTrue(hits.any { it.row.id == "autoSkipIntro" && it.page.id == "playback" })
        assertTrue(catalog.hits(setOf("addons")).none { it.page.id == "addons" })
        for (words in listOf("data usage", "mobile data", "bandwidth", "wi-fi")) assertTrue(words, catalog.search(catalog.hits(), words).any { it.page.id == "usage" })
        for (words in listOf("storage", "cache", "disk space", "delete watched")) assertTrue(words, catalog.search(catalog.hits(), words).any { it.page.id == "storage" })
    }

    /** One page slides out while the next slides in, and two that are kept under one name can't both be there. */
    @Test fun `a page that was left closes nothing else when its work is done`() {
        val nav = SettingsNav()
        val page = Stop.Own { }
        nav.push(page)
        nav.back()
        val next = Stop.Own { }
        nav.push(next)
        nav.back(page)
        assertEquals(listOf<Stop>(next), nav.path)
        nav.back(next)
        assertEquals(emptyList<Stop>(), nav.path)
    }

    @Test fun `no two pages are kept under one name`() {
        val stops = listOf(
            Stop.Own {}, Stop.Own {}, Stop.Profile("a"), Stop.Profile("b"), Stop.Page("a"), Stop.Page("b"), Stop.Pick("a"), Stop.Pick("b"),
            Stop.Order("a"), Stop.Key("a"), Stop.Key("b"), Stop.Guide("a"), Stop.Licence("a"), Stop.Licence("b"), Stop.HomeLanguages, Stop.Adult, Stop.Credits,
        )
        assertEquals(stops.size, stops.map { it.key }.toSet().size)
        for (s in stops) assertEquals(s.key, s.key)
        assertEquals(Stop.Profile("a").key, Stop.Profile("a").key)
    }
}
