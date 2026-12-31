package app.loaf.cat

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.roundToInt

/** The cat against the study it was approved in (docs/identity/v2), which wrote the fixture the Mac's test reads too. */
class LoafTest {
    @Test fun itMovesAsInTheStudy() {
        val shown = Json.parseToJsonElement(File("../../macos/Harbor/Tests/HarborKitTests/Fixtures/loaf-poses.json").readText()).jsonArray
        assertTrue(shown.size > 8)
        for (s in shown.map { it.jsonObject }) {
            val name = s.getValue("scene").jsonPrimitive.content; val time = s.getValue("time").jsonPrimitive.double
            val pose = (if (name == "ride") Scene.ride else Scene.loafing).poses[(time * Scene.RATE).roundToInt()]
            for (c in Channel.entries) {
                val want = s.getValue("pose").jsonObject.getValue(c.name).jsonPrimitive.double
                assertEquals("$name $time $c", want, pose[c], 0.002 * maxOf(1.0, abs(want)))
            }
        }
    }

    @Test fun theLoopHasNoSeam() {
        val poses = Scene.loafing.poses
        assertEquals((Scene.loafing.length * Scene.RATE).roundToInt(), poses.size)
        // Where a paw is doesn't matter while it is in.
        for (c in Channel.entries - setOf(Channel.tw, Channel.plx, Channel.prx)) assertEquals("$c", poses.first()[c], poses.last()[c], 0.05)
        val turns = (poses.last()[Channel.tw] - poses.first()[Channel.tw]) / (2 * PI)
        assertEquals(turns.roundToInt().toDouble(), turns, 0.02)
    }

    @Test fun theRideBeginsWhereverTheCatIs() {
        for (time in listOf(0.6, 2.9, 4.4, 5.9, 7.5)) {
            val from = Scene.loafing.pose(time); val ride = Scene.ride.taken(from)
            for (c in Channel.entries) assertEquals("$c", from[c], ride.poses[0][c], 1e-9)
            for (c in Channel.entries - Channel.tw) assertEquals("$c", Scene.ride.poses.last()[c], ride.poses.last()[c], 1e-9)
        }
    }

    private fun picture(vararg colours: Pair<Int, Int>) = colours.flatMap { (c, n) -> List(n) { c } }.toIntArray()
    private fun apart(a: Double, b: Double) = abs((a - b + 540) % 360 - 180)

    @Test fun theVividColourWinsOverTheLargest() {
        val light = Light.of(picture(0x969478 to 380, 0xC82828 to 100))
        assertTrue(apart(light.hue, 27.0) < 12 && light.strength == 1.0)
    }

    @Test fun skinDoesntWinOverASea() = assertTrue(apart(Light.of(picture(0xC89678 to 200, 0x3C6EAA to 200)).hue, 252.0) < 15)

    @Test fun aFilmInBlackAndWhiteIsSilver() {
        assertEquals(0.0, Light.of(picture(0x1E1E1E to 200, 0xB4B4B4 to 200)).strength, 0.0)
        assertEquals(0.0, Light.of(IntArray(0)).strength, 0.0)
        assertEquals(Coat.silver[Part.Body], Coat.of(Light(90.0, 0.0))[Part.Body])
    }

    /** Whatever the film, the cat is seen on the dark page and its eyes on the cat. */
    @Test fun everyCoatCanBeSeen() {
        fun luminance(argb: Int): Double {
            fun linear(v: Int): Double { val x = v / 255.0; return if (x <= 0.04045) x / 12.92 else Math.pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(argb shr 16 and 255) + 0.7152 * linear(argb shr 8 and 255) + 0.0722 * linear(argb and 255)
        }
        fun contrast(a: Int, b: Int): Double { val x = luminance(a); val y = luminance(b); return (maxOf(x, y) + 0.05) / (minOf(x, y) + 0.05) }
        for (coat in listOf(Coat.silver) + (0 until 360 step 5).map { Coat.of(Light(it.toDouble(), 1.0)) }) {
            assertTrue(contrast(coat.argb(Part.Body), 0x0B0B0D) > 3)
            assertTrue(contrast(coat.argb(Part.Ink), coat.argb(Part.Body)) > 3)
        }
    }

    @Test fun theHalvesLeaveWholeAndInOrder() {
        assertEquals(0f, Opens.away(-1f), 0f)
        assertEquals(0f, Opens.away(0.2f), 0f)
        assertEquals(1f, Opens.away(Opens.LENGTH), 1e-4f)
        val way = (0..165).map { Opens.away(it / 100f) }
        assertTrue(way.zipWithNext().all { (a, b) -> b >= a })
        assertEquals(0.3f, Opens.wide(0f, 0.3f), 1e-4f)
        assertEquals(1f, Opens.wide(0.42f, 0.3f), 1e-4f)
        assertEquals(0f, Opens.seen(-1f), 0f)
    }

    @Test fun thePageIsDarkAndItsPictureSoft() {
        val w = 32; val h = 18
        val edge = IntArray(w * h) { if (it % w < w / 2) 0xFF000000.toInt() else 0xFFFFFFFF.toInt() }
        val row = blurred(edge, w, h, 4).slice(9 * w until 10 * w).map { it and 255 }
        assertTrue(row.zipWithNext().all { (a, b) -> b >= a && b - a < 50 })
        val dark = darkened(IntArray(w * h) { 0xFFFFFFFF.toInt() }, w, h)
        assertTrue(dark.all { (it and 255) < 50 && it ushr 24 == 255 })
        assertTrue((dark.last() and 255) < (dark[w * h / 2] and 255))
    }
}
