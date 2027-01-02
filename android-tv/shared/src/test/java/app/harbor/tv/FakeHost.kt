package app.harbor.tv

/** An app that shares the model, for tests: its preferences in memory, and what it was asked to put on the home screen. */
internal class FakeHost(override val hasIntro: Boolean = false, val prefs: FakePrefs = FakePrefs(), private val homes: java.io.File? = null, override val keepsEverySignin: Boolean = false) : AppHost {
    override val appName = "Loaf Test"
    override val deviceName = "Test device"
    override val thisDevice = "this device"
    override val releases = ReleaseChannel(Regex("^test-v(\\d+)\\.(\\d+)\\.(\\d+)$"), Regex(".*\\.apk"), "harbor-test-", "app.harbor.test.INSTALL_STATUS")
    override val storage = SecretStore { prefs }
    override fun homeFolder(app: android.app.Application) = homes
    val published = mutableListOf<List<LibItem>>()
    override fun publishContinue(items: List<LibItem>) { published += items }
}
