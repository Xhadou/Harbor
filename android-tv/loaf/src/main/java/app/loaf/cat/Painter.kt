package app.loaf.cat

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * The cat that is a loaf (the Mac's LoafDrawing.swift): four real slices under one crust, a head that turns, and a
 * jointed tail. The tabby stripes are the baker's cuts. It keeps its paths, so that drawing leaves nothing behind.
 */
class Painter {
    private val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }
    private val path = Path()
    private val tail = FloatArray(20)
    private var coat = Coat.silver

    /** Fits the cat's stage into a box from 0, 0 that is [width] wide. */
    fun draw(canvas: Canvas, pose: Pose, coat: Coat, width: Float) {
        this.coat = coat
        val s = width / WIDTH
        canvas.save()
        canvas.scale(s, s)
        canvas.translate(-LEFT + 6, -TOP)
        body(canvas, pose)
        crumbs(canvas, pose[Channel.crumbs])
        canvas.restore()
    }

    private fun Canvas.fill(p: Path, part: Part, alpha: Float = 1f) { brush.style = Paint.Style.FILL; paint(p, part, alpha) }
    private fun Canvas.stroke(p: Path, part: Part, wide: Float) { brush.style = Paint.Style.STROKE; brush.strokeWidth = wide; paint(p, part, 1f) }
    /** Filled, with a line of the same colour around it. */
    private fun Canvas.both(p: Path, part: Part, wide: Float) { brush.style = Paint.Style.FILL_AND_STROKE; brush.strokeWidth = wide; paint(p, part, 1f) }
    private fun Canvas.paint(p: Path, part: Part, alpha: Float) {
        brush.color = coat.argb(part)
        if (alpha < 1f) brush.alpha = (alpha * 255).toInt()
        drawPath(p, brush)
    }

    private fun body(canvas: Canvas, pose: Pose) {
        fun p(c: Channel) = pose[c].toFloat()
        val g0 = p(Channel.g0); val g1 = p(Channel.g1); val g2 = p(Channel.g2); val half = (g0 + g1 + g2) / 2
        fun gap(i: Int) = when (i) { 0 -> g0; 1 -> g1; else -> g2 }
        fun off(i: Int) = when (i) { 0 -> 0f; 1 -> g0; 2 -> g0 + g1; else -> g0 + g1 + g2 } - half
        fun lift(i: Int) = p(lifts[i])
        fun tilt(i: Int) = p(tilts[i])

        canvas.save()
        canvas.translate(236f, FLOOR - p(Channel.y))
        canvas.scale(1 + p(Channel.sq) * 0.55f, 1 - p(Channel.sq))
        canvas.translate(-236f, -FLOOR)
        tail(canvas, pose, 114 + off(0), FLOOR - 13 - lift(0))
        for (i in 0..3) {
            canvas.save()
            canvas.translate(off(i), -lift(i))
            canvas.rotate(tilt(i), if (i == 0) 135f else (edges[i] + edges[i + 1]) / 2 - 8, FLOOR)
            if (i < 3 && (gap(i) > 0.3f || abs(tilt(i) - tilt(i + 1)) > 0.4f)) {
                canvas.fill(faces[i], Part.Crust); canvas.fill(crumb[i], Part.Crumb); canvas.fill(holes[i], Part.Hole)
            }
            canvas.both(shells[i], Part.Body, 0.7f)
            canvas.both(tops[i], Part.Bake, 0.7f)
            if (i < 3) score(canvas, i, p(cuts[i]), gap(i))
            canvas.restore()
        }
        // A score lies across the seam, so it is drawn again over the slice to its right while shut.
        for (i in 0..2) if (gap(i) < 1.5f && abs(lift(i) - lift(i + 1)) < 2) {
            canvas.save(); canvas.translate(off(i), -lift(i)); score(canvas, i, p(cuts[i]), gap(i)); canvas.restore()
        }
        val hx = 316 + off(3) + p(Channel.hx); val turn = p(Channel.hr)
        fun atHead(x: Float) {
            canvas.save()
            canvas.translate(x, FLOOR + p(Channel.hy) - abs(turn) * 0.95f)
            canvas.rotate(turn); canvas.scale(1.42f, 1.42f); canvas.translate(-50f, -85f)
        }
        canvas.save(); canvas.translate(300 + off(3) + p(Channel.hx) * 0.5f, 0f); canvas.fill(chest, Part.Body); canvas.restore()
        atHead(hx - 5); canvas.fill(headShape, Part.Crust, 0.5f); canvas.restore()
        if (p(Channel.pl) > 0.02f) paw(canvas, hx + 14 + p(Channel.plx), FLOOR - 9 + p(Channel.ply), hx - 14, FLOOR - 16)
        if (p(Channel.pr) > 0.02f) paw(canvas, hx + 24 + p(Channel.prx), FLOOR - 9 + p(Channel.pry), hx + 6, FLOOR - 14)
        atHead(hx); head(canvas, pose); canvas.restore()
        canvas.restore()
    }

    /** The score belongs to the crust of the slice on its left and widens into the gap. */
    private fun score(canvas: Canvas, i: Int, s: Float, gap: Float) {
        val open = held(1 - gap / 7)
        if (s < 0.02f || open < 0.02f) return
        val b = edges[i + 1]; val h = crest(b)
        path.rewind()
        path.cut(b - 1, FLOOR - h * 0.95f, b - 1 - 18 * s, FLOOR - h * (0.95f - 0.51f * s), 7.5f * open * sqrt(s))
        canvas.fill(path, Part.Crumb)
    }

    private fun tail(canvas: Canvas, pose: Pose, x: Float, y: Float) {
        var a = 178 - pose[Channel.ta] * 48
        tail[0] = x; tail[1] = y
        for (i in 0 until 9) {
            tail[2 * i + 2] = tail[2 * i] + (cos(a * PI / 180) * 10.5).toFloat()
            tail[2 * i + 3] = tail[2 * i + 1] - (sin(a * PI / 180) * 10.5).toFloat()
            a -= 3 + pose[Channel.tc] * 22 + sin(pose[Channel.tw] - i * 0.6) * 7
        }
        fun smooth(from: Int) {
            path.rewind()
            path.moveTo(tail[2 * from], tail[2 * from + 1])
            for (i in from + 1 until 9) path.quadTo(tail[2 * i], tail[2 * i + 1], (tail[2 * i] + tail[2 * i + 2]) / 2, (tail[2 * i + 1] + tail[2 * i + 3]) / 2)
            path.lineTo(tail[18], tail[19])
        }
        smooth(0); canvas.stroke(path, Part.Body, 17f)
        smooth(6); canvas.stroke(path, Part.Bake, 17f)
    }

    private fun paw(canvas: Canvas, x: Float, y: Float, fromX: Float, fromY: Float) {
        path.rewind()
        path.moveTo(fromX, fromY)
        path.quadTo(fromX + (x - fromX) * 0.45f, min(fromY, y) - 1, x, y)
        canvas.stroke(path, Part.Bake, 19f)
        canvas.save(); canvas.translate(x, y)
        canvas.fill(pad, Part.Crumb); canvas.stroke(toes, Part.Crust, 2.2f)
        canvas.restore()
    }

    /** What falls as the loaf closes; [t] is how far, 0 to 1. */
    private fun crumbs(canvas: Canvas, t: Double) {
        if (t <= 0 || t >= 1) return
        val alpha = ((1 - t) * 5).coerceAtMost(1.0).toFloat(); val time = t.toFloat() * 0.95f
        spots.forEachIndexed { i, (from, vx, vy, r) ->
            val x = from + vx * time; val y = min(FLOOR - r, FLOOR - 20 - vy * time + 420 * time * time)
            path.rewind(); path.addRoundRect(-r, -r, r, r, r * 0.6f, r * 0.6f, Path.Direction.CW)
            canvas.save(); canvas.translate(x, y); canvas.rotate(t.toFloat() * 300 + i * 40)
            canvas.fill(path, if (i % 2 == 0) Part.Bake else Part.Crumb, alpha)
            canvas.restore()
        }
    }

    // MARK: The head, on a grid of 100 by 100

    private fun head(canvas: Canvas, pose: Pose) {
        val yaw = pose[Channel.yaw] * PI / 180; val down = pose[Channel.pitch].toFloat() * 7
        // Where something at an angle on the round head is seen, and how squarely.
        fun across(degrees: Double) = (50 + 47 * sin(yaw + degrees * PI / 180)).toFloat()
        fun facing(degrees: Double) = cos(yaw + degrees * PI / 180).toFloat()

        val shift = -sin(yaw).toFloat() * 3; val back = cos(yaw) < 0
        fun ear(turn: Double) {
            canvas.rotate(turn.toFloat(), 28f, 33f)
            canvas.fill(ear, Part.Bake)
            if (!back) canvas.fill(earIn, Part.Crust)
        }
        canvas.save(); canvas.translate(shift, 0f); ear(pose[Channel.earL]); canvas.restore()
        canvas.save(); canvas.translate(100f, 0f); canvas.scale(-1f, 1f); canvas.translate(-shift, 0f); ear(pose[Channel.earR]); canvas.restore()
        canvas.fill(headShape, Part.Body)
        canvas.fill(cap, Part.Bake)

        canvas.save()
        // Its face only reaches the edge of its head once it looks aside, and cutting to a shape is dear on a weak TV.
        if (abs(pose[Channel.yaw]) > 8) canvas.clipPath(headShape)
        path.rewind()
        for (degrees in stripes) {
            val x = across(degrees * 1.05); val k = facing(degrees * 1.05)
            if (k >= 0.1f) path.cut(x + 3 * k, 25.5f + abs(degrees).toFloat() * 0.06f, x - 3 * k, 43 + down * 0.5f, 5 * held(k * 1.1f))
        }
        canvas.fill(path, Part.Crumb)

        if (facing(0.0) > 0.05f) {
            val open = pose[Channel.yawn].toFloat()
            fun oval(y: Float, rx: Float, ry: Float, part: Part) { path.rewind(); path.addOval(50 - rx, y - ry, 50 + rx, y + ry, Path.Direction.CW); canvas.fill(path, part) }
            canvas.save()
            canvas.translate(across(0.0), down * 1.25f - open * 4 + 65); canvas.scale(held(facing(0.0) * 1.1f), 1f); canvas.translate(-50f, -65f)
            if (open > 0.04f) { oval(70 + open * 4, 5 + open * 5, open * 11, Part.Ink); oval(72 + open * 8, open * 6, open * 5, Part.Tongue) }
            canvas.fill(nose, Part.Ink)
            canvas.restore()
        }
        for (degrees in sides) {
            val k = facing(degrees)
            if (k < 0.12f) continue
            canvas.save(); canvas.translate(across(degrees), 59 + down); canvas.scale(held(k * 1.12f), 1f); eye(canvas, pose); canvas.restore()
        }
        canvas.restore()
    }

    /** An eye: a line where it is closed or smiling, else what the lid leaves of it, and the light in it. */
    private fun eye(canvas: Canvas, pose: Pose) {
        val lid = held(pose[Channel.lid].toFloat())
        if (pose[Channel.happy] > 0.5) return canvas.stroke(happy, Part.Ink, 4.6f)
        if (lid > 0.86f) return canvas.stroke(shut, Part.Ink, 4.6f)
        val ry = 8.8f; val rx = 7f; val top = -ry + 2 * ry * lid
        path.rewind()
        // Its line of 2.8 goes around it, so what is filled is that much smaller.
        if (lid < 0.08f) path.addOval(1.4f - rx, 1.4f - ry, rx - 1.4f, ry - 1.4f, Path.Direction.CW)
        else {
            val half = rx * sqrt((1 - (top / ry) * (top / ry)).coerceAtLeast(0f)) - 1; val y = top + 1
            val wide = maxOf(rx - 1, half); val tall = ry - 1; val s = min(1f, half / wide)
            val middle = y + (if (lid > 0.5f) -1 else 1) * tall * sqrt(1 - s * s); val sine = (y - middle) / tall
            val from = atan2(sine, -s) * 180 / PI.toFloat(); val sweep = atan2(sine, s) * 180 / PI.toFloat() - from
            path.moveTo(-half, y)
            // Always round by the lower side.
            path.arcTo(-wide, middle - tall, wide, middle + tall, from, if (sweep > 0) sweep - 360 else sweep, false)
            path.quadTo(0f, top - 0.6f, -half, y)
            path.close()
        }
        canvas.both(path, Part.Ink, 2.8f)
        if (lid < 0.66f) {
            val light = maxOf(-3.4f, top + 3.4f)
            path.rewind(); path.addOval(0.3f, light - 2, 4.3f, light + 2, Path.Direction.CW)
            canvas.fill(path, Part.Crumb)
        }
    }

    companion object {
        /** What the cat is drawn in. It lies on the lower edge. */
        const val WIDTH = 500f
        const val HEIGHT = 220f
        private const val LEFT = -10f
        private const val TOP = 18f
        private const val FLOOR = 236f
        /** How much of a slice's cut face is seen. */
        private const val D = 17f

        private val lifts = arrayOf(Channel.l0, Channel.l1, Channel.l2, Channel.l3)
        private val tilts = arrayOf(Channel.r0, Channel.r1, Channel.r2, Channel.r3)
        private val cuts = arrayOf(Channel.s0, Channel.s1, Channel.s2)
        private val stripes = doubleArrayOf(-15.0, 0.0, 15.0)
        private val sides = doubleArrayOf(-28.0, 28.0)

        private class Spot(val x: Float, val vx: Float, val vy: Float, val r: Float) {
            operator fun component1() = x
            operator fun component2() = vx
            operator fun component3() = vy
            operator fun component4() = r
        }
        private val spots = listOf(Spot(150f, -90f, 150f, 3f), Spot(176f, 60f, 190f, 2.4f), Spot(214f, -50f, 210f, 2.6f), Spot(226f, 90f, 160f, 2f), Spot(262f, 40f, 200f, 3f), Spot(128f, -130f, 110f, 2.2f))

        /** Where the loaf is scored, and where it comes apart; the last is its end. */
        private val edges = floatArrayOf(0f, 158f, 201f, 244f, 300f)
        private fun crest(x: Float) = 98 - 0.0028f * (x - 196) * (x - 196)
        private fun held(v: Float) = v.coerceIn(0f, 1f)
        private fun drawn(draw: Path.() -> Unit) = Path().apply(draw)

        /** A baker's score: a leaf-shaped opening from one point to another, [wide] at its middle. */
        private fun Path.cut(x1: Float, y1: Float, x2: Float, y2: Float, wide: Float) {
            val mx = (x1 + x2) / 2; val my = (y1 + y2) / 2; val l = maxOf(hypot(x2 - x1, y2 - y1), 0.001f)
            val nx = -(y2 - y1) / l * wide; val ny = (x2 - x1) / l * wide
            moveTo(x1, y1); quadTo(mx + nx, my + ny, x2, y2); quadTo(mx - nx, my - ny, x1, y1); close()
        }
        /** The crest is a parabola, which one quadratic curve follows exactly. */
        private fun Path.along(from: Float, to: Float) { val m = (from + to) / 2; quadTo(m, FLOOR - (2 * crest(m) - (crest(from) + crest(to)) / 2), to, FLOOR - crest(to)) }

        /** The cut face of each slice: crust, crumb and holes. */
        private val faces = List(3) { i -> val b = edges[i + 1]; val h = crest(b); drawn {
            moveTo(b - D + 3, FLOOR); quadTo(b - D, FLOOR, b - D, FLOOR - 5)
            cubicTo(b - D, FLOOR - h * 0.66f, b - D * 0.8f, FLOOR - h, b, FLOOR - h)
            cubicTo(b + D * 0.8f, FLOOR - h, b + D, FLOOR - h * 0.66f, b + D, FLOOR - 8)
            quadTo(b + D, FLOOR - 3, b + D - 4, FLOOR - 3); close()
        } }
        private val crumb = List(3) { i -> val b = edges[i + 1]; val h = crest(b)
            val smaller = android.graphics.Matrix().apply { setTranslate(-b, -(FLOOR - h * 0.5f)); postScale(0.8f, 0.86f); postTranslate(b, FLOOR - h * 0.47f) }
            Path().also { faces[i].transform(smaller, it) } }
        private val holes = List(3) { i -> val b = edges[i + 1]; val h = crest(b); drawn {
            for (o in arrayOf(floatArrayOf(-3f, -18f, 2.6f), floatArrayOf(4f, 2f, 2f), floatArrayOf(-4f, 20f, 2.2f))) {
                val x = b + o[0]; val y = FLOOR - h * 0.5f + o[1]; val r = o[2]
                addOval(x - r * 0.7f, y - r, x + r * 0.7f, y + r, Path.Direction.CW)
            }
        } }

        /** The crust over each slice, darker on top. A hairline of the same colour closes the seam between two at rest. */
        private val shells = List(4) { i -> val right = edges[i + 1]; val h = crest(right); drawn {
            if (i == 0) {
                moveTo(right - D, FLOOR); lineTo(124f, FLOOR); quadTo(100f, FLOOR, 100f, FLOOR - 24)
                cubicTo(100f, FLOOR - 68, right - 34, FLOOR - h + 7.2f, right, FLOOR - h)
            } else {
                val left = edges[i]; val hl = crest(left)
                moveTo(left - D, FLOOR); cubicTo(left - D, FLOOR - hl * 0.66f, left - D * 0.8f, FLOOR - hl, left, FLOOR - hl); along(left, right)
            }
            cubicTo(right - D * 0.8f, FLOOR - h, right - D, FLOOR - h * 0.66f, right - D, FLOOR); close()
        } }
        private val tops = List(4) { i -> val right = edges[i + 1]; val h = crest(right); drawn {
            if (i == 0) {
                moveTo(104f, FLOOR - 52); cubicTo(112f, FLOOR - 78, right - 30, FLOOR - h + 6, right, FLOOR - h)
                cubicTo(right - 8, FLOOR - h, right - 12, FLOOR - h * 0.92f, right - 14, FLOOR - h * 0.8f)
                cubicTo(132f, FLOOR - h * 0.76f, 116f, FLOOR - 60, 104f, FLOOR - 52)
            } else {
                val left = edges[i]; val hl = crest(left); val mid = (left + right) / 2
                moveTo(left - 14, FLOOR - hl * 0.8f); cubicTo(left - 12, FLOOR - hl * 0.92f, left - 8, FLOOR - hl, left, FLOOR - hl); along(left, right)
                cubicTo(right - 8, FLOOR - h, right - 12, FLOOR - h * 0.92f, right - 14, FLOOR - h * 0.8f)
                quadTo(mid - 14, FLOOR - crest(mid) * 0.8f, left - 14, FLOOR - hl * 0.8f)
            }
            close()
        } }

        /** The chest fills the space under a lifted chin. */
        private val chest = drawn { moveTo(-30f, FLOOR); lineTo(-30f, FLOOR - 44); lineTo(26f, FLOOR - 44); quadTo(48f, FLOOR - 40, 50f, FLOOR - 16); quadTo(50f, FLOOR, 34f, FLOOR); close() }
        private val pad = drawn { addRoundRect(-15f, -10f, 15f, 10f, 10f, 10f, Path.Direction.CW) }
        private val toes = drawn { for (x in floatArrayOf(-3.5f, 4.5f)) { moveTo(x, 9.5f); lineTo(x, 4.5f) } }
        private val headShape = drawn {
            moveTo(19f, 85f); quadTo(5f, 85f, 5f, 70f); cubicTo(5f, 55f, 8.5f, 45f, 16f, 36.5f); cubicTo(24f, 27f, 36f, 21.5f, 50f, 21.5f)
            cubicTo(64f, 21.5f, 76f, 27f, 84f, 36.5f); cubicTo(91.5f, 45f, 95f, 55f, 95f, 70f); quadTo(95f, 85f, 81f, 85f); close()
        }
        private val cap = drawn {
            moveTo(10.5f, 45.5f); cubicTo(12f, 42f, 14f, 39f, 16f, 36.5f); cubicTo(24f, 27f, 36f, 21.5f, 50f, 21.5f); cubicTo(64f, 21.5f, 76f, 27f, 84f, 36.5f)
            cubicTo(86f, 39f, 88f, 42f, 89.5f, 45.5f); cubicTo(80f, 39f, 66f, 36.5f, 50f, 36.5f); cubicTo(34f, 36.5f, 20f, 39f, 10.5f, 45.5f); close()
        }
        private val ear = drawn { moveTo(17f, 43f); lineTo(17.6f, 16.5f); quadTo(18.8f, 9.5f, 25f, 13.3f); lineTo(43f, 25.5f); quadTo(34f, 46f, 17f, 43f); close() }
        private val earIn = drawn { moveTo(20.5f, 33f); lineTo(22.3f, 20.5f); quadTo(22.8f, 18f, 25f, 19.3f); lineTo(33.5f, 25.3f); quadTo(26f, 28f, 20.5f, 33f); close() }
        private val nose = drawn { moveTo(46f, 63.5f); quadTo(50f, 61.7f, 54f, 63.5f); quadTo(54.4f, 66.9f, 50f, 69.1f); quadTo(45.6f, 66.9f, 46f, 63.5f); close() }
        private val shut = drawn { moveTo(-7f, 1f); cubicTo(-4.2f, 7.2f, 4.2f, 7.2f, 7f, 1f) }
        private val happy = drawn { moveTo(-7f, 3f); cubicTo(-4.5f, -5f, 4.5f, -5f, 7f, 3f) }
    }
}
