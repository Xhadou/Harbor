package app.harbor.core.streams

import app.harbor.core.picker.SourceNames
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The time some expressions take grows with the square of a name's length, and an addon may send any length. */
class LongNamesTest {
    private fun stream(text: String) = AddonStream.of(
        JsonObject(
            mapOf(
                "name" to JsonPrimitive(text), "title" to JsonPrimitive(text), "description" to JsonPrimitive(text), "url" to JsonPrimitive("https://a.example/$text"),
                "behaviorHints" to JsonObject(mapOf("filename" to JsonPrimitive(text), "fileName" to JsonPrimitive(text))),
            ),
        ),
    )

    @Test fun oneOfAnyLengthIsReadInTime() {
        for (piece in listOf("Film 2020 ", "[a] ", "[", "uncut", "1999.1080p-", "( ", "x")) {
            val began = System.nanoTime()
            val p = StreamParser.parse(stream(piece.repeat(200_000 / piece.length)))
            SourceNames.title(p)
            SourceNames.words(p)
            val ms = (System.nanoTime() - began) / 1_000_000
            assertTrue("\"$piece\" took $ms ms", ms < 5_000)
        }
    }

    @Test fun aRealNameStaysWholeAndALongOneIsCut() {
        val real = "Show.S01E02.1080p.WEB-DL.H264-GROUP.mkv ".repeat(12)
        val s = stream(real)
        assertEquals(listOf<String?>(real, real, real, real, real), listOf(s.name, s.title, s.description, s.behaviorHints?.filename, s.behaviorHints?.fileName))
        val long = stream("a".repeat(AddonStream.LONGEST - 1) + "\uD83D\uDE00".repeat(50))
        assertEquals("no half of a sign is left", "a".repeat(AddonStream.LONGEST - 1), long.title)
        assertTrue("links stay as they are", long.url!!.length > AddonStream.LONGEST)
    }
}
