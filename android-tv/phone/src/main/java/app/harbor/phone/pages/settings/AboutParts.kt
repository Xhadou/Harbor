package app.harbor.phone.pages.settings

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.BuildConfig
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.*
import app.harbor.tv.UpdateStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private const val REPO = "https://github.com/Xhadou/Harbor"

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
