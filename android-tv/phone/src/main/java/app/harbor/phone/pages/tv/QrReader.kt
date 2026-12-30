package app.harbor.phone.pages.tv

import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader

/** Reads a QR code out of a camera's picture, whichever way up it is. Not for two threads at once. */
class QrReader {
    private val reader = QRCodeReader()
    private val hints = mapOf(DecodeHintType.TRY_HARDER to true)

    /** `light`: a byte of brightness for each point, `stride` of them to a line. Null where there is no code. */
    fun read(light: ByteArray, stride: Int, width: Int, height: Int): String? = try {
        reader.decode(BinaryBitmap(HybridBinarizer(PlanarYUVLuminanceSource(light, stride, height, 0, 0, width, height, false))), hints).text
    } catch (_: ReaderException) { null } finally { reader.reset() }
}
