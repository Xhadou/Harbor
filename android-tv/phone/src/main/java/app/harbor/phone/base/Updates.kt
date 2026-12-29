package app.harbor.phone.base

import app.harbor.core.base.trKey
import app.harbor.tv.ReleaseChannel

/**
 * The phone app's own releases on the fork: `android-v1.2.3` with `harbor-android-v1.2.3.apk`. The TV's
 * (`tv-v…`), the Mac's (`v…`) and the others' tags don't match.
 */
val phoneReleases = ReleaseChannel(
    tag = Regex("^android-v(\\d+)\\.(\\d+)\\.(\\d+)$"), asset = Regex("^harbor-android-v.*\\.apk$"),
    filePrefix = "harbor-android-v", installAction = "app.harbor.phone.INSTALL_STATUS", ownPackageOnly = true,
)

/** What the app's `AppHost` calls the phone in a sentence, so that nothing shared says "TV" here. */
const val THIS_PHONE = "this phone"

/**
 * The sentences the shared updater says, as it builds them for [THIS_PHONE] and an app called Harbor, so
 * that each is in the tables: the card looks them up as they come.
 */
val updateSentences = listOf(
    trKey("Couldn't reach the update server. Check the connection, then try again."),
    trKey("The update didn't download. Check the connection, then try again."),
    trKey("Android didn't install the update."),
    trKey("Android couldn't start the install. Try again."),
    trKey("This phone doesn't let Harbor update itself. Get the new version in the phone's web browser and install it from there."),
    trKey("In the phone's web browser, open github.com/Xhadou/Harbor/releases and install the newest Harbor .apk."),
)

/** "24.3 MB", as a download's size is said. */
fun megabytes(bytes: Long): String = String.format(java.util.Locale.getDefault(), "%.1f MB", bytes / 1_000_000.0)
