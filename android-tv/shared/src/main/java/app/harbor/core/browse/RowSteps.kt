package app.harbor.core.browse

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.round

/** Where a row of cards comes to stand (row.tsx): always with a card flush at its start, or at its end. */
class RowSteps(
    stride: Double,
    /** What of the row is in view. */
    val view: Double,
    most: Double,
) {
    /** From one card's start to the next one's. */
    val stride = maxOf(stride, 1.0)
    /** How far it can go. */
    val most = maxOf(most, 0.0)

    private fun held(x: Double) = minOf(maxOf(x, 0.0), most)

    /** A screenful on (1) or back (-1): the first card that wasn't whole comes to the front. */
    fun turned(at: Double, by: Int): Double {
        val whole = maxOf(1.0, floor((view + stride * 0.12) / stride))
        return held((round(at / stride) + by * whole) * stride)
    }

    /** After a sideways swipe. */
    fun settled(at: Double): Double = if (most - at < stride * 0.5) most else held(round(at / stride) * stride)

    /** Let go of with `speed` a second, towards its end where positive. */
    fun thrown(at: Double, speed: Double): Double {
        val v = speed / 1000
        return held(round((at + v * abs(v) / 0.008) / stride) * stride)
    }
}
