package app.harbor.phone

import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import app.harbor.phone.base.Following
import app.harbor.phone.base.Page
import app.harbor.phone.base.PersonRef
import app.harbor.phone.base.Step
import app.harbor.phone.pages.start.Wash
import app.harbor.phone.pages.start.inFront
import app.harbor.phone.pages.start.shapedAs
import app.harbor.tv.Meta
import app.harbor.tv.Screen
import app.harbor.tv.TvProfile
import app.harbor.tv.Video
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StartTest {
    private val show = Meta(id = "tt2", type = "series", name = "Two")

    @Test fun `the model's history is what it knows of the tab's`() {
        val steps = listOf(Step(Page.Calendar), Step(Page.Title(show)), Step(Page.Person(PersonRef(7, "Ann", null))))
        assertEquals(listOf(Screen.Home, Screen.Detail("series", "tt2", "Two", null), Screen.Person(7, "Ann", null)), Following.screens(steps))
        assertEquals(listOf(Screen.Home), Following.screens(emptyList()))
    }

    @Test fun `an episode's page is its show's to the model`() {
        val steps = listOf(Step(Page.Title(show)), Step(Page.Episode(show, Video(id = "tt2:1:1", season = 1, episode = 1))))
        assertEquals(listOf(Screen.Home, Screen.Detail("series", "tt2", "Two", null)), Following.screens(steps))
    }

    @Test fun `the caret stays behind the letter typed when a key gets its dash`() {
        assertEquals(TextFieldValue("HARBR-T", TextRange(7)), TextFieldValue("HARBRT", TextRange(6)).shapedAs("HARBR-T"))
        assertEquals(TextFieldValue("HAXRB-R", TextRange(3)), TextFieldValue("HAXRBR", TextRange(3)).shapedAs("HAXRB-R"))
    }

    private fun person(id: String, primary: Boolean = false) = TvProfile(id, id, null, "#336699", primary)

    @Test fun `the last one stands in front, else the primary`() {
        val all = listOf(person("a"), person("b", true), person("c"))
        assertEquals("c", inFront(all, "c")?.syncId)
        assertEquals("b", inFront(all, "gone")?.syncId)
        assertNull(inFront(emptyList(), "a"))
    }

    @Test fun `white words can be read on any wash`() {
        for (c in listOf(floatArrayOf(1f, 1f, 1f), floatArrayOf(1f, 1f, 0f), floatArrayOf(0f, 1f, 0.4f))) {
            val px = Wash.washed(FloatArray(24 * 24 * 3) { if (it / 3 % 24 < 12) c[it % 3] else 0.1f })
            assertTrue((0 until 24 * 24).all { Wash.light(px[it * 3], px[it * 3 + 1], px[it * 3 + 2]) <= Wash.LIGHTEST + 0.001f })
        }
    }

    @Test fun `a colour shows through a cut-out picture and not behind a photo`() {
        val n = 24
        fun picture(open: Int) = IntArray(n * n) { i -> if (i / n < open) 0 else 0xFF336699.toInt() }
        assertFalse(Wash.letsThrough(picture(0)))
        // A rounded corner outside the face is no room for it.
        assertFalse(Wash.letsThrough(picture(1)))
        assertTrue(Wash.letsThrough(picture(8)))
    }
}
