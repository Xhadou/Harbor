package app.harbor.core.base

import app.harbor.core.Fixtures
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executor

/** The Mac's WordsTests, and how the phone changes language. */
class WordsTest {
    private val strings = File("../../macos/Harbor/Strings")
    private val opened = mutableListOf<String>()
    private val waiting = ArrayDeque<Runnable>()
    private val real: FileSource = { name -> opened += name; File(strings, name).inputStream() }

    private fun finish() {
        while (waiting.isNotEmpty()) waiting.removeFirst().run()
    }

    private fun start() {
        Words.loader = Executor { waiting.add(it) }
        Words.source = real
        finish()
        opened.clear()
    }

    @After fun reset() = Words.reset()

    @Test fun everyLanguageAnswersLikeTheCurrentApp() {
        val fx = Fixtures.json("words").jsonObject
        fun table(code: String) = fx.getValue("tables").jsonObject.getValue(code).jsonObject.mapValues { it.value.jsonPrimitive.content }
        val english = table("en")
        val words = Words.languages.associate { it.code to Words.Table(it.code, table(it.code), english) }
        val cases = fx.getValue("cases").jsonArray
        assertTrue(cases.size > 1000)
        val wrong = cases.mapNotNull { case ->
            val (code, key, given, want) = case.jsonArray
            val vars: Map<String, Any> = given.jsonObject.mapValues { (_, v) ->
                val p = v.jsonPrimitive
                if (p.isString) return@mapValues p.content
                val d = p.doubleOrNull!!
                if (d % 1.0 == 0.0) d.toInt() else d
            }
            val got = words.getValue(code.jsonPrimitive.content).text(key.jsonPrimitive.content, vars)
            if (got == want.jsonPrimitive.content) null else "$code $key: $got != $want"
        }
        assertEquals(emptyList<String>(), wrong.take(5))
    }

    @Test fun codesAreReadLeniently() {
        assertEquals("pt", Words.normalize("pt-BR"))
        assertEquals("zh", Words.normalize(" ZH_hans "))
        assertEquals("en", Words.normalize("xx"))
        assertEquals("en", Words.normalize(null))
        assertEquals(16, Words.languages.size)
    }

    @Test fun aMissingWordFallsBackToEnglishThenItsKey() {
        val w = Words.Table("de", mapOf("Play" to "Abspielen"), mapOf("common.back" to "Back"))
        assertEquals("Abspielen", w.text("Play"))
        assertEquals("Back", w.text("common.back"))
        assertEquals("Season 2", w.text("Season {n}", mapOf("n" to 2)))
    }

    @Test fun pluralsOfArabicPolishAndRussian() {
        fun forms(language: String) = listOf(1, 2, 5, 11, 12, 21, 22, 101).map { Words.pluralForm(language, it.toDouble()) }
        assertEquals(listOf("one", "few", "few", "many", "many", "many", "many", "many"), forms("ar"))
        assertEquals(listOf("one", "few", "many", "many", "many", "many", "few", "many"), forms("pl"))
        assertEquals(listOf("one", "few", "many", "many", "many", "one", "few", "one"), forms("ru"))
    }

    @Test fun trFillsInAndTrCountPicksTheForm() {
        Words.loader = Executor { waiting.add(it) }
        Words.source = { name ->
            val text = if (name == "en.json") "{}" else """{"{n} films#few":"{n} filmy","{n} films":"{n} filmów","{done} of {all}#few":"{done}/{all} few"}"""
            text.byteInputStream()
        }
        Words.language = "pl"
        finish()
        assertEquals("2 filmy", tr("{n} films", "n" to 2))
        assertEquals("2 filmy", trCount("{n} films", 2))
        assertEquals("5 filmów", trCount("{n} films", 5))
        assertEquals("3/9 few", trCount("{done} of {all}", 3, "all" to 9))
        assertEquals("Play", trKey("Play"))
    }

    @Test fun onlyTheChosenLanguageIsReadBesideEnglish() {
        start()
        Words.language = "de-DE"
        finish()
        assertEquals("de", Words.language)
        assertEquals(listOf("de.json", "en.json"), opened.sorted())
        assertEquals("de", Words.shown.value.language)
    }

    @Test fun thePreviousLanguageStaysUntilTheNextIsReady() {
        start()
        Words.language = "de"
        finish()
        val german = tr("Play")
        assertTrue(german != "Play")

        Words.language = "ar"
        assertEquals("ar", Words.language)
        assertEquals(german, tr("Play"))
        assertFalse(Words.rightToLeft)

        finish()
        assertTrue(tr("Play") != german)
        assertTrue(Words.rightToLeft)
    }

    @Test fun aLanguageLeftBehindNeverArrives() {
        start()
        Words.language = "de"
        Words.language = "fr"
        finish()
        assertEquals("fr", Words.shown.value.language)
        assertEquals(listOf("en.json", "fr.json"), opened.sorted())
    }

    @Test fun theFirstTableIsReadBeforeTheNextLine() {
        Words.loader = Executor { waiting.add(it) }
        Words.language = "de"
        assertTrue(opened.isEmpty())
        Words.source = real
        assertEquals("de", Words.shown.value.language)
        assertTrue(tr("Play") != "Play")
        assertTrue(waiting.isEmpty())
        assertEquals(listOf("de.json", "en.json"), opened.sorted())
    }

    @Test fun aFirstLanguageWithoutItsFileIsEnglishThenKeys() {
        Words.language = "de"
        Words.source = { name -> if (name == "en.json") real(name) else throw FileNotFoundException(name) }
        assertEquals("Choose file", tr("artwork.choose"))
        assertEquals("No such key", tr("No such key"))
    }

    @Test fun aMissingTableLeavesEnglish() {
        start()
        Words.source = { name -> if (name == "en.json") real(name) else throw FileNotFoundException(name) }
        Words.language = "de"
        finish()
        assertEquals("Play", tr("Play"))
    }

    @Test fun aLaterLanguageIsReadOffTheCallersThread() {
        val readers = ConcurrentHashMap<String, Thread>()
        Words.source = { name -> readers[name] = Thread.currentThread(); real(name) }
        Words.language = "de"
        val limit = System.currentTimeMillis() + 5_000
        while (Words.shown.value.language != "de" && System.currentTimeMillis() < limit) Thread.sleep(5)
        assertEquals("de", Words.shown.value.language)
        assertTrue(readers.getValue("de.json") != Thread.currentThread())
    }

    @Test fun aFailureThatIsNotTheFilesIsNotSwallowed() {
        assertThrows(OutOfMemoryError::class.java) { Words.Table.read("de") { throw OutOfMemoryError() } }
    }

}
