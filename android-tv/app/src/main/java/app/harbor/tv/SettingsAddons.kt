package app.harbor.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonObject

/** Addons & sources: where titles and sources come from, and which sources come first. */
@Composable
internal fun AddonsPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    val addons = model.addonCollection
    LaunchedEffect(model.active?.syncId) { addons.load() }
    val key = at?.key
    when {
        key == null -> AddonsTop(model, nav)
        key == "installed" -> InstalledPage(addons, nav)
        key.startsWith("addon:") -> AddonPage(addons, addons.follow(key.removePrefix("addon:")), nav)
        key.startsWith("configure:") -> ConfigurePage(model, addons.follow(key.removePrefix("configure:")), nav)
        key == "add" -> AddPage(addons, nav)
        key == "catalogue" -> CataloguePage(addons, nav)
        key.startsWith("setup:") -> SetupPage(model, key.removePrefix("setup:"), nav)
        key == "by-address" -> ByAddressPage(model, nav)
        key == "sources" -> SourcesPage(model)
        else -> GonePage(nav)
    }
}

@Composable
private fun AddonsTop(model: AppModel, nav: SettingsNav) {
    val addons = model.addonCollection
    PageRow("Installed", "Their order, their options, and removing one", addons.all?.size?.toString(), nav, SettingsStep("installed", "Installed"))
    PageRow("Add an addon", "From Stremio's catalogue, or by its address", null, nav, SettingsStep("add", "Add an addon"))
    PageRow("Sources", "Which come first, and which are left out", model.tvSettings.sources.quality.label, nav, SettingsStep("sources", "Sources"))
    ToggleRow("Addon names", "Beside a row of titles: which addon it comes from", model.addonNames) { model.setAddonNames(it) }
    SaveNote(model)
    SettingsNote(
        if (addons.stremio) "This profile's addons come from its Stremio account, on every device."
        else "Harbor keeps this profile's addons, on every device signed in to your Harbor account.",
    )
}

/** The row that holds the focus while a page's rows are on their way. */
private const val WAIT = "wait"

/** Where a page's rows will be, while they are read. Pressing it does nothing until they come. */
@Composable
private fun Waiting(text: String) = SettingRow(text, "", null, key = WAIT) {}

/**
 * When a page's rows change under the focus (they arrive, or reading them starts again), the focus
 * moves from the row that waited to [first]: it had nowhere else to go when that row left. Only
 * if it was there; a focus elsewhere stays.
 */
@Composable
private fun HandFocus(first: String?) {
    if (LocalSettingsInert.current || first == null) return
    val rows = LocalSettingsRows.current ?: return
    LaunchedEffect(first) {
        if (rows.returns[Place.Settings] != "${rows.pageId}|$WAIT") return@LaunchedEffect
        repeat(20) {
            if (rows.byKey[first]?.let { r -> runCatching { r.requestFocus() }.isSuccess } == true) return@LaunchedEffect
            kotlinx.coroutines.delay(50)
        }
    }
}

/** What the last change came to, at the foot of the page, fading in and out. */
@Composable
private fun Notice(addons: AddonCollection) = SoftSwap(addons.notice) { text -> if (text != null) SettingsNote(text) }

@Composable
private fun InstalledPage(addons: AddonCollection, nav: SettingsNav) {
    val list = addons.list
    SoftSwap(if (list != null) 2 else if (addons.unreadable) 1 else 0) { state ->
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            when (state) {
                0 -> { Waiting("Reading your addons…"); HandFocus(WAIT) }
                1 -> {
                    SettingRow("Try again", "Your addons couldn't be read", null, key = WAIT) { addons.load(fresh = true) }
                    HandFocus(WAIT)
                }
                else -> {
                    val shown = addons.all.orEmpty()
                    SettingsNote(if (shown.isEmpty()) "None yet. Addons bring sources, subtitles and more titles." else "Harbor asks them in this order, and their sources and rows follow it.")
                    shown.forEach { a ->
                        val url = AddonManager.urlOf(a) ?: return@forEach
                        val name = AddonManager.nameOf(a)
                        PageRow(name, if (a in addons.here) "On this TV only" else AddonManager.gives(a), null, nav, SettingsStep("addon:$url", name), key = "addon:$url")
                    }
                    // Something to stand on: without it the remote would fall out of the page.
                    if (shown.isEmpty()) PageRow("Add an addon", "From Stremio's catalogue, or by its address", null, nav, SettingsStep("add", "Add an addon"), key = "add")
                    HandFocus(shown.firstNotNullOfOrNull { AddonManager.urlOf(it) }?.let { "addon:$it" } ?: "add")
                    Notice(addons)
                }
            }
        }
    }
}

@Composable
private fun AddonPage(addons: AddonCollection, url: String, nav: SettingsNav) {
    val list = addons.all ?: return Waiting("Reading your addons…")
    val i = list.indexOfFirst { AddonManager.urlOf(it) == url }
    if (i < 0) {
        // Removed, here or on another device: back to the list.
        if (addons.working == null) GonePage(nav)
        return
    }
    val a = list[i]
    val here = a in addons.here
    HandFocus(if (!here) "up" else if (AddonManager.configurable(a)) "configure" else "remove")
    val name = AddonManager.nameOf(a)
    val twice = rememberTwice()
    if (here) SettingsNote("Only on this TV for now. It goes to your Harbor account as soon as that can be saved.")
    else {
        SoftSwap("${i + 1} of ${list.size}") { SettingsNote("$it in the order Harbor asks addons") }
        SettingRow("Move up", "Asked sooner, its sources higher in the list", null, key = "up") { addons.move(url, -1) }
        SettingRow("Move down", "Asked later, its sources lower in the list", null, key = "down") { addons.move(url, 1) }
    }
    if (AddonManager.configurable(a)) {
        PageRow("Set up its options", "On the addon's own page, with your phone", null, nav, SettingsStep("configure:$url", "Options"), key = "configure")
    }
    if (addons.stremio && AddonManager.isProtected(a)) SettingRow("Remove", "Stremio keeps this addon", null, key = "remove", onClick = null)
    else SettingRow(twice.label("remove", "Remove"), if (here) "From this TV" else if (addons.stremio) "From this Stremio account, on every device" else "From this profile, on every device", null, key = "remove") {
        twice.press("remove") { addons.remove(url, name) }
    }
    Notice(addons)
}

/** Text for an addon's options: where to set them, and the address that comes back. */
internal fun optionsAsk(title: String, hint: String, page: String) = TextAsk(
    title = title, hint = hint,
    fields = listOf(AskField("url", "The address it gives you")),
    // The phone page shows the address at the end of this line as a link.
    help = "Its options page: $page",
)

/** For one that isn't installed: its address, as others hand it out, holds nobody's key. */
internal fun firstOptionsAsk(name: String, hint: String, url: String) =
    optionsAsk("Set up $name", hint, AddonManager.optionsPage(url) ?: AddonManager.configurePage(url))

/** For any addon, by its address. */
internal fun addressAsk() = TextAsk(
    "Add by address",
    "An addon's address ends in manifest.json, or starts with stremio://. Addons like Torrentio carry their options, and any debrid key, in it.",
    listOf(AskField("url", "Address")),
)

@Composable
private fun ConfigurePage(model: AppModel, url: String, nav: SettingsNav) {
    val addons = model.addonCollection
    val a = addons.all?.firstOrNull { AddonManager.urlOf(it) == url } ?: return GonePage(nav)
    val name = AddonManager.nameOf(a)
    // Where that page is takes the directory a moment to say.
    var page by remember(url) { mutableStateOf<String?>(null) }
    LaunchedEffect(url) { page = withTimeoutOrNull(4_000) { model.addonDirectory.optionsPage(a) } ?: AddonManager.configurePage(url) }
    SoftSwap(page) { at ->
        if (at == null) Column { Waiting("Finding its options page…"); HandFocus(WAIT) }
        else Column {
            val ask = remember(at) {
                optionsAsk("Set up $name", "Open its options page on your phone, choose them, then send the address it gives you. $name stays in its place.", at)
            }
            HandFocus("field:url")
            AskPage(model, ask) { answer ->
                addons.reconfigure(url, answer["url"].orEmpty())
                nav.up()
            }
        }
    }
}

@Composable
private fun AddPage(addons: AddonCollection, nav: SettingsNav) {
    // Fetched now, so it's ready by the time it's opened.
    LaunchedEffect(Unit) { addons.loadCatalog() }
    PageRow("Stremio's catalogue", "Stremio's own addons, and the community's", null, nav, SettingsStep("catalogue", "Stremio's catalogue"))
    PageRow("By address", "Paste it on your phone, or type it", null, nav, SettingsStep("by-address", "By address"))
    Notice(addons)
}

@Composable
private fun CataloguePage(addons: AddonCollection, nav: SettingsNav) {
    LaunchedEffect(Unit) { addons.loadCatalog() }
    val result = addons.catalog
    SoftSwap(when (result) { null -> 0; is CatalogResult.Failed -> 1; is CatalogResult.Loaded -> 2 }) { state ->
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            when (state) {
                0 -> { Waiting("Getting Stremio's catalogue…"); HandFocus(WAIT) }
                1 -> {
                    SettingsNote((addons.catalog as? CatalogResult.Failed)?.note.orEmpty())
                    SettingRow("Try again", "", null, key = WAIT) { addons.loadCatalog() }
                    HandFocus(WAIT)
                }
                else -> {
                    val now = addons.catalog as? CatalogResult.Loaded ?: return@Column
                    val installed = addons.all.orEmpty()
                    val installedIds = installed.mapNotNull(AddonManager::idOf).toSet()
                    // The rows come six a frame: 130 at once held the Hisense's first frame for most of a second.
                    var shown by remember(now) { mutableStateOf(12) }
                    LaunchedEffect(now) { while (shown < now.addons.size) { withFrameNanos {}; shown += 6 } }
                    val (official, community) = now.addons.take(shown).partition { it.official }
                    if (official.isNotEmpty()) SettingsHeading("Stremio's own")
                    official.forEach { CatalogueRow(it, addons, installed, installedIds, nav) }
                    if (community.isNotEmpty()) SettingsHeading("From the community")
                    community.forEach { CatalogueRow(it, addons, installed, installedIds, nav) }
                    HandFocus(now.addons.firstOrNull()?.let { "cat:${it.transportUrl}" })
                }
            }
        }
    }
}

@Composable
private fun CatalogueRow(e: CatalogAddon, addons: AddonCollection, installed: List<JsonObject>, installedIds: Set<String>, nav: SettingsNav) {
    val key = "cat:${e.transportUrl}"
    val added = e.installedIn(installedIds)
    val value = when {
        addons.working == e.transportUrl -> "Adding…"
        added -> "Added  ›"
        addons.failedAt == e.transportUrl -> "Try again"
        e.needsSetup -> "Set up  ›"
        else -> "Add"
    }
    SettingRow(e.name, e.description, value, key = key) {
        when {
            // Installed: its own page, to order, set up or remove it.
            added -> installed.firstOrNull { AddonManager.idOf(it) == e.id }?.let(AddonManager::urlOf)?.let { url ->
                nav.open(SettingsStep("addon:$url", e.name), from = key)
            }
            e.needsSetup -> nav.open(SettingsStep("setup:${e.transportUrl}", e.name), from = key)
            else -> addons.install(e)
        }
    }
}

/** An addon from the catalogue that needs its options chosen before it can be added. */
@Composable
private fun SetupPage(model: AppModel, url: String, nav: SettingsNav) {
    val addons = model.addonCollection
    val entry = (addons.catalog as? CatalogResult.Loaded)?.addons?.firstOrNull { it.transportUrl == url } ?: return GonePage(nav)
    val ask = remember(url) {
        firstOptionsAsk(entry.name, "${entry.name} needs its options chosen first. Open its options page on your phone, choose them, then send the address it gives you.", url)
    }
    AskPage(model, ask) { answer ->
        addons.install(answer["url"].orEmpty())
        nav.up()
    }
}

@Composable
private fun ByAddressPage(model: AppModel, nav: SettingsNav) {
    val ask = remember { addressAsk() }
    AskPage(model, ask) { answer ->
        model.addonCollection.install(answer["url"].orEmpty())
        nav.up()
    }
}

@Composable
private fun SourcesPage(model: AppModel) {
    val s = model.tvSettings.sources
    ChoiceRow(
        "Preferred quality", "Sources in this quality come first. Best puts the sharpest this TV plays well first.",
        PreferredQuality.entries, s.quality, { it.label },
    ) { s.chooseQuality(it) }
    ToggleRow("Hide what this TV can't play", "Leaves out torrents, and pictures this TV has no decoder for", s.hideUnplayable) { s.chooseHideUnplayable(it) }
    SettingsNote("These are for this TV, and every profile on it.")
}
