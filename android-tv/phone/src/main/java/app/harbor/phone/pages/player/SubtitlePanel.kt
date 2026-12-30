package app.harbor.phone.pages.player

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.subtitles.SubtitleDesk
import app.harbor.core.subtitles.SubtitleLine
import app.harbor.phone.player.delayText
import app.harbor.tv.langKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

/** What stands in the panel: the list, or one of the ways on from it. */
internal enum class SubtitlePane { List, Search, Second, Look }

/**
 * Everything about subtitles beside the film (PlayerPanel.swift, `SubtitleList`): off, the languages asked for with
 * all there is of them, the others folded, and under them the ways to more.
 */
@Composable
fun SubtitlePanel(desk: SubtitleDesk, player: SubtitlePlayer, kid: Boolean, close: () -> Unit) {
    var pane by remember { mutableStateOf(SubtitlePane.List) }
    val back = { pane = SubtitlePane.List }
    BackHandler(pane != SubtitlePane.List, back)
    Column(Modifier.fillMaxSize()) {
        when (pane) {
            SubtitlePane.List -> Tracks(desk, player, kid, close) { pane = it }
            SubtitlePane.Search -> SubtitleSearchPane(desk, player, back, close)
            SubtitlePane.Second -> SecondPane(desk, back, close)
            SubtitlePane.Look -> LookPane(player, back, close)
        }
    }
}

@Composable
private fun ColumnScope.Tracks(desk: SubtitleDesk, player: SubtitlePlayer, kid: Boolean, close: () -> Unit, open: (SubtitlePane) -> Unit) {
    val finder = desk.finder
    val state by finder.state.collectAsState()
    var unfolded by remember { mutableStateOf(setOf<String>()) }
    val tracks = player.tracks
    val made = SubtitleLine.all(tracks, state.found, state.files, ::spoken)
    val all = if (kid) made.filter { it.track != null } else made
    val on = tracks.firstOrNull { it.selected }
    val by = all.filter { !it.offer }.groupBy { it.lang }
    val shown = all.firstOrNull { it.track?.selected == true }?.lang
    val first = (listOfNotNull(shown) + finder.langs.map(::langKey)).distinct().filter { it in by }
    val rest = (by.keys - first.toSet()).sortedBy(::spoken)

    PanelHead(tr("Subtitles"), close = close) {
        if (state.searching) Box(Modifier.padding(end = 6.dp)) { Turning(20.dp) }
    }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult player.aside(false)
        scope.launch {
            try {
                val file = withContext(Dispatchers.IO) { readDocument(context, uri) }
                if (file == null) player.say(tr("Couldn't load that subtitle file. Try another.")) else desk.load(file.first, file.second)
            } finally {
                player.aside(false)
            }
        }
    }
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 10.dp)) {
        PanelLine(tr("Off"), on = on == null) { desk.choose(null) }

        @Composable
        fun line(l: SubtitleLine, over: String? = null) {
            val url = l.found?.url
            val busy = url != null && (state.fetching == url || url in state.translating)
            val detail = (listOf(if (over == null) l.detail else l.title) + l.tags).filter { it.isNotEmpty() }.joinToString(" · ")
            PanelLine(over ?: l.title, detail, on = l.track?.selected == true, busy = busy) {
                val t = l.track
                if (t != null) desk.choose(t) else l.found?.let(desk::use)
            }
        }

        /** A handful at once; a language can have hundreds. */
        @Composable
        fun lines(l: String) {
            val of = by[l].orEmpty()
            val many = if ("$l+" in unfolded) of.size else 6
            of.take(many).forEach { line(it) }
            if (of.size > many) PanelMore(tr("Load more")) { unfolded = unfolded + "$l+" }
        }

        SubtitleLine.better(all)?.let { line(it, tr("Better match")) }
        first.forEach { PanelHeading(spoken(it)); lines(it) }
        if (rest.isNotEmpty()) {
            PanelHeading(tr("All languages"))
            rest.forEach { l ->
                val opened = l in unfolded
                Row(
                    Modifier.fillMaxWidth().pressed(to = 0.98f) { unfolded = if (opened) unfolded - l else unfolded + l }.heightIn(min = 48.dp).padding(start = 48.dp, end = 20.dp),
                    Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
                ) {
                    Text(spoken(l), Modifier.weight(1f), style = words(16))
                    Text(by[l].orEmpty().size.toString(), style = words(15), color = Muted)
                    Icon(if (opened) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, Modifier.size(20.dp), Muted)
                }
                if (opened) lines(l)
            }
        }
        if (all.isEmpty()) PanelWords(if (state.searching) tr("Looking for subtitles…") else tr("No subtitles"), busy = state.searching)
        if (!kid) {
            if (!state.searching) PanelMore(tr("Search all sources again")) { finder.again() }
            state.note?.let { PanelWords(it) }
            PanelMore(tr("Find more subtitles")) { open(SubtitlePane.Search) }
            PanelMore(tr("Load file")) { player.aside(true); runCatching { pick.launch(arrayOf("*/*")) }.onFailure { player.aside(false) } }
            PanelMore(tr("Second subtitle language")) { open(SubtitlePane.Second) }
            PanelMore(tr("Subtitle appearance")) { open(SubtitlePane.Look) }
        }
    }
    if (on != null && !kid) DelayLine(tr("Subtitle sync"), player.delay, player::shift)
}

/** The other language over the film, from those found online. */
@Composable
private fun ColumnScope.SecondPane(desk: SubtitleDesk, back: () -> Unit, close: () -> Unit) {
    val state by desk.finder.state.collectAsState()
    val second by desk.second.collectAsState()
    val languages = state.found.map { langKey(it.subtitle.lang) }.distinct().filter { desk.best(it) != null }.sortedBy(::spoken)
    PanelHead(tr("Second subtitle language"), back, close)
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 10.dp)) {
        PanelLine(tr("Off"), on = second == null) { desk.chooseSecond(null) }
        languages.forEach { l -> PanelLine(spoken(l), on = second?.lang == l) { desk.chooseSecond(desk.best(l)) } }
        if (languages.isEmpty()) PanelWords(if (state.searching) tr("Looking for subtitles…") else tr("No subtitles"), busy = state.searching)
    }
}

private val lookFields = listOf(
    "subFontSize", "subBold", "subAlignX", "subMarginY", "subStyle", "subBoxOpacity", "subBoxColor", "subBorderSize",
    "subFontColor", "subBorderColor", "subOpacity", "subAssOverride", "subAssNormalizeSize",
)

/** How the words look, changed while the film shows them (Settings › Subtitles › Subtitle style). */
@Composable
private fun ColumnScope.LookPane(player: SubtitlePlayer, back: () -> Unit, close: () -> Unit) {
    val look = player.look
    fun set(key: String, value: JsonElement) = player.change(mapOf(key to value))
    fun number(key: String, value: Double) = set(key, if (value % 1.0 == 0.0) JsonPrimitive(value.toInt()) else JsonPrimitive(value))

    @Composable
    fun stepper(label: String, key: String, now: Double, range: ClosedFloatingPointRange<Double>, step: Double, says: String) =
        Stepper(label, says, { number(key, (now - step).coerceIn(range).rounded()) }, { number(key, (now + step).coerceIn(range).rounded()) })

    PanelHead(tr("Subtitle appearance"), back, close)
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 16.dp)) {
        stepper(tr("Subtitle font size"), "subFontSize", look.size, 16.0..120.0, 1.0, look.size.toInt().toString())
        PanelLine(tr("Bold text"), on = look.bold) { set("subBold", JsonPrimitive(!look.bold)) }
        PanelHeading(tr("Alignment"))
        listOf("left" to tr("Left"), "center" to tr("Center"), "right" to tr("Right")).forEach { (v, name) ->
            PanelLine(name, on = look.alignX == v) { set("subAlignX", JsonPrimitive(v)) }
        }
        stepper(tr("Distance from bottom"), "subMarginY", look.marginY, 0.0..100.0, 1.0, look.marginY.toInt().toString())
        PanelLine(tr("Move subtitles above player controls"), on = look.liftsAboveControls) { set("subLiftAboveControls", JsonPrimitive(!look.liftsAboveControls)) }
        PanelHeading(tr("Background"))
        listOf("shadow" to tr("Drop shadow"), "outline" to tr("Outline"), "box" to tr("Black bar")).forEach { (v, name) ->
            PanelLine(name, on = look.style == v) { set("subStyle", JsonPrimitive(v)) }
        }
        if (look.style == "box") stepper(tr("Background opacity"), "subBoxOpacity", look.boxOpacity, 0.2..1.0, 0.05, percent(look.boxOpacity))
        if (look.style == "outline") stepper(tr("Outline thickness"), "subBorderSize", look.borderSize, 1.0..6.0, 0.5, String.format(Locale.ROOT, "%.1f", look.borderSize))
        stepper(tr("Opacity"), "subOpacity", look.opacity, 0.2..1.0, 0.05, percent(look.opacity))
        PanelHeading(tr("Styled (ASS) subtitles"))
        // libass as it is built for Android can only change their size.
        val own = if (look.keepsOwnSize) "no" else "scale"
        listOf("no" to tr("Keep the file's look"), "scale" to tr("Match my size")).forEach { (v, name) ->
            PanelLine(name, on = own == v) { player.change(mapOf("subAssOverride" to JsonPrimitive(v), "subAssNormalizeSize" to JsonPrimitive(false))) }
        }
        PanelMore(tr("Reset subtitle style to defaults")) { player.change(lookFields.associateWith { null }) }
    }
}

private fun Double.rounded() = Math.round(this * 100) / 100.0
private fun percent(v: Double) = "${Math.round(v * 100)} %"

/** A language by its key, in the app's own language. */
internal fun spoken(code: String): String {
    if (code.isBlank() || code == "und") return tr("Unknown")
    val ours = Locale.forLanguageTag(Words.shown.value.language)
    val said = Locale.forLanguageTag(langKey(code)).getDisplayLanguage(ours)
    return (if (said.isBlank()) code else said).replaceFirstChar { it.titlecase(ours) }
}

/** A chosen file's name and bytes; null where it can't be read or is far too large for words. */
private fun readDocument(context: Context, uri: Uri): Pair<String, ByteArray>? = runCatching {
    val name = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: uri.lastPathSegment.orEmpty()
    val most = 12 shl 20
    val bytes = context.contentResolver.openInputStream(uri)!!.use { input ->
        val out = java.io.ByteArrayOutputStream()
        val part = ByteArray(64 * 1024)
        while (out.size() <= most) { val n = input.read(part); if (n < 0) break; out.write(part, 0, n) }
        out.toByteArray()
    }
    if (bytes.size > most) null else name to bytes
}.getOrNull()

// Parts

@Composable
internal fun PanelHead(title: String, back: (() -> Unit)? = null, close: () -> Unit, more: @Composable () -> Unit = {}) =
    Row(Modifier.fillMaxWidth().padding(start = if (back == null) 22.dp else 6.dp, end = 6.dp, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (back != null) Tool(Icons.AutoMirrored.Rounded.ArrowBack, tr("Back"), drawn = 22.dp, go = back)
        Text(title, Modifier.weight(1f).semantics { heading() }, style = words(20, FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
        more()
        Tool(Icons.Rounded.Close, tr("Close"), drawn = 22.dp, go = close)
    }

/** One thing to choose; the one that is on has the tick. */
@Composable
internal fun PanelLine(title: String, detail: String? = null, on: Boolean = false, busy: Boolean = false, go: () -> Unit) = Row(
    Modifier.fillMaxWidth().pressed(to = 0.98f, go = go).semantics { selected = on }.heightIn(min = 48.dp).padding(horizontal = 18.dp, vertical = 8.dp),
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    Box(Modifier.size(18.dp)) { if (on) Icon(Icons.Rounded.Check, null, Modifier.size(18.dp), Color.White) }
    Column(Modifier.weight(1f)) {
        Text(title, style = words(16, if (on) FontWeight.SemiBold else FontWeight.Normal), maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (!detail.isNullOrEmpty()) Text(detail, style = words(13), color = Muted, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
    if (busy) Turning(20.dp)
}

/** A quiet line that does something: as easy to hit as the others. */
@Composable
internal fun PanelMore(title: String, go: () -> Unit) = Box(
    Modifier.fillMaxWidth().pressed(to = 0.98f, go = go).heightIn(min = 48.dp).padding(start = 48.dp, end = 18.dp, top = 6.dp, bottom = 6.dp), Alignment.CenterStart,
) { Text(title, style = words(15, FontWeight.Medium), color = Muted) }

@Composable
internal fun PanelHeading(text: String) =
    Text(text, Modifier.padding(start = 48.dp, top = 14.dp, bottom = 2.dp).semantics { heading() }, style = words(13, FontWeight.SemiBold), color = Muted)

@Composable
internal fun PanelWords(text: String, busy: Boolean = false) = Row(
    Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    if (busy) Turning(20.dp)
    Text(text, style = words(15), color = Muted)
}

@Composable
internal fun Stepper(label: String, value: String, less: () -> Unit, more: () -> Unit) = Row(
    Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = 20.dp, end = 10.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Text(label, Modifier.weight(1f), style = words(15))
    Tool(Icons.Rounded.Remove, "$label −", size = 48.dp, drawn = 22.dp, go = less)
    Text(value, Modifier.widthIn(min = 56.dp), style = words(16, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum", textAlign = TextAlign.Center))
    Tool(Icons.Rounded.Add, "$label +", size = 48.dp, drawn = 22.dp, go = more)
}

/** Moves the lines in time by tenths of a second; a press on its name puts them back. */
@Composable
private fun DelayLine(label: String, now: Double, to: (Double) -> Unit) {
    Box(Modifier.fillMaxWidth().height(1.dp).background(Color.White.copy(alpha = 0.12f)))
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 20.dp, end = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).pressed(enabled = now != 0.0) { to(0.0) }.heightIn(min = 48.dp), Arrangement.Center) {
            Text(label, style = words(15))
            if (now != 0.0) Text(tr("Reset to 0"), style = words(13, FontWeight.Medium), color = Muted)
        }
        Tool(Icons.Rounded.Remove, "−0.1 s", size = 48.dp, drawn = 22.dp) { to(Math.round((now - 0.1) * 10) / 10.0) }
        Text(delayText(Math.round(now * 1000)), Modifier.widthIn(min = 62.dp), style = words(16, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum", textAlign = TextAlign.Center))
        Tool(Icons.Rounded.Add, "+0.1 s", size = 48.dp, drawn = 22.dp) { to(Math.round((now + 0.1) * 10) / 10.0) }
    }
}
