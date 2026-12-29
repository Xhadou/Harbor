package app.harbor.tv

import android.content.pm.PackageInstaller
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What an install that didn't happen leads to, on TVs that allow Harbor to install and on ones that don't. */
class UpdateFailureTest {
    private val host = FakeHost()

    @Test fun whereHarborMayInstallNothingChanged() {
        assertEquals("turned down by the person", UpdateStatus.Idle, afterInstall(host, PackageInstaller.STATUS_FAILURE_ABORTED, true, "User rejected"))
        assertEquals(UpdateStatus.Failed("No space"), afterInstall(host, PackageInstaller.STATUS_FAILURE_STORAGE, true, "No space"))
        assertEquals(UpdateStatus.Failed("Android didn't install the update."), afterInstall(host, PackageInstaller.STATUS_FAILURE, true, " "))
    }

    @Test fun whereItMayNotTheBrowserIsLeft() {
        // Without a page to allow it on, the TV turns the install down by itself, which looks like a person doing so.
        assertEquals(byHand(host), afterInstall(host, PackageInstaller.STATUS_FAILURE_ABORTED, false, null))
        assertEquals(byHand(host), afterInstall(host, PackageInstaller.STATUS_FAILURE, false, "anything"))
        assertEquals(byHand(host), afterInstall(host, PackageInstaller.STATUS_FAILURE_BLOCKED, true, null))
        assertTrue(byHand(host).byHand)
    }

    @Test fun theAddressIsSaidWhetherOrNotTheBrowserOpened() {
        listOf(true, false).forEach { assertTrue("github.com/Xhadou/Harbor/releases" in byHandAddress(host, it).message) }
        assertTrue(byHandAddress(host, true).byHand)
        assertFalse("nothing to open: the button starts the update over", byHandAddress(host, false).byHand)
    }
}
