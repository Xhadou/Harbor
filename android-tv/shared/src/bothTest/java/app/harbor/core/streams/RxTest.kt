package app.harbor.core.streams

import app.harbor.core.Fixtures
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RxTest {
    private fun found(pattern: String, flags: String, text: String): List<String> = Rx(pattern, flags).allMatches(text).map { it[0]!! }

    // Where both engines differ from JavaScript, in ways no rule leans on:
    /** One character of these can be half an emoji there. Held against every text without one. */
    private val halves = setOf("/./", "/../", "/./s", "/./m", "/[^a]/", "/\\ud83d/", "/[\\ud83d\\ude00]/")
    /** What a group remembers of an earlier round of its repeat. Where they match is still compared. */
    private val forgetful = setOf("/(a*)*b/", "/(a*)+/", "/(?:(a)|b)+/", "/(?:(a)|(b))+/")
    /** The Greek final sigma is another case of sigma there. Held against every text without one. */
    private val sigmas = setOf("/\\u03c3/i", "/\\u03a3+/i")

    @Test fun everyPatternMatchesAsTheEngineDoes() {
        val g = Fixtures.json("streams-regex")
        val texts = g["texts"].texts()
        val d = Differences()
        for (rx in g["rxs"].list()) {
            val re = Rx(rx["p"].string!!, rx["f"].string!!)
            val name = "/${rx["p"].string}/${rx["f"].string}"
            for ((t, want) in rx["r"].list().withIndex()) {
                if (name in halves && texts[t].any(Char::isSurrogate) || name in sigmas && 'ς' in texts[t] || Golden.unknown(texts[t])) continue
                val all = re.allMatches(Hay(texts[t]))
                val got = if (all.isEmpty()) "0" else {
                    (0 until all[0].groups).joinToString(";") { "${all[0].startOf(it)},${all[0].endOf(it)}" } + "|" +
                        all.joinToString(" ") { "${it.start}-${it.end}" }
                }
                fun seen(s: String) = if (name in forgetful) s.substringAfter('|') else s
                d.check("$name on \"${texts[t]}\"", seen(got), seen(want.string ?: "0"))
            }
        }
        assertTrue(d.checked > 5000)
        d.none()
    }

    @Test fun groupsAndLookarounds() {
        val m = Rx("""\b(\d{3,4})p\b""", "i").firstMatch("Movie 1080p x264")!!
        assertEquals("1080", m[1])
        assertEquals("2024", Rx("""[^a-zA-Z0-9](?!^)[([]?((?:19[0-9]|20[012])[0-9])[)\]]?""").firstMatch("Movie.Name.2024.1080p")!![1])
        val trailer = Rx("""(?<![A-Za-z0-9])trailer(?![A-Za-z0-9])""", "i")
        assertTrue(trailer.test("a Trailer b"))
        assertFalse(trailer.test("atrailer b"))
    }

    // Where Java, Android and JavaScript part ways. These hold on a computer and on a phone, or the test for the other fails.

    @Test fun aWordIsAsciiOnly() {
        // To Android \b sees a letter in "я" and "ن" and "話"; to JavaScript it doesn't.
        assertEquals(listOf("HDR"), found("""\bHDR\b""", "", "фильмHDRфильм"))
        assertEquals(listOf("1080p"), found("""\b\d{3,4}p\b""", "i", "مسلسل1080pعربي"))
        assertEquals(listOf("WEB"), found("""\bWEB\b""", "i", "第3話WEB版"))
        assertEquals(emptyList<String>(), found("""\w+""", "", "Привет 話 نازل é"))
        assertEquals(listOf("Приветé"), found("""\W+""", "", "aПриветéb"))
        assertEquals(listOf("ф"), found("""\Bф\B""", "", "ффф").take(1))
    }

    @Test fun digitsAreAsciiOnly() {
        // Arabic and full-width digits are digits to Android's \d.
        assertEquals(listOf("12"), found("""\d+""", "", "الحلقة ١٢ ３ 12"))
        assertEquals(EpisodeSpan(1, 2, 2), EpisodeSpan.parse("مسلسل S01E02 ٣"))
    }

    @Test fun spacesAreWhatJavaScriptCallsSpaces() {
        // The no-break and ideographic spaces are spaces; Java's \s has neither.
        assertEquals(listOf("5\u00A0GB", "5\u3000GB", "5\uFEFFGB"), found("""5\s+GB""", "", "5\u00A0GB 5\u3000GB 5\uFEFFGB 5\u200BGB"))
        assertEquals(listOf("5\u0085GB"), found("""5\SGB""", "", "5\u0085GB 5\u2003GB"))
    }

    @Test fun caseIsIgnoredAsJavaScriptIgnoresIt() {
        assertEquals(listOf("ФИЛЬМ", "Фильм"), found("фильм", "i", "ФИЛЬМ Фильм"))
        assertEquals(listOf("É", "é"), found("é", "i", "É é E e"))
        // The long s and the Kelvin sign are letters of their own, but under "iu".
        assertEquals(emptyList<String>(), found("sk", "i", "\u017F\u212A"))
        assertEquals(listOf("\u017F\u212A"), found("sk", "iu", "\u017F\u212A"))
        // A Turkish i is no i, whatever the phone's language is.
        assertEquals(listOf("multi"), found("multi", "i", "MULT\u0130 mult\u0131 multi"))
    }

    @Test fun theEndIsTheVeryEnd() {
        assertFalse(Rx("mkv$").test("a.mkv\n"))
        assertTrue(Rx("mkv$", "m").test("a.mkv\nb"))
        assertEquals(listOf("a\u0085b"), found(".+", "", "a\u0085b"))
        assertEquals(listOf("a", "b"), found("^.+$", "m", "a\u2028b"))
    }

    @Test fun whatStandsBeforeIsLookedAt() {
        val rx = """(?<=\b(?:19|20)\d{2}[\s._\-])TS\b"""
        assertEquals(listOf("TS"), found(rx, "i", "Кино.2024.TS"))
        assertEquals(emptyList<String>(), found(rx, "i", "Кино.12024.TS"))
        assertEquals(listOf("trailer"), found("""(?<![A-Za-z0-9])trailer""", "i", "日本語trailer xtrailer"))
    }

    @Test fun arabicRunsKeepTheirMarksAndJoiners() {
        val rx = """[\p{Script=Arabic}][\p{Script=Arabic}\p{M}\s\u200c\u200d'-]*"""
        assertEquals(listOf("می\u200Cخواهم "), found(rx, "u", "[1080p] می\u200Cخواهم WEB"))
        assertEquals(listOf("魔法少女", "어느"), found("""[\p{L}\p{N}]+""", "u", "魔法少女 어느"))
    }

    @Test fun whatATextMustHoldNeverHidesAMatch() {
        for ((pattern, flags, text) in listOf(
            Triple("ab|cd", "i", "xCD"), Triple("a(?:b|c)+d", "", "acbd"), Triple("x?y", "", "y"), Triple("(?:foo)?bar", "i", "BAR"),
            Triple("ф|ab", "i", "Ф"), Triple("s:", "iu", "\u017F:"), Triple("a(?=b)b", "", "ab"),
        )) {
            assertTrue("$pattern on $text", Rx(pattern, flags).test(Hay(text)))
        }
    }
}
