package app.harbor.tv

import android.app.Application
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import java.io.File

/** Harbor on a TV. [publish] puts Continue Watching on the launcher's Play Next row ([PlayNext]). */
class TvHost(private val publish: suspend (List<LibItem>) -> Unit) : AppHost {
    override val appName = "Harbor TV"
    override val deviceName = "Android TV"
    override val thisDevice = "this TV"
    /**
     * TV builds are released on the fork as `tv-v1.2.3` with the APK attached. The Mac's updater only reads
     * `v1.2.3`, and upstream's release workflow only starts on `v*`, so neither picks these up.
     */
    override val releases = ReleaseChannel(
        tag = Regex("^tv-v(\\d+)\\.(\\d+)\\.(\\d+)$"), asset = Regex(".*\\.apk", RegexOption.IGNORE_CASE),
        filePrefix = "harbor-tv-", installAction = "app.harbor.tv.INSTALL_STATUS",
    )
    override val hasIntro = true
    override val storage = SecretStore { it.getSharedPreferences("harbor", 0) }
    override fun homeFolder(app: Application) = File(app.cacheDir, "home")

    // One after another: a row emptied for a child must not be filled again by a list asked for before.
    private val rows = Channel<List<LibItem>>(Channel.UNLIMITED)
    init { CoroutineScope(SupervisorJob() + Dispatchers.Default).launch { for (items in rows) publish(items) } }
    override fun publishContinue(items: List<LibItem>) { rows.trySend(items) }
}
