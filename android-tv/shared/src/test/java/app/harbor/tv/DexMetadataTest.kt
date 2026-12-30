package app.harbor.tv

import java.io.ByteArrayInputStream
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DexMetadataTest {
    private fun apk(vararg entries: Pair<String, String>): File {
        val file = File.createTempFile("harbor", ".apk").apply { deleteOnExit() }
        ZipOutputStream(file.outputStream()).use { zip ->
            entries.forEach { (name, body) -> zip.putNextEntry(ZipEntry(name)); zip.write(body.toByteArray()) }
        }
        return file
    }

    private fun entriesOf(dm: ByteArray): Map<String, String> = buildMap {
        ZipInputStream(ByteArrayInputStream(dm)).use { zip ->
            generateSequence { zip.nextEntry }.forEach { put(it.name, zip.readBytes().decodeToString()) }
        }
    }

    @Test
    fun `carries the apk's profile under the names Android reads`() {
        val dm = Updates.dexMetadata(apk("classes.dex" to "x", "assets/dexopt/baseline.prof" to "P", "assets/dexopt/baseline.profm" to "M"))
        assertEquals(mapOf("primary.prof" to "P", "primary.profm" to "M"), entriesOf(dm!!))
    }

    @Test
    fun `an apk without a profile has no metadata`() {
        assertNull(Updates.dexMetadata(apk("classes.dex" to "x")))
    }
}
