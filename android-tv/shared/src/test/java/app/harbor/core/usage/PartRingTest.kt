package app.harbor.core.usage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PartRingTest {
    @Test fun nothingIsNoRing() = assertEquals(listOf(null, null), PartRing.arcs(listOf(0f, 0f)))

    @Test fun oneAloneGoesAllTheWayRound() {
        val a = PartRing.arcs(listOf(0f, 1f, 0f))
        assertNull(a[0]); assertNull(a[2])
        assertEquals(360f, a[1]!!.sweep, 0.01f)
        assertEquals(-90f, a[1]!!.from, 0.01f)
    }

    @Test fun sharesFillTheRingWithAGapBetweenEach() {
        val a = PartRing.arcs(listOf(0.5f, 0.25f, 0.25f)).map { it!! }
        assertEquals(180 - 2.5f, a[0].sweep, 0.01f)
        assertEquals(360 - 3 * 2.5f, a.sumOf { it.sweep.toDouble() }.toFloat(), 0.01f)
        a.zipWithNext { x, y -> assertEquals(2.5f, y.from - (x.from + x.sweep), 0.01f) }
    }

    @Test fun theSmallestIsStillSeen() {
        val least = PartRing.arcs(listOf(1f, 0.00002f))[1]
        assertNotNull(least)
        assertTrue("${least!!.sweep}", least.sweep > 1f)
    }

    @Test fun halfDrawnItEndsHalfWay() {
        val a = PartRing.arcs(listOf(0.5f, 0.5f), 0.5f).map { it!! }
        assertEquals(90f - 1.25f, a[1].from + a[1].sweep, 0.01f)
    }
}
