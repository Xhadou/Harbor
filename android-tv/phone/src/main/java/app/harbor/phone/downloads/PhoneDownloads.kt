package app.harbor.phone.downloads

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.downloads.DownloadCenter
import app.harbor.core.downloads.DownloadHost
import app.harbor.core.downloads.DownloadItem
import app.harbor.core.downloads.DownloadNet
import app.harbor.core.downloads.DownloadPlace
import app.harbor.core.downloads.DownloadProgress
import app.harbor.core.streams.AddonStream
import app.harbor.core.streams.ParsedStream
import app.harbor.phone.player.OpenFailure
import app.harbor.tv.Meta
import app.harbor.tv.Video
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import java.io.File

/** What the downloads ask of whoever is signed in. */
interface DownloadAccount {
    /** A torrent's link from the profile's debrid service. */
    suspend fun link(item: DownloadItem): String?
    suspend fun forgetLink(item: DownloadItem)
    /** The title's sources asked afresh with the profile's addons and services. */
    suspend fun sources(item: DownloadItem): List<AddonStream>
}

/** Whose downloads are to go. Noted until the last file is deleted: with an account gone there may be no other profile whose coming in would find them. */
class GoneOwners(private val prefs: SharedPreferences) {
    val all: Set<String> get() = prefs.getString(KEY, null)?.split('\n')?.toSet().orEmpty()

    fun add(profiles: Set<String>) = note(all + profiles)

    suspend fun forget(center: DownloadCenter) {
        val who = all
        center.forget(who)
        // What can't be read now is looked through at the next start.
        if (!center.shut) note(all - who + center.all.value.mapNotNullTo(HashSet()) { d -> d.owner?.takeIf { it in who } })
    }

    private fun note(who: Set<String>) = prefs.edit().apply { if (who.isEmpty()) remove(KEY) else putString(KEY, who.joinToString("\n")) }.apply()

    private companion object { const val KEY = "gone" }
}

/**
 * The downloads of this phone. One for the whole process, so that the job or service that keeps it running and the
 * pages see the same. All of it is called on the main thread.
 */
class PhoneDownloads private constructor(private val context: Context) : DownloadHost {
    private val prefs = context.getSharedPreferences("downloads", Context.MODE_PRIVATE)
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** Null until somebody is signed in and the app has been opened since it started. */
    private var account: DownloadAccount? = null

    /** What the player is asked to do with a saved film; set by whoever has the player. */
    var play: ((DownloadItem, fromStart: Boolean) -> Unit)? = null
    /** Where a saved film was left, or 0. */
    var leftAt: (DownloadItem) -> Long = { 0 }
    override var playing: String? = null

    // Kept, so that what was under way goes on after a restart before anybody opened the app.
    override var owner: String? = prefs.getString(OWNER, null)
        private set
    override val place = DownloadPlace(File(context.filesDir, "downloads"))
    override val way = MutableStateFlow(DownloadNet.Way.none)

    var usesMobileData by mutableStateOf(DownloadNet.mayUseMobileData(prefs.getString(DownloadNet.MOBILE_KEY, null)))
        private set
    @Volatile private var mobile = usesMobileData

    override val fetcher = OkHttpFetcher({ way.value }, { mobile }, { it.usableSpace })

    override fun free(): Long = place.folder.apply { mkdirs() }.usableSpace

    override suspend fun address(item: DownloadItem, headers: Map<String, String>): Pair<String, Map<String, String>> {
        if (item.source.infoHash == null || item.source.url != null) return super.address(item, headers)
        // Without an account at hand it waits for the app to be opened, rather than fail.
        val account = account ?: throw CancellationException()
        return (account.link(item) ?: throw DownloadCenter.Trouble.NoSource()) to headers
    }

    override suspend fun forgetLink(item: DownloadItem) {
        (account ?: throw CancellationException()).forgetLink(item)
    }

    override suspend fun sources(item: DownloadItem): List<AddonStream> = (account ?: throw CancellationException()).sources(item)

    override fun words(error: Throwable): String = (error as? OpenFailure)?.words ?: super.words(error)

    override fun show(progress: DownloadProgress?) = DownloadNotice.update(context)

    val center = DownloadCenter(this, scope)
    private val gone = GoneOwners(prefs)

    /** What lies here, whole or in part, with what an unreadable list left behind. */
    val used: Long
        get() = center.items().sumOf { if (it.status == DownloadItem.Status.done) it.bytes else it.received } + place.left(center.all.value).sumOf { it.bytes }

    init {
        watchNetwork()
        // Whatever begins one, the process is to be kept running for it.
        if (gone.all.isNotEmpty()) scope.launch { gone.forget(center) }
        scope.launch { center.all.map { busy }.distinctUntilChanged().collect { if (it) wake() } }
    }

    /** Something is to be fetched for whoever is on. */
    val busy: Boolean get() = center.all.value.any { it.status == DownloadItem.Status.downloading && it.owner == owner }

    /** Said at the start and whenever the account or profile changes. `owner` is null for a child. */
    suspend fun follow(account: DownloadAccount?, owner: String?, signedIn: Boolean, roster: Set<String>) {
        this.account = account
        this.owner = if (signedIn) owner else null
        prefs.edit().putString(OWNER, this.owner).apply()
        // Another profile's downloads rest until it is on again.
        center.follow(signedIn, roster)
        wake()
    }

    /** Removed profiles, or a deleted account's: what they saved goes with them, though Harbor is ended on the way. */
    fun willForget(profiles: Set<String>) = gone.add(profiles)
    suspend fun forgetGone() = gone.forget(center)

    /** By the job or service: goes on with what waits, with or without the app open. */
    suspend fun goOn() {
        if (owner != null) center.follow(true, emptySet())
    }

    /** Saves a source; else why it can't be. `askNotifications`: see `ask`. */
    fun save(title: Meta, video: Video?, videoId: String, source: ParsedStream, askNotifications: () -> Unit): String? {
        center.save(title, video, videoId, source)?.let { return it }
        ask(askNotifications)
        return null
    }

    /** Calls `askNotifications` with the first download, where Android wants to be asked. */
    fun ask(askNotifications: () -> Unit) {
        if (Build.VERSION.SDK_INT >= 33 && !prefs.getBoolean(ASKED, false) &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            prefs.edit().putBoolean(ASKED, true).apply()
            askNotifications()
        }
    }

    /** Keeps the process running while something comes. */
    fun wake() = DownloadRunner.start(context, this)

    fun setMobileData(on: Boolean) {
        usesMobileData = on
        mobile = on
        prefs.edit().putString(DownloadNet.MOBILE_KEY, on.toString()).apply()
        DownloadRunner.restart(context, this)
    }

    @SuppressLint("MissingPermission")
    private fun watchNetwork() {
        val net = context.getSystemService(ConnectivityManager::class.java) ?: return
        fun take(c: NetworkCapabilities?) {
            way.value = when {
                c?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) != true -> DownloadNet.Way.none
                c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) -> DownloadNet.Way.wifi
                else -> DownloadNet.Way.mobile
            }
        }
        take(net.activeNetwork?.let(net::getNetworkCapabilities))
        net.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, c: NetworkCapabilities) = take(c)
            override fun onLost(network: Network) = take(null)
        })
    }

    companion object {
        private const val OWNER = "owner"
        private const val ASKED = "askedNotifications"

        // The application's context, which lives as long as the process.
        @SuppressLint("StaticFieldLeak")
        private var one: PhoneDownloads? = null

        fun get(context: Context): PhoneDownloads = one ?: PhoneDownloads(context.applicationContext).also { one = it }
    }
}
