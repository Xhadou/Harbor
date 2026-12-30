package app.harbor.phone.pages.sources

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.debrid.DebridDesk
import app.harbor.core.picker.SourcePick
import app.harbor.core.picker.StreamChoices
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.SettingsOpening
import app.harbor.phone.base.Way
import app.harbor.phone.look.GlassButton
import app.harbor.phone.look.Line
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.OverPage
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.settings.AddonMark
import app.harbor.phone.pages.settings.Setup
import app.harbor.phone.pages.settings.SetupPage
import app.harbor.phone.sources.LocalSources
import app.harbor.phone.sources.PickerWords
import app.harbor.phone.sources.SourceCenter
import app.harbor.phone.sources.SourceFinder
import app.harbor.phone.sources.isFilm
import app.harbor.tv.AddonManager
import app.harbor.tv.DirectoryAddon
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** From the sheet of sources to a page of Settings, which is a sheet as well: one goes before the other comes. */
private fun SourceCenter.leaveSources(way: Way, to: String) {
    way.sources = null
    scope.launch { delay(450); way.settings = SettingsOpening(to) }
}

/** Over the list: why the source pressed last can't be opened or saved. */
@Composable
internal fun PickNote(trouble: String?, refused: String?) {
    val center = LocalSources.current ?: return
    val way = LocalWay.current
    if (trouble == null) return SourceNote(refused ?: return)
    // The Mac's words lead to its own engine, which a phone doesn't have.
    SourceNote(PickerWords.trouble(trouble), action = if (trouble == "direct-torrent-disabled" && center.canOpenSettings) tr("Set up a debrid") else null) { center.leaveSources(way, "streaming") }
}

@Composable
internal fun ServiceNote(fault: DebridDesk.Trouble) =
    SourceNote(fault.words, tr("Some of your cached sources may be missing from this list. This is a debrid-side issue, not a problem with your subscription."))

/** Under the list: the addons that didn't answer. */
@Composable
internal fun FailuresNote(finder: SourceFinder) {
    val all = finder.desk.failures
    Box(Modifier.padding(top = 20.dp)) {
        SourceNote(if (all.size == 1) tr("A source couldn't be reached") else tr("{n} sources couldn't be reached", "n" to all.size), PickerWords.said(all), tr("Try again")) { finder.turn += 1 }
    }
}

@Composable
private fun SourceNote(title: String, text: String? = null, action: String? = null, go: () -> Unit = {}) = Column(
    Modifier.padding(horizontal = Theme.inset).padding(bottom = 20.dp).fillMaxWidth().background(groupTint, groupShape(true, true)).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(4.dp),
) {
    Text(title, style = Type.subheadline.semibold)
    if (text != null) Text(text, color = Theme.inkMuted, style = Type.footnote)
    if (action != null) WordButton(action, strong = true, go = go)
}

/** Nothing to list, and why. */
@Composable
internal fun SourcesNone(finder: SourceFinder) {
    val center = LocalSources.current ?: return
    val way = LocalWay.current
    val desk = finder.desk
    val found = desk.found
    val level = center.word("streamFilterLevel")
    val off = desk.safety == StreamChoices.Safety.off || level == "off"
    val refused = center.host.addonsRefused
    val at = Modifier.heightIn(min = halfRoom() - 70.dp)
    when {
        // Everything there is was filtered away.
        finder.state.all.isNotEmpty() -> Nothing("line.3.horizontal.decrease", tr("No sources found"), at, action = tr("Clear filters")) { finder.clearFilters() }
        desk.asked > 0 && desk.failures.size == desk.asked -> Nothing("wifi.exclamationmark", tr("No source returned a stream"), at, PickerWords.said(desk.failures), tr("Try again")) { finder.turn += 1 }
        center.findsNothing && center.canOpenSettings && refused != null -> Nothing("lock", tr("No sources found"), at, refused, tr("Switch profile")) { way.sources = null; center.host.switchProfile() }
        found.raw == 0 -> Nothing(
            "magnifyingglass", tr("No sources found"), at,
            if (desk.asked == 0) null else if (desk.asked == 1) tr("Harbor queried 1 addon and got nothing back") else tr("Harbor queried {n} addons and got nothing back", "n" to desk.asked), tr("Try again"),
        ) { finder.turn += 1 }
        SourcePick.stillInCinemas(daysOut(finder), found.dropped, found.raw) -> Nothing(
            "calendar", tr("Not out yet"), at, tr("No clean release has surfaced yet. This may be too new. Harbor's filters dropped everything that came back as wrong-movie noise."),
            if (off) null else tr("Show everything anyway"),
        ) { finder.loosen(StreamChoices.Safety.off) }
        // Nothing suspicious: torrents, and no service to play them from.
        found.dropped.isEmpty() -> Nothing(
            "key", tr("No sources found"), at,
            tr("No playable streams turned up, and no debrid is configured. Real-Debrid, TorBox, AllDebrid, Premiumize, or Debrid-Link will unlock raw torrent results. Some addons bake debrid in (Sootio, Comet/ElfHosted, MediaFusion/ElfHosted) and play without your own keys."),
            if (center.canOpenSettings) tr("Set up a debrid") else null,
        ) { center.leaveSources(way, "streaming") }
        else -> Nothing(
            "line.3.horizontal.decrease", if (found.raw == 1) tr("1 source · 0 made it through") else tr("{n} sources · 0 made it through", "n" to found.raw), at,
            tr("Harbor blocks suspicious files and mismatched releases by default. For older shows and unusual titles this is sometimes too tight."), if (off) null else tr("Search wider"),
        ) { finder.loosen(if (desk.safety == StreamChoices.Safety.balanced || level == "balanced") StreamChoices.Safety.off else StreamChoices.Safety.balanced) }
    }
}

private fun daysOut(finder: SourceFinder): Double? {
    if (!finder.request.title.isFilm) return null
    val day = finder.meta?.released?.take(10)?.let { runCatching { LocalDate.parse(it).atStartOfDay().toInstant(ZoneOffset.UTC) }.getOrNull() } ?: return null
    return (Instant.now().toEpochMilli() - day.toEpochMilli()) / 86_400_000.0
}

/** The first Play with nowhere to look: it offers addons that find sources, and then carries on. */
@Composable
internal fun AddSource(finder: SourceFinder) {
    val center = LocalSources.current ?: return
    val way = LocalWay.current
    val scope = rememberCoroutineScope()
    var link by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    val parts = LocalApp.current
    var offers by remember { mutableStateOf(emptyList<DirectoryAddon>()) }
    /** The address of the one of them being added. */
    var adding by remember { mutableStateOf<String?>(null) }
    var setup by remember { mutableStateOf<Setup?>(null) }
    LaunchedEffect(center) { offers = center.host.offers() }

    fun add(address: String, offered: Boolean) {
        if (busy || address.isBlank()) return
        busy = true; note = null; adding = address.takeIf { offered }
        scope.launch {
            try {
                val (added, words) = center.host.addSource(address)
                if (added && !offered) link = ""
                note = words
            } finally { busy = false; adding = null }
        }
    }

    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).imePadding().padding(horizontal = Theme.inset).padding(top = 8.dp), Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(tr("Add a streaming source"), Modifier.semantics { heading() }, style = Type.title3.bold)
            Text(tr("Harbor has no streaming source to ask yet. Add one to play this."), color = Theme.inkMuted, style = Type.subheadline)
        }
        // They come in over the rest, which is there from the start and works without them.
        val spec = Motion.quick.here<Float>()
        AnimatedVisibility(offers.isNotEmpty(), enter = fadeIn(spec) + expandVertically(Motion.quick.here()), exit = fadeOut(spec) + shrinkVertically(Motion.quick.here())) {
            Column(Modifier.clip(groupShape(true, true)).background(groupTint)) {
                offers.forEach { a ->
                    val options = AddonManager.configurable(a.descriptor) && parts != null
                    Line(
                        a.name, enabled = !busy || adding == a.url, busy = adding == a.url, lines = if (bigText) 3 else 1, start = { AddonMark(a.descriptor, 36.dp) },
                        end = { Text(if (options) tr("Set up") else tr("Add"), color = Theme.inkMuted, style = Type.body) },
                    ) { if (options) setup = Setup(a.url, a.name, null) else add(a.url, offered = true) }
                }
            }
        }
        Text(tr("Or paste an addon's link"), Modifier.semantics { heading() }, style = Type.headline)
        val label = tr("Addon link")
        BasicTextField(
            link, { link = it; note = null }, Modifier.fillMaxWidth().semantics { contentDescription = label }, enabled = !busy, singleLine = true,
            textStyle = Type.body.copy(color = Theme.ink), cursorBrush = SolidColor(Theme.ink),
            keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = KeyboardType.Uri, imeAction = ImeAction.Done), keyboardActions = KeyboardActions { add(link, offered = false) },
        ) { field ->
            Box(Modifier.background(groupTint, groupShape(true, true)).heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 12.dp), Alignment.CenterStart) {
                if (link.isEmpty()) Text("https://…/manifest.json", color = Theme.inkSubtle, style = Type.body, maxLines = 1, overflow = TextOverflow.Ellipsis)
                field()
            }
        }
        Text(note ?: tr("Paste the link from an addon's page; a stremio:// link works too."), color = if (note != null) Theme.danger else Theme.inkMuted, style = Type.footnote)
        val typed = busy && adding == null
        MainButton(if (typed) tr("Adding…") else tr("Add"), busy = typed, enabled = link.isNotBlank() && adding == null) { add(link, offered = false) }
        GlassButton(tr("Browse addons"), Modifier.fillMaxWidth()) { center.leaveSources(way, "addons") }
        Box(Modifier.height(LocalBarRoom.current))
    }
    if (parts != null) setup?.let { s -> OverPage({ setup = null }) { SetupPage(parts, s) { setup = null } } }
}
