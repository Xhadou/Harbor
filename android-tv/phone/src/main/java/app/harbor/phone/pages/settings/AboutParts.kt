package app.harbor.phone.pages.settings

import android.content.Context
import android.text.format.Formatter
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.BuildConfig
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.Page
import app.harbor.phone.base.PhoneTab
import app.harbor.phone.base.lastingScope
import app.harbor.phone.downloads.PhoneDownloads
import app.harbor.phone.look.*
import app.harbor.tv.UpdateStatus
import coil.imageLoader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

private const val REPO = "https://github.com/Xhadou/Harbor"

/** What was made on the way, besides the pictures and an update's download. */
private fun temporary(context: Context): List<File> = context.cacheDir.listFiles().orEmpty().filter { it.name != "pictures" && it.name != "updates" }

private fun bytes(files: List<File>): Long = files.sumOf { f -> f.walkBottomUp().filter { it.isFile }.sumOf { it.length() } }

/** What is kept on this phone: downloads have their own page, the rest is made again as it is needed. */
@Composable
internal fun StoragePage() {
    val context = LocalContext.current
    val way = LocalWay.current
    val scope = lastingScope()
    val downloads = remember { PhoneDownloads.get(context) }
    val all by downloads.center.all.collectAsState()
    var sizes by remember { mutableStateOf<Pair<Long, Long>?>(null) }
    suspend fun measure() { sizes = withContext(Dispatchers.IO) { (context.imageLoader.diskCache?.size ?: 0L) to bytes(temporary(context)) } }
    LaunchedEffect(Unit) { measure() }
    fun size(n: Long) = Formatter.formatShortFileSize(context, n)

    SetPage(tr("Downloads and storage")) {
        SetGroup {
            SetLine(tr("Downloads"), now = remember(all) { size(downloads.center.bytes) }, opens = true) { way.turn(PhoneTab.Library, Page.Downloads) }
            SetBetween()
            SetSwitch(tr("Use mobile data"), downloads.usesMobileData) { downloads.setMobileData(it) }
        }
        SetGroup(tr("Cache")) {
            SetLine(tr("Poster thumbnails"), now = sizes?.let { size(it.first) })
            SetBetween()
            SetLine(tr("Temporary files"), now = sizes?.let { size(it.second) })
        }
        SetGroup(foot = tr("Safe to clear anytime. Nothing here touches your watch history, library, themes, or sign-ins.")) {
            SetLine(tr("Clear cache"), danger = true, enabled = sizes != Pair(0L, 0L)) {
                Says.ask(Question(tr("Clear cache"), tr("Posters and lists are fetched again as you browse."), tr("Clear"), danger = true) {
                    // On its own: leaving the page must not stop it half way.
                    scope.launch {
                        val ok = withContext(Dispatchers.IO) {
                            context.imageLoader.diskCache?.clear()
                            temporary(context).map { it.deleteRecursively() }.all { it }
                        }
                        context.imageLoader.memoryCache?.clear()
                        measure()
                        if (ok) Says.say(tr("Cleared"), "checkmark") else Says.say(tr("Could not clear this cache. Try again."), "exclamationmark.triangle")
                    }
                })
            }
        }
    }
}

@Composable
internal fun AboutPage() {
    val nav = LocalSettingsNav.current
    val app = LocalApp.current?.app
    SetPage(tr("About")) {
        UpdateLine()
        SetGroup {
            SetLine(tr("Version"), now = BuildConfig.VERSION_NAME)
            if (app != null) {
                SetBetween()
                val says = if (app.updateChecking) tr("Checking…")
                else if (app.updateChecked) tr("Harbor {version} is the newest", "version" to app.version)
                else (app.updateStatus as? UpdateStatus.Failed)?.takeIf { app.update == null }?.let { tr(it.message) }
                SetLine(tr("Check for updates"), says, busy = app.updateChecking) { app.checkUpdateNow() }
            }
        }
        SetGroup {
            SetWeb(tr("Terms of Use"), "$REPO/blob/HEAD/TERMS.md")
            SetBetween()
            SetWeb(tr("Privacy Policy"), "$REPO/blob/HEAD/PRIVACY.md")
            SetBetween()
            SetWeb(tr("Source code"), REPO)
            SetBetween()
            SetLine(tr("Acknowledgements"), opens = true) { nav.push(Stop.Credits) }
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            SetFoot(tr("Independence"))
            SetFoot(tr("Harbor is an independent client. It is not affiliated with, endorsed by, or sponsored by Stremio, or by any company, addon author, or trademark holder referenced in this application. All trademarks are the property of their respective owners."))
            SetFoot(tr("Harbor hosts no media and indexes no media. The sources and addons available to you are the ones you choose to configure, and their use is subject to the laws of your jurisdiction and the terms of the services concerned."))
        }
    }
}

/**
 * The terms of what goes into the APK, written there by the build (LicenceNotices): "licences/00 About Harbor.txt"
 * and the like, listed in the order of their numbers.
 */
private const val LICENCES = "licences"

private fun licenceTitle(file: String) = file.substringAfter(' ').removeSuffix(".txt")

/** Whose data, services and code Harbor uses on a phone. */
@Composable
internal fun CreditsPage() {
    val context = LocalContext.current
    val nav = LocalSettingsNav.current
    val files = remember { context.assets.list(LICENCES).orEmpty().sorted() }
    SetPage(tr("Acknowledgements")) {
        if (files.isNotEmpty()) SetGroup {
            files.forEachIndexed { i, f ->
                if (i > 0) SetBetween()
                SetLine(licenceTitle(f), opens = true) { nav.push(Stop.Licence(f)) }
            }
        }
        for (shelf in creditShelves) SetGroup(tr(shelf.title), shelf.about?.let { tr(it) }) {
            shelf.all.forEachIndexed { i, c ->
                if (i > 0) SetBetween()
                SetWeb(c.name, c.page, askedCredits[c.name] ?: c.about?.let { tr(it) })
            }
        }
    }
}

@Composable
internal fun LicencePage(file: String) {
    val context = LocalContext.current
    var paragraphs by remember(file) { mutableStateOf(emptyList<String>()) }
    LaunchedEffect(file) {
        paragraphs = withContext(Dispatchers.IO) {
            runCatching { context.assets.open("$LICENCES/$file").bufferedReader().use { it.readText() } }.getOrDefault("")
                .split(Regex("\\n[ \\t\\f]*\\n")).filter { it.isNotBlank() }
        }
    }
    SetPage(licenceTitle(file), scrolls = false) {
        LazyColumn(
            Modifier.fillMaxWidth().weight(1f).padding(horizontal = Theme.inset), verticalArrangement = Arrangement.spacedBy(14.dp),
            contentPadding = PaddingValues(bottom = LocalBarRoom.current + 24.dp),
        ) { items(paragraphs) { Text(it, color = Theme.inkMuted, style = Type.footnote) } }
    }
}
