package app.harbor.phone.base

import android.content.Context
import android.os.Build
import android.provider.Settings
import app.harbor.phone.BuildConfig
import app.harbor.tv.AppHost
import app.harbor.tv.LibItem
import app.harbor.tv.ReleaseChannel

/** Harbor on a phone. */
class PhoneHost(context: Context) : AppHost {
    override val appName = "Harbor"
    /** As the phone calls itself ("Galaxy S23"), or its maker's number for it. */
    override val deviceName: String =
        Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)?.trim()?.ifEmpty { null } ?: Build.MODEL ?: "Android"
    override val thisDevice = "this phone"
    /** Released on the fork as `android-v1.2.3`. A build made for trying things out leaves itself alone. */
    override val releases = if (BuildConfig.DEBUG) null else ReleaseChannel(
        tag = Regex("^android-v(\\d+)\\.(\\d+)\\.(\\d+)$"), asset = Regex(".*\\.apk", RegexOption.IGNORE_CASE),
        filePrefix = "harbor-android-", installAction = "app.harbor.phone.INSTALL_STATUS",
    )
    override val hasIntro = false
    override fun publishContinue(items: List<LibItem>) {}
    override val storage = Secrets
    override val keepsEverySignin = true
}
