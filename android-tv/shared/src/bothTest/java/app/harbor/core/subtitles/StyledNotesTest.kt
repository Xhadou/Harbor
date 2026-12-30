package app.harbor.core.subtitles

import org.junit.Assert.assertEquals
import org.junit.Test

class StyledNotesTest {
    @Test
    fun `notes go and the styling stays`() {
        assertEquals("""{\i1}Who's there?{\i0}""", withoutStyledNotes("""{\i1}[door creaks] Who's there?{\i0}"""))
        assertEquals("""{\an8}{\b1}Who's there?""", withoutStyledNotes("""{\an8}[door {\b1}creaks]\NWho's there?"""))
        assertEquals("""- Run!\N- Why?""", withoutStyledNotes("""- JOHN: Run!\N- MARY (WHISPERING): Why?"""))
        assertEquals("""{\c&HFFFFFF&}Run!""", withoutStyledNotes("""{\c&HFFFFFF&}JOHN: Run!"""))
        assertEquals("", withoutStyledNotes("""{\i1}(SIGHS){\i0}"""))
    }

    @Test
    fun `what holds no note is left as it is written`() {
        for (l in listOf("""  Wait (for me) here """, """\N\NLower""", """{\p1}m 0 0 l 100 0 100 100{\p0}""", """In {broken""", "It was 10:30", ""))
            assertEquals(l, withoutStyledNotes(l))
    }

    @Test
    fun `an event keeps its fields`() {
        assertEquals("Dialogue: 0:00:01:00,0:00:02:00,4,0,Main,MAN: A,0,0,0,,Hello, you", styledEventWithoutNotes("Dialogue: 0:00:01:00,0:00:02:00,4,0,Main,MAN: A,0,0,0,,[sighs] Hello, you", 10))
        assertEquals("Dialogue: 1,2", styledEventWithoutNotes("Dialogue: 1,2", 10))
    }

    @Test
    fun `a file loses only its notes`() {
        val file = "[Script Info]\r\nTitle: [Group] MAN: Show\r\n\r\n[V4+ Styles]\r\nFormat: Name, Fontname\r\nStyle: Main,Arial\r\n\r\n[Events]\r\n" +
            "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\r\nComment: 0,0,0,Main,,0,0,0,,[kept]\r\nDialogue: 0,0:00:01.00,0:00:02.00,Main,,0,0,0,,"
        assertEquals("${file}Hello\r\n", styledFileWithoutNotes("$file[sighs] Hello\r\n"))
        assertEquals("$file\r\n", styledFileWithoutNotes("$file[sighs]\r\n"))
    }
}
