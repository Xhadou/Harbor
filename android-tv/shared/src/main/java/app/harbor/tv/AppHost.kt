package app.harbor.tv

import android.app.Application
import android.content.SharedPreferences

/** What differs between the apps that share [AppModel]: what they are called, what they stand on, and what only one of them has. */
interface AppHost {
    /** The app's name in the account's list of devices, before its version. */
    val appName: String
    /** What that list calls the device until someone renames it. */
    val deviceName: String
    /** The device in a sentence: "this TV". */
    val thisDevice: String
    /** Where new versions of the app come from; null for one that doesn't update itself. */
    val releases: ReleaseChannel?
    /** The app opens with an intro. Home isn't read again until that has gone. */
    val hasIntro: Boolean
    /** Continue Watching where the device's own home screen shows it; empty takes it off. */
    fun publishContinue(items: List<LibItem>)
    val storage: SecretStore
    /**
     * Keeps every sign-in on the account here, also those the app has no use for, so that they go along
     * with the primary role. Only for an app whose [storage] is encrypted.
     */
    val keepsEverySignin: Boolean get() = false
    /** Where the last Home of each profile is kept, to open on; null for an app that keeps its own. */
    fun homeFolder(app: Application): java.io.File? = null
}

/** Where the account, its keys and the choices made on the device are kept. */
fun interface SecretStore {
    fun preferences(app: Application): SharedPreferences
}

/**
 * The app's own releases among all of the fork's. [tag] matches a whole tag and its three groups are
 * the version, [asset] matches the name of the file to install. [filePrefix] is the downloaded
 * file's name before the version, [installAction] the broadcast Android answers an install with.
 * [ownPackageOnly]: Android is told to install nothing but a new version of this app.
 */
data class ReleaseChannel(val tag: Regex, val asset: Regex, val filePrefix: String, val installAction: String, val ownPackageOnly: Boolean = false)

/** "this TV" where a sentence starts with it, and as "the TV". */
internal val AppHost.thisDeviceFirst: String get() = thisDevice.replaceFirstChar { it.uppercase() }
internal val AppHost.theDevice: String get() = "the " + thisDevice.removePrefix("this ")
