package app.harbor.phone

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Test
import org.w3c.dom.Element

/** `allowBackup="false"` alone doesn't stop a copy from phone to phone, so every place is named in both sections. */
class BackupRulesTest {
    private val places = setOf("root", "file", "database", "sharedpref", "external", "device_root", "device_file", "device_database", "device_sharedpref")

    @Test fun `nothing is copied to a backup or to another phone`() {
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/xml/data_extraction_rules.xml"))
        for (section in listOf("cloud-backup", "device-transfer")) {
            val rules = (doc.getElementsByTagName(section).item(0) as Element).getElementsByTagName("*")
            val all = (0 until rules.length).map { rules.item(it) as Element }
            assertEquals(section, setOf("exclude"), all.map { it.tagName }.toSet())
            assertEquals(section, places, all.filter { it.getAttribute("path") == "." }.map { it.getAttribute("domain") }.toSet())
        }
    }
}
