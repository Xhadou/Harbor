package app.harbor.phone.look

import android.graphics.Bitmap
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.sqrt

/** A logo without the empty margin around it, which would hold it off from what stands beside it (LogoTone.swift). */
object LogoCut {
    /** It reads the picture: not for the main thread. */
    fun cut(b: Bitmap): Bitmap {
        val w = min(b.width, 512)
        val h = (b.height * w / b.width).coerceAtLeast(1)
        val px = Pictures.small(b, w, h)
        var left = w; var right = -1; var top = h; var foot = -1
        for (y in 0 until h) for (x in 0 until w) if (px[y * w + x] ushr 24 > 12) {
            if (x < left) left = x
            if (x > right) right = x
            if (y < top) top = y
            foot = y
        }
        if (right < left) return b
        val by = b.width.toFloat() / w; val down = b.height.toFloat() / h
        // A pixel on each side is let be.
        val x0 = (floor(left * by).toInt() - 1).coerceAtLeast(0); val y0 = (floor(top * down).toInt() - 1).coerceAtLeast(0)
        val x1 = (ceil((right + 1) * by).toInt() + 1).coerceAtMost(b.width); val y1 = (ceil((foot + 1) * down).toInt() + 1).coerceAtMost(b.height)
        return if (x0 == 0 && y0 == 0 && x1 == b.width && y1 == b.height) b else Bitmap.createBitmap(b, x0, y0, x1 - x0, y1 - y0)
    }

    /** As much of the picture for a long name as for a tall one, within a box. [area] in square dp. */
    fun size(width: Int, height: Int, area: Float, within: DpSize): DpSize {
        val aspect = width.toFloat() / height.coerceAtLeast(1)
        val w = minOf(sqrt(area * aspect), within.width.value, within.height.value * aspect)
        return DpSize(w.dp, (w / aspect).dp)
    }
}
