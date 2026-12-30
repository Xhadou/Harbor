package app.harbor.phone

import app.harbor.phone.pages.tv.QrReader
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The scanner's reader on pictures as the camera hands them over: rows with a tail, noise, a TV across the room. */
class QrReaderTest {
    private val text = "https://harbor-service.foreverwillin1.workers.dev/tv#ABCDEFGH23.K7QX4MD2"
    private val width = 1920
    private val height = 1080
    private val stride = 1984
    private val code = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, mapOf(EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M, EncodeHintType.MARGIN to 2))

    /** A white square of `side` points with the code on it, turned by `degrees`, in a dim room. */
    private fun picture(side: Double, degrees: Double, noise: Int, last: Int = stride): ByteArray {
        val random = Random(7)
        val a = Math.toRadians(degrees); val c = cos(a); val s = sin(a)
        return ByteArray(stride * (height - 1) + last) { i ->
            val x = i % stride - width / 2.0; val y = i / stride - height / 2.0
            val u = ((x * c + y * s) / side + 0.5) * code.width; val v = ((y * c - x * s) / side + 0.5) * code.height
            val light = if (u < 0 || v < 0 || u >= code.width || v >= code.height) 50 else if (code[u.toInt(), v.toInt()]) 40 else 205
            (light + if (noise > 0) random.nextInt(-noise, noise) else 0).coerceIn(0, 255).toByte()
        }
    }

    @Test fun `a code is read whichever way the phone is held`() {
        val reader = QrReader()
        for (degrees in listOf(0.0, 90.0, 180.0, 270.0, 12.0, -33.0)) assertEquals("$degrees", text, reader.read(picture(500.0, degrees, 20), stride, width, height))
    }

    @Test fun `one across the room is too`() = assertEquals(text, QrReader().read(picture(170.0, 3.0, 12), stride, width, height))

    @Test fun `the last row may end with the picture`() = assertEquals(text, QrReader().read(picture(400.0, 0.0, 0, last = width), stride, width, height))

    @Test fun `a room without one has none`() = assertNull(QrReader().read(ByteArray(stride * height) { (it * 31 % 251).toByte() }, stride, width, height))
}
