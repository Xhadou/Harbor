package app.harbor.phone

import app.harbor.phone.base.phoneReleases
import app.harbor.tv.Updates
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdatesTest {
    private fun release(tag: String, file: String, body: String = "") =
        """{"tag_name":"$tag","body":"$body","assets":[{"name":"$file","browser_download_url":"https://example.invalid/$tag","size":5}]}"""

    @Test fun onlyThePhonesReleaseIsOffered() {
        val body = listOf(
            release("v9.0.0", "harbor-android-v9.0.0.apk"), release("tv-v9.0.0", "harbor-tv-v9.0.0.apk"),
            release("ios-v9.0.0", "Harbor.ipa"), release("android-v3.0.0", "harbor-tv-v3.0.0.apk"),
            release("android-v2.0.0-rc1", "harbor-android-v2.0.0.apk"), release("android-v1.2.0", "harbor-android-v1.2.0.apk"),
        ).joinToString(",", "[", "]")
        assertEquals("1.2.0", Updates.newest(phoneReleases, "1.0.0", body)?.version)
        assertNull(Updates.newest(phoneReleases, "1.2.0", body))
    }

    @Test fun aFileUnderEitherNameIsTaken() {
        for (name in listOf("harbor", "loaf")) {
            val body = "[" + release("android-v1.3.0", "$name-android-v1.3.0.apk") + "]"
            assertEquals("1.3.0", Updates.newest(phoneReleases, "1.2.2", body)?.version)
        }
    }

    @Test fun theCardGetsUpToThreeNotes() {
        val body = "[" + release("android-v1.1.0", "harbor-android-v1.1.0.apk", "## New\\n- **One**\\n- Two\\n- Three\\n- Four") + "]"
        assertEquals(listOf("One", "Two", "Three"), Updates.newest(phoneReleases, "1.0.0", body)?.notes)
    }

    @Test fun androidIsToldToInstallOnlyThisApp() {
        assertTrue(phoneReleases.ownPackageOnly)
    }
}
