package app.harbor.phone.pages.settings

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.*
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlin.math.roundToInt

/** A section of the catalogue: its rows that apply, on one card. */
@Composable
internal fun SetSection(section: Section) {
    if (!section.shown()) return
    val rows = section.rows.filter { it.shown() }
    if (section.preview) return SetGroup { LookPreview() }
    if (rows.isEmpty()) return
    SetGroup(section.title?.let { tr(it) }, section.subtitle?.let { tr(it) }) {
        rows.forEachIndexed { i, row ->
            key(row.id) {
                if (i > 0) SetBetween()
                SetLit(row.id) { SetRow(row) }
            }
        }
    }
}

/** A row, as the control it is. */
@Composable
internal fun SetRow(row: Row) {
    val nav = LocalSettingsNav.current
    val says = row.says?.invoke()
    val under = says ?: row.desc?.let { tr(it) }
    val enabled = !row.rests()
    val title = tr(row.label)
    when (val c = row.control) {
        is Control.Toggle -> SetSwitch(title, c.get(), under, enabled = enabled, change = c.set)
        is Control.Check -> SetLine(title, under, checked = c.on(), go = c.select)
        is Control.Menu -> if (c.segments) Segments(title, under, c) else Picker(title, under, c, enabled)
        is Control.Slide -> SlideLine(title, c)
        is Control.Colour -> ColourLine(title, under, c)
        is Control.Typed -> TypedLine(title, c)
        is Control.Pick -> {
            val at = c.get()
            SetLine(title, under, now = c.options().firstOrNull { it.value == at }?.label, opens = true) { nav.push(Stop.Pick(row.id)) }
        }
        is Control.Order -> SetLine(title, says, leading = "arrow.up.arrow.down", opens = true) { nav.push(Stop.Order(row.id)) }
        // Behind another page, what it stands at is said at its side.
        is Control.Lead -> {
            val mark = when (val stop = c.to) {
                is Stop.Page -> if (stop.id.startsWith("trackers.")) "arrow.triangle.2.circlepath" else "loaf.${stop.id}"
                Stop.HomeLanguages -> "globe"
                else -> null
            }
            SetLine(title, now = says, leading = mark, opens = true) { nav.push(c.to) }
        }
        is Control.Action -> SetLine(title, under, danger = c.danger, go = c.go)
        Control.Key -> {
            val app = LocalApp.current?.app
            nav.turn
            val state = app?.active?.let { app.hasKey(row.id); app.keys.state(it.syncId, row.id) }
            SetLine(title, now = if (state?.value == null) tr("Not set") else tr("Saved"), opens = true) { nav.push(Stop.Key(row.id)) }
        }
        Control.Adult -> AdultLine(title)
        Control.Place -> Unit
    }
}

private fun Option.words() = if (plain) label else tr(label)

@Composable
private fun Picker(title: String, under: String?, c: Control.Menu, enabled: Boolean) {
    val at = c.get()
    val all = c.options()
    // Another device may have picked what isn't offered here.
    val list = if (all.any { it.value == at }) all else all + Option(at, (at as? JsonPrimitive)?.takeIf { at != JsonNull }?.content ?: tr("Automatic"), plain = true)
    val now = list.first { it.value == at }.words()
    MenuButton({ list.map { o -> MenuItem.Deed(o.words(), on = o.value == at) { if (o.value != at) c.set(o.value) } } }, null, Modifier.fillMaxWidth(), enabled) {
        SetLine(title, under, now = now, symbol = "chevron.up.chevron.down", enabled = enabled)
    }
}

/** Two or three choices side by side, under their words. */
@Composable
private fun Segments(title: String, under: String?, c: Control.Menu) {
    val at = c.get()
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), Arrangement.spacedBy(10.dp)) {
        SetWords(title, under)
        SetSegments(c.options().map { it.words() to it.value }, at, Modifier.fillMaxWidth(), c.set)
    }
}

/** The choices themselves: each one's words and what it stands for. */
@Composable
internal fun <T> SetSegments(all: List<Pair<String, T>>, at: T, modifier: Modifier = Modifier, pick: (T) -> Unit) {
    Row(modifier.height(IntrinsicSize.Min).clip(RoundedCornerShape(14.dp)).background(Color.White.copy(alpha = 0.08f)).padding(3.dp), Arrangement.spacedBy(3.dp)) {
        for ((words, value) in all) {
            val on = value == at
            val lit by animateFloatAsState(if (on) 0.2f else 0f, Motion.quick.here(), label = "segment")
            Box(
                Modifier.weight(1f).fillMaxHeight().heightIn(min = 48.dp).clip(RoundedCornerShape(11.dp)).background(Color.White.copy(alpha = lit))
                    .clickable(role = Role.RadioButton) { if (!on) pick(value) }.semantics { selected = on }.padding(6.dp), Alignment.Center,
            ) { Text(words, style = Type.subheadline.medium, textAlign = TextAlign.Center) }
        }
    }
}

/** Follows the finger at once. */
@Composable
private fun SlideLine(title: String, c: Control.Slide) {
    val value = c.get().coerceIn(c.range)
    val words = if (c.percent) "${(value * 100).roundToInt()}%" else if (value % 1.0 == 0.0) "${value.toInt()}" else "%.1f".format(value)
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
        Row(Modifier.fillMaxWidth()) {
            Text(title, Modifier.weight(1f), style = Type.body)
            Text(words, color = Theme.inkMuted, style = Type.body)
        }
        InkSlider(
            value.toFloat(), { v -> val next = (v / c.step).roundToInt() * c.step; if (kotlin.math.abs(next - value) > c.step / 2) c.set(next) },
            Modifier.fillMaxWidth().semantics { contentDescription = title; stateDescription = words },
            c.range.start.toFloat()..c.range.endInclusive.toFloat(),
        )
    }
}

/** Words that are saved when the typing ends. */
@Composable
private fun TypedLine(title: String, c: Control.Typed) {
    val kept = c.get()
    var draft by remember(kept) { mutableStateOf(kept) }
    var typing by remember { mutableStateOf(false) }
    val save by rememberUpdatedState({ if (draft != kept) c.set(draft) })
    DisposableEffect(Unit) { onDispose { save() } }
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
        Text(title, style = Type.body)
        SetField(draft, tr(c.hint), Modifier.onFocusChanged { if (typing && !it.hasFocus) save(); typing = it.hasFocus }, done = { save() }) { draft = it }
    }
}

private val swatches = listOf("#ffffff", "#d9d9d9", "#8c8c8c", "#000000", "#ffe066", "#ffb000", "#ff6961", "#ff66c4", "#b18cff", "#4d9bff", "#5ce1e6", "#7ee787")

@Composable
private fun ColourLine(title: String, under: String?, c: Control.Colour) {
    var open by remember { mutableStateOf(false) }
    val at = c.get().ifEmpty { "#ffffff" }
    Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { open = true }.heightIn(min = 50.dp).padding(horizontal = 16.dp, vertical = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        SetWords(title, under, Modifier.weight(1f))
        Box(Modifier.size(28.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.3f)).padding(1.dp).clip(CircleShape).background(cssColor(at)))
    }
    HarborSheet(open, { open = false }, Detents.Fits) {
        SheetHead(title, { open = false })
        Column(Modifier.fillMaxWidth().padding(Theme.inset), Arrangement.spacedBy(12.dp)) {
            for (line in swatches.chunked(6)) Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                for (s in line) Box(
                    Modifier.size(48.dp).clickable(role = Role.RadioButton) { c.set(s) }.semantics { contentDescription = s; selected = s == at.lowercase() }, Alignment.Center,
                ) {
                    Box(Modifier.size(40.dp).clip(CircleShape).background(Color.White.copy(alpha = if (s == at.lowercase()) 1f else 0.2f)).padding(if (s == at.lowercase()) 3.dp else 1.dp).clip(CircleShape).background(cssColor(s)))
                }
            }
            var typed by remember(at) { mutableStateOf(at) }
            SetField(typed, "#rrggbb", keyboard = androidx.compose.ui.text.input.KeyboardType.Ascii) { v ->
                typed = v
                if (Regex("#[0-9a-fA-F]{6}").matches(v)) c.set(v.lowercase())
            }
        }
    }
}

/** Addons for adults: on only after a few questions about being one. */
@Composable
private fun AdultLine(title: String) {
    val nav = LocalSettingsNav.current
    val model = LocalApp.current?.app ?: return
    if (model.phoneSettings.showAdultAddons.value) SetSwitch(title, true) { model.phoneSettings.showAdultAddons.set(it) }
    else SetLine(title, now = tr("Off"), opens = true) { nav.push(Stop.Adult) }
}
