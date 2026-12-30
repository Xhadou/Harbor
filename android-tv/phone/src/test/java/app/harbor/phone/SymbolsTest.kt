package app.harbor.phone

import app.harbor.phone.look.Symbols
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** A symbol the table doesn't know shows as a question mark; the names stand in the pages, so this reads those. */
class SymbolsTest {
    /** The first plain name in a call that shows one: the words before it begin with a capital, and their blanks are followed by "to". */
    private val asked = Regex("""\b(?:Symbol|Nothing|Says\.\w+|MenuItem\.\w+)\([^\n]*?(?<!tr\()"([a-z][a-z0-9.]*)"(?! to )""")
    /** Any other name with a dot that begins as a known symbol does. */
    private val dotted = Regex(""""([a-z]+(?:\.[a-z0-9]+)+)"""")

    @Test fun `every symbol a page asks for is in the table`() {
        val first = Symbols.names.filter { '.' in it }.map { it.substringBefore('.') }.toSet()
        var seen = 0
        val unknown = File("src/main/java").walk().filter { it.extension == "kt" }.flatMap { f ->
            val text = f.readText()
            val names = asked.findAll(text).map { it.groupValues[1] }.toList() +
                dotted.findAll(text).map { it.groupValues[1] }.filter { it.substringBefore('.') in first }
            seen += names.size
            names.filter { it !in Symbols.names }.map { "${f.name}: $it" }
        }.toSet()
        assertEquals(emptySet<String>(), unknown)
        assertTrue("only $seen names were found", seen > 200)
    }
}
