package app.harbor.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The words come from the Mac's and iPhone's tables: none that names another device, or a mouse, may reach the phone. pages/tv is about one. */
class OwnWordsTest {
    private val others = Regex("""\b(Mac|iPhone|iPad|iOS|Face ID|Touch ID|Keychain|Finder|Beta|[Cc]lick|cursor|(this|your|the) TV)\b""")
    private val text = Regex(""""((?:[^"\\\n]|\\.)*)"""")

    @Test fun `nothing on the phone speaks of another device`() {
        val files = File("src/main/java").walk().filter { it.extension == "kt" && it.parentFile.name != "tv" }.toList()
        assertTrue(files.size > 100)
        val said = files.flatMap { f -> text.findAll(f.readText()).map { it.groupValues[1] }.filter { ' ' in it && others.containsMatchIn(it) }.map { "${f.name}: $it" } }
        assertEquals(emptyList<String>(), said)
    }
}
