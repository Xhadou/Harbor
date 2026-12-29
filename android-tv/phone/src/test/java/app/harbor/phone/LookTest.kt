package app.harbor.phone

import androidx.compose.ui.unit.dp
import app.harbor.phone.base.BarRule
import app.harbor.phone.look.CardSize
import app.harbor.phone.look.HeroDot
import app.harbor.phone.look.HeroTurning
import app.harbor.phone.look.LineWords
import app.harbor.phone.look.SoftBand
import app.harbor.phone.look.Symbols
import app.harbor.phone.look.bannerFile
import app.harbor.phone.look.lengthShown
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LookTest {
    /** What Shelf.swift's formulas give. */
    @Test fun `cards are as large as on the iPhone`() {
        assertEquals(listOf(104, 109, 111, 120, 124, 137), listOf(320, 360, 366, 393, 402, 440).map { CardSize.poster(it.dp).value.toInt() })
        assertEquals(listOf(230, 238, 242, 262, 268, 296), listOf(320, 360, 366, 393, 402, 440).map { CardSize.wide(it.dp).value.toInt() })
        assertEquals(listOf(220, 220, 220, 236, 241, 264), listOf(320, 360, 366, 393, 402, 440).map { CardSize.continues(it.dp).value.toInt() })
        assertEquals(listOf(3, 3, 3, 3, 3), listOf(320, 360, 393, 402, 440).map { CardSize.across(it.dp) })
        assertEquals(4, CardSize.across(560.dp))
    }

    @Test fun `the bar shrinks after 64 down in one movement and comes back after 24 up`() {
        val r = BarRule()
        r.moved(0f, 2000f, "a"); r.touched()
        r.moved(64f, 2000f, "a"); assertFalse(r.shrunk)
        r.moved(68f, 2000f, "a"); assertTrue(r.shrunk)
        r.moved(400f, 2000f, "a")
        r.moved(380f, 2000f, "a"); assertTrue(r.shrunk)
        r.moved(376f, 2000f, "a"); assertFalse(r.shrunk); assertTrue(r.back)
        // Down again by little: it needs a movement of its own to go.
        r.moved(430f, 2000f, "a"); assertFalse(r.shrunk)
        r.touched(); r.moved(500f, 2000f, "a"); assertTrue(r.shrunk)
    }

    @Test fun `two short movements don't shrink the bar, the top and another page have it whole`() {
        val r = BarRule()
        r.moved(0f, 2000f, "a"); r.touched(); r.moved(40f, 2000f, "a"); r.touched(); r.moved(80f, 2000f, "a")
        assertFalse(r.shrunk)
        r.moved(160f, 2000f, "a"); assertTrue(r.shrunk)
        r.moved(0f, 2000f, "b"); assertFalse(r.shrunk)
        r.touched(); r.moved(80f, 2000f, "b"); assertTrue(r.shrunk)
        r.opens(); assertFalse(r.shrunk)
    }

    @Test fun `bouncing past an end is no pull`() {
        val r = BarRule()
        r.moved(0f, 300f, "a"); r.touched(); r.moved(300f, 300f, "a"); assertTrue(r.shrunk)
        r.moved(340f, 300f, "a"); r.moved(300f, 300f, "a"); assertTrue(r.shrunk)
    }

    @Test fun `the big picture goes on only while it is looked at and left alone`() {
        assertTrue(HeroTurning(count = 2).goes)
        for (h in listOf(HeroTurning(1), HeroTurning(2, shown = false), HeroTurning(2, covered = true), HeroTurning(2, touched = true), HeroTurning(2, still = true), HeroTurning(2, spoken = true), HeroTurning(2, away = true), HeroTurning(2, plays = true))) assertFalse(h.goes)
    }

    @Test fun `a press on the dots means the nearest one`() {
        assertEquals(0, HeroDot.nearest(0.dp, 5, 0))
        assertEquals(1, HeroDot.nearest(60.dp, 5, 0))
        assertEquals(4, HeroDot.nearest(500.dp, 5, 2))
    }

    @Test fun `words of a title`() {
        assertEquals("2011", LineWords.years("2011-"))
        assertEquals("2011–2019", LineWords.years("2011-2019"))
        assertEquals("148 min", lengthShown("2h 28min"))
        assertEquals("148 min", lengthShown("148 min"))
        assertEquals("120 min", lengthShown("2h"))
        assertNull(lengthShown("n/a"))
    }

    @Test fun `a banner is drawn from a file as sharp as its place`() {
        val card = "https://image.tmdb.org/t/p/w780/a.jpg"
        assertEquals("https://image.tmdb.org/t/p/original/a.jpg", bannerFile(card, false, 2400f))
        assertEquals("https://image.tmdb.org/t/p/w1280/a.jpg", bannerFile(card, false, 1300f))
        assertEquals("https://image.tmdb.org/t/p/w1280/a.jpg", bannerFile("https://image.tmdb.org/t/p/w500/a.jpg", false, 2400f))
        assertEquals(card, bannerFile(card, true, 2400f))
        assertEquals("https://example.org/a.jpg", bannerFile("https://example.org/a.jpg", false, 2400f))
    }

    @Test fun `every symbol is there`() { for (n in Symbols.names) assertNotNull(n, Symbols[n]) }

    @Test fun `a card's band is clear at its top, whole at its foot, and dark enough for white words`() {
        val white = IntArray(SoftBand.WIDTH * SoftBand.HEIGHT) { -1 }
        val b = SoftBand.band(white)
        assertEquals(0, b[0] ushr 24)
        val foot = b.last()
        assertEquals(255, foot ushr 24)
        assertTrue((foot and 255) in 70..105)
    }
}
