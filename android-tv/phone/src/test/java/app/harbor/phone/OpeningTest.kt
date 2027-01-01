package app.harbor.phone

import app.loaf.cat.LoafWord
import app.loaf.cat.OpeningFade
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.float
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class OpeningTest {
    private fun JsonArray.floats() = map { it.jsonPrimitive.float }.toFloatArray()
    private fun some(points: FloatArray) = (points.indices step 32).flatMap { listOf(points[it], points[it + 1]) }.toFloatArray()

    /** Against the approved film's own poses, written by phone-launch/export.mjs. */
    @Test fun `it moves as it was drawn`() {
        val file = File("../../docs/identity/v2/phone-launch/poses.json")
        for (drawn in Json.parseToJsonElement(file.readText()).jsonArray.map { it.jsonObject }) {
            val t = drawn.getValue("time").jsonPrimitive.float
            val pose = LoafWord.pose(t)
            fun theirs(k: String) = drawn.getValue(k).jsonArray.map { it.jsonArray.floats() }
            (theirs("letters") + theirs("ears")).zip(pose.letters + pose.ears).forEach { (a, b) -> assertArrayEquals("at $t s", a, some(b), 0.05f) }
            theirs("cuts").zip(pose.cuts).forEach { (a, b) -> assertArrayEquals("at $t s", a, b, 0.05f) }
        }
    }

    @Test fun `an ear is there only once there is something of it`() {
        assertEquals(0, LoafWord.pose(0f).grown.size); assertEquals(0, LoafWord.pose(1.08f).grown.size)
        assertEquals(2, LoafWord.pose(LoafWord.STANDS).grown.size)
    }

    @Test fun `the page emerges while the word recedes`() {
        assertEquals(1f, OpeningFade.word(0f)); assertEquals(1f, OpeningFade.cover(0f))
        assertTrue(OpeningFade.word(0.2f) in 0.2f..0.4f)
        assertTrue(OpeningFade.cover(0.2f) in 0.8f..0.95f)
        assertEquals(0f, OpeningFade.word(0.32f))
        assertEquals(0f, OpeningFade.cover(OpeningFade.GONE))
    }
}
