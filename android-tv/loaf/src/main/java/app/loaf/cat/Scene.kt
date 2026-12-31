package app.loaf.cat

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.PI
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

// The Mac's LoafScene.swift.

/** What of the cat moves; docs/identity/v2/rig.js has the same names. */
@Suppress("EnumEntryName")
enum class Channel(val atRest: Double = 0.0) {
    /** Jump, squash, the gaps between the slices, their lift and tilt, how far each score is cut. */
    y, sq, g0, g1, g2, l0, l1, l2, l3, r0, r1, r2, r3, s0(1.0), s1(1.0), s2(1.0),
    /** The head: its place and tilt, which way it looks, ears, lids, a happy face, a yawn. */
    hx, hy, hr, yaw, pitch, earL, earR, lid(0.42), happy, yawn,
    /** The paws, the tail (lift, curl, wave) and the crumbs. */
    plx, ply, pl, prx, pry, pr, ta(0.25), tc(0.35), tw, crumbs,
}

class Pose(private val values: DoubleArray = DoubleArray(Channel.entries.size) { Channel.entries[it].atRest }) {
    operator fun get(c: Channel) = values[c.ordinal]
    internal operator fun set(c: Channel, v: Double) { values[c.ordinal] = v }
    internal fun copy() = Pose(values.copyOf())

    /** `share` of the way from this pose to another. */
    fun mixed(o: Pose, share: Double) = Pose(DoubleArray(values.size) { values[it] + (o.values[it] - values[it]) * share })

    companion object { val rest = Pose() }
}

/**
 * A performance of the cat. Its keys are played, then ears, tail and slices go through springs, so that their lag comes
 * from the movement itself.
 */
class Scene private constructor(val length: Double, /** One after the other, [RATE] a second. A loop's last meets its first. */ val poses: List<Pose>) {
    fun pose(at: Double) = poses[((at % length) * RATE).toInt().coerceIn(poses.indices)]
    /** The one it stays at, for a scene that is played once. */
    fun once(at: Double) = poses[(at * RATE).toInt().coerceIn(poses.indices)]

    /** This one taken up from wherever the cat is: a film is ready when it is ready. */
    fun taken(from: Pose, over: Double = 0.3): Scene {
        // The tail's wave goes on from where it is; only its beat is the new scene's.
        val ahead = from[Channel.tw] - poses[0][Channel.tw]
        val first = from.copy()
        return Scene(length, poses.mapIndexed { i, p ->
            val to = p.copy()
            to[Channel.tw] += ahead
            first[Channel.tw] = to[Channel.tw]
            val t = (i.toDouble() / RATE / over).coerceAtMost(1.0)
            first.mixed(to, 1 - (1 - t).pow(3))
        })
    }

    private class Key(val time: Double, val value: Double, val ease: String) {
        fun eased(t: Double) = when (ease) {
            "o" -> 1 - (1 - t).pow(3.4)
            "i" -> t.pow(2.6)
            "l" -> t
            "h" -> if (t < 1) 0.0 else 1.0
            else -> if (t < 0.5) 4 * t * t * t else 1 - (2 - 2 * t).pow(3) / 2
        }
    }

    private class Spring(val channel: Channel, val stiffness: Double, val damping: Double)

    companion object {
        const val RATE = 60

        /** Dozing on the bar: the crust is cut, it stretches and comes apart in slices, wakes, and closes again. */
        val loafing by lazy { read("loafing") }
        /** The bar opens into the film, and the cat rides up on its upper half, looking over the edge. */
        val ride by lazy { read("ride") }

        private val written by lazy { Json.parseToJsonElement(WRITTEN).jsonObject }
        private val springs = listOf(
            Spring(Channel.earL, 420.0, 17.0), Spring(Channel.earR, 360.0, 16.0), Spring(Channel.ta, 70.0, 9.0), Spring(Channel.tc, 60.0, 9.0),
            Spring(Channel.hr, 520.0, 34.0), Spring(Channel.r0, 330.0, 15.0), Spring(Channel.r1, 300.0, 14.0), Spring(Channel.r2, 330.0, 15.0), Spring(Channel.r3, 330.0, 15.0),
        )

        private fun value(keys: List<Key>, t: Double): Double {
            if (t <= keys[0].time) return keys[0].value
            for (i in 1 until keys.size) {
                val from = keys[i - 1]; val to = keys[i]
                if (t <= to.time) return from.value + (to.value - from.value) * to.eased((t - from.time) / (to.time - from.time).coerceAtLeast(1e-9))
            }
            return keys.last().value
        }

        private fun read(name: String): Scene {
            val script = written.getValue(name).jsonObject
            fun number(key: String) = script.getValue(key).jsonPrimitive.double
            val length = number("length"); val once = script.getValue("once").jsonPrimitive.boolean
            val fine = 2 * RATE; val count = (length * fine).roundToInt(); val dt = 1.0 / fine
            val keys = script.getValue("keys").jsonObject.map { (channel, list) ->
                Channel.valueOf(channel) to list.jsonArray.map { k -> val a = k.jsonArray; Key(a[0].jsonPrimitive.double, a[1].jsonPrimitive.double, a.getOrNull(2)?.jsonPrimitive?.content ?: "io") }
            }
            // Without the springs, once per step: the drive below asks for the speed as well.
            val plain = List(count) { f -> Pose().also { p -> for ((c, k) in keys) p[c] = value(k, f * dt) } }
            val at = DoubleArray(springs.size) { plain[0][springs[it].channel] }; val speeds = DoubleArray(springs.size)
            val out = ArrayList<Pose>(count / 2)
            // The first pass only settles the springs of a loop, so that its last pose meets its first.
            val passes = if (once) 1 else 2
            for (pass in 0 until passes) for (f in 0 until count) {
                val p = plain[f].copy()
                fun speed(c: Channel) = if (f == 0) 0.0 else (plain[f][c] - plain[f - 1][c]) / dt
                val up = speed(Channel.y) * 0.1 - speed(Channel.hy) * 0.16 - speed(Channel.sq) * 9
                val across = speed(Channel.hx) * 0.09 + speed(Channel.yaw) * 0.012
                springs.forEachIndexed { i, s ->
                    val drive = when (s.channel) {
                        Channel.earL -> (-up - across).coerceIn(-30.0, 14.0)
                        Channel.earR -> (-up + across).coerceIn(-30.0, 14.0)
                        Channel.ta -> (-speed(Channel.y) * 0.004 + speed(Channel.sq) * 0.25).coerceIn(-0.6, 0.6)
                        Channel.r0 -> (speed(Channel.g0) * 0.035).coerceIn(-9.0, 9.0)
                        Channel.r1 -> (speed(Channel.g1) * 0.03).coerceIn(-7.0, 7.0)
                        Channel.r2 -> (speed(Channel.g2) * 0.025).coerceIn(-6.0, 6.0)
                        else -> 0.0
                    }
                    speeds[i] += (s.stiffness * (p[s.channel] + drive - at[i]) - s.damping * speeds[i]) * dt
                    at[i] += speeds[i] * dt
                    p[s.channel] = at[i]
                }
                val turn = f * dt / length * 2 * PI
                p[Channel.sq] += sin(turn * number("breaths")) * 0.011
                p[Channel.tw] = turn * number("wave") + number("phase")
                if (f % 2 == 0 && pass == passes - 1) out += p
            }
            return Scene(length, out)
        }
    }
}
