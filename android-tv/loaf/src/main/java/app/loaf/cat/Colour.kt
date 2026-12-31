package app.loaf.cat

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cbrt
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

// The Mac's LoafColour.swift.

/** A colour in OKLab, where equal steps look equally large. */
data class Lab(val l: Double, val a: Double, val b: Double) {
    val chroma get() = hypot(a, b)
    val hue get() = (atan2(b, a) * 180 / PI + 360) % 360

    fun mixed(o: Lab, t: Double) = Lab(l + (o.l - l) * t, a + (o.a - a) * t, b + (o.b - b) * t)

    /** In linear sRGB. */
    internal fun linear(): DoubleArray {
        val x = (l + 0.3963377774 * a + 0.2158037573 * b).pow(3)
        val y = (l - 0.1055613458 * a - 0.0638541728 * b).pow(3)
        val z = (l - 0.0894841775 * a - 1.291485548 * b).pow(3)
        return doubleArrayOf(
            4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
            -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
            -0.0041960863 * x - 0.7034186147 * y + 1.707614701 * z,
        )
    }

    fun argb(): Int = linear().fold(0xFF) { all, v ->
        (all shl 8) or ((if (v <= 0.0031308) 12.92 * v else 1.055 * v.pow(1 / 2.4) - 0.055).coerceIn(0.0, 1.0) * 255).roundToInt()
    }

    companion object {
        fun of(light: Double, chroma: Double, hue: Double) = Lab(light, chroma * cos(hue * PI / 180), chroma * sin(hue * PI / 180))

        fun of(argb: Int): Lab {
            fun linear(v: Int): Double { val x = v / 255.0; return if (x <= 0.04045) x / 12.92 else ((x + 0.055) / 1.055).pow(2.4) }
            val r = linear(argb shr 16 and 255); val g = linear(argb shr 8 and 255); val b = linear(argb and 255)
            val l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
            val m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
            val s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
            return Lab(0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s)
        }
    }
}

/** The light a film throws: its hue, and how much colour it has at all (0 is a film in black and white). */
data class Light(val hue: Double, val strength: Double) {
    companion object {
        /** The size a picture is read at. More would only take longer. */
        const val WIDTH = 24
        const val HEIGHT = 20
        private const val BINS = 36

        /**
         * The colour people would name in a picture: the vivid one rather than the one that covers most of it. Skin and
         * old paper are in nearly every one, so they only win where little else is there.
         */
        fun of(pixels: IntArray): Light {
            if (pixels.isEmpty()) return Light(0.0, 0.0)
            val weights = DoubleArray(BINS); val hues = DoubleArray(pixels.size); val each = DoubleArray(pixels.size)
            var sum = 0.0
            pixels.forEachIndexed { i, p ->
                val c = Lab.of(p); val h = c.hue
                sum += c.chroma
                val skin = if (apart(h, 52.0) < 18 && c.chroma < 0.13) 0.45 else 1.0
                val w = c.chroma.pow(1.5) * step(0.12, 0.3, c.l) * (1 - step(0.9, 1.0, c.l)) * skin
                weights[(h / 360 * BINS).toInt() % BINS] += w
                hues[i] = h; each[i] = w
            }
            fun around(i: Int) = (-2..2).sumOf { weights[(i + it + BINS) % BINS] * (1 - abs(it) / 3.0) }
            var best = 0
            for (i in 1 until BINS) if (around(i) > around(best)) best = i
            val peak = (best + 0.5) / BINS * 360
            var x = 0.0; var y = 0.0
            for (i in hues.indices) if (apart(hues[i], peak) < 30) { x += each[i] * cos(hues[i] * PI / 180); y += each[i] * sin(hues[i] * PI / 180) }
            return Light((atan2(y, x) * 180 / PI + 360) % 360, step(0.008, 0.03, sum / pixels.size))
        }

        private fun apart(a: Double, b: Double) = abs((a - b + 540) % 360 - 180)
        private fun step(from: Double, to: Double, v: Double): Double { val t = ((v - from) / (to - from)).coerceIn(0.0, 1.0); return t * t * (3 - 2 * t) }
    }
}

/** What the cat is coloured by. */
enum class Part { Body, Bake, Crust, Crumb, Hole, Ink, Tongue }

/** The cat's colours in a film's light. */
class Coat private constructor(private val colours: List<Lab>) {
    private val drawn = IntArray(colours.size) { colours[it].argb() }

    operator fun get(part: Part) = colours[part.ordinal]
    internal fun argb(part: Part) = drawn[part.ordinal]
    fun mixed(o: Coat, t: Float) = if (t <= 0f) this else if (t >= 1f) o else Coat(colours.zip(o.colours) { a, b -> a.mixed(b, t.toDouble()) })
    override fun equals(other: Any?) = other is Coat && other.colours == colours
    override fun hashCode() = colours.hashCode()

    companion object {
        /** Not every hue makes a good coat at the same brightness: red has to be deep or it turns to skin, yellow bright or it turns to mud. */
        private val bodies = listOf(
            Triple(25.0, 0.505, 0.128), Triple(55.0, 0.61, 0.082), Triple(85.0, 0.695, 0.092), Triple(115.0, 0.68, 0.1), Triple(150.0, 0.6, 0.066),
            Triple(200.0, 0.6, 0.06), Triple(260.0, 0.585, 0.076), Triple(305.0, 0.57, 0.078), Triple(350.0, 0.535, 0.105),
        )

        private fun body(hue: Double): Pair<Double, Double> {
            bodies.forEachIndexed { i, (at, light, chroma) ->
                val (next, light2, chroma2) = bodies[(i + 1) % bodies.size]
                val span = (next - at + 360) % 360; val into = (hue - at + 360) % 360
                if (into < span) { val t = into / span; return light + (light2 - light) * t to chroma + (chroma2 - chroma) * t }
            }
            return bodies[0].second to bodies[0].third
        }

        fun of(light: Light): Coat {
            val (l, c) = body(light.hue); val k = light.strength
            fun dyed(darker: Double, share: Double, silver: Double) = Lab(silver, 0.0, -0.004).mixed(Lab.of(l - darker, c * share, light.hue), k)
            fun pale(at: Double, chroma: Double) = Lab(at, 0.0, -0.002).mixed(Lab.of(at, chroma, light.hue), k)
            val body = dyed(0.0, 1.0, 0.66)
            return Coat(Part.entries.map {
                when (it) {
                    Part.Body -> body
                    Part.Bake -> dyed(0.15, 1.02, 0.49)
                    Part.Crust -> dyed(0.29, 0.72, 0.32)
                    Part.Crumb -> pale(0.94, 0.028)
                    Part.Hole -> pale(0.81, 0.04)
                    Part.Ink -> pale(0.16, 0.024)
                    Part.Tongue -> Lab.of(0.64, 0.1, 25.0).mixed(body, 0.3)
                }
            })
        }

        /** Without a film, or for one without colour. */
        val silver = of(Light(285.0, 0.0))
    }
}
