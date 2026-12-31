package app.harbor.tv

import android.content.pm.PackageInstaller
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the TV is called and which releases are its own: the account's list of devices and installed TVs go by these. */
class TvHostTest {
    private val host = TvHost {}

    @Test fun theNamesTheAccountKnowsTheTvBy() {
        assertEquals("Android TV", host.deviceName)
        assertEquals("Loaf TV", host.appName)
        assertEquals("this TV", host.thisDevice)
        assertTrue(host.hasIntro)
    }

    @Test fun onlyTheTvsOwnReleases() {
        assertEquals(listOf("0", "11", "0"), host.releases.tag.matchEntire("tv-v0.11.0")?.groupValues?.drop(1))
        for (other in listOf("android-v1.0.0", "ios-v1.0.1", "v1.1.0", "win-v1.0.55", "tv-v1.0", "tv-v1.0.0-1"))
            assertFalse(other, host.releases.tag.matches(other))
        assertTrue(host.releases.asset.matches("harbor-tv-v0.11.0.apk"))
        assertTrue(host.releases.asset.matches("loaf-tv-v0.15.0.apk"))
        assertTrue(host.releases.asset.matches("Harbor.APK"))
        assertFalse(host.releases.asset.matches("harbor-tv-v0.11.0-source.tar"))
        assertEquals("loaf-tv-", host.releases.filePrefix)
        assertEquals("app.harbor.tv.INSTALL_STATUS", host.releases.installAction)
    }

    @Test fun theWordsForATvThatWontUpdateItself() {
        assertEquals(
            UpdateStatus.Failed("This TV doesn't let Loaf update itself. Get the new version in the TV's web browser and install it from there.", byHand = true),
            afterInstall(host, PackageInstaller.STATUS_FAILURE_BLOCKED, true, null),
        )
        assertEquals("In the TV's web browser, open github.com/Xhadou/Harbor/releases and install the newest Loaf TV .apk.", byHandAddress(host, true).message)
    }
}
