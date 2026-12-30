package app.harbor.phone.pages.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.home.HomeArrangement
import app.harbor.core.home.HomeModel
import app.harbor.core.subtitles.SubtitleLook
import app.harbor.phone.base.LocalApp
import app.harbor.phone.look.*
import app.harbor.phone.pages.discover.LocalBrowseDesk
import app.harbor.tv.KeyState
import app.harbor.tv.settingsLanguages
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.JsonObject

/** One of a long list, with a field to look in it by. */
@Composable
internal fun PickList(title: String, options: List<PickOption>, picked: String?, pick: (String) -> Unit) {
    var query by remember { mutableStateOf("") }
    val shown = if (query.isEmpty()) options else options.filter { it.label.contains(query, ignoreCase = true) || it.value.contains(query, ignoreCase = true) }
    SetPage(title, scrolls = false) {
        SetSearch(query, tr("Search")) { query = it }
        if (shown.isEmpty()) SetUnfound(query)
        LazyColumn(Modifier.fillMaxWidth().weight(1f), contentPadding = PaddingValues(bottom = LocalBarRoom.current + 24.dp)) {
            items(shown, key = { it.value }) { o -> SetLine(listOfNotNull(o.mark, o.label).joinToString("  "), checked = o.value == picked) { pick(o.value) } }
        }
    }
}

/** Languages in the order they are looked for: dragged, taken out, added. */
@Composable
internal fun OrderPage(catalog: SettingsCatalog, row: Row) {
    val c = row.control as? Control.Order ?: return
    var adding by remember { mutableStateOf(false) }
    val list = c.get()
    SetPage(tr(row.label)) {
        SetGroup(foot = if (list.size > 1) tr("The first one that is there is used.") else null) {
            SetReorder(list, { it }, { from, to -> c.set(list.toMutableList().also { it.add(to, it.removeAt(from)) }) }) { l ->
                Box(Modifier.size(48.dp).clickable(role = Role.Button) { c.set(list - l) }.semantics { contentDescription = "${tr("common.remove")}: ${catalog.languageName(l)}" }, Alignment.CenterStart) {
                    Symbol("minus.circle", size = 22.dp, tint = Theme.danger)
                }
                Text(catalog.languageName(l), Modifier.weight(1f), style = Type.body)
            }
            if (list.isNotEmpty()) SetBetween()
            SetLine(tr("Add language"), leading = "plus") { adding = true }
        }
    }
    HarborSheet(adding, { adding = false }, Detents.Large) {
        val offered = ((if (c.original) listOf("Original") else emptyList()) + settingsLanguages).filter { it !in list }
        CompositionLocalProvider(LocalSettingsNav provides remember { SettingsNav() }) {
            AddList(tr("Add language"), offered.map { PickOption(it, catalog.languageName(it), Flags.language(it)) }, { adding = false }) { c.set(list + it); adding = false }
        }
    }
}

@Composable
private fun AddList(title: String, options: List<PickOption>, close: () -> Unit, pick: (String) -> Unit) {
    var query by remember { mutableStateOf("") }
    val shown = if (query.isEmpty()) options else options.filter { it.label.contains(query, ignoreCase = true) || it.value.contains(query, ignoreCase = true) }
    SheetHead(title, close)
    SetSearch(query, tr("Search")) { query = it }
    if (shown.isEmpty()) SetUnfound(query)
    LazyColumn(Modifier.fillMaxWidth().padding(top = 8.dp), contentPadding = PaddingValues(bottom = LocalBarRoom.current + 24.dp)) {
        items(shown, key = { it.value }) { o -> SetLine(listOfNotNull(o.mark, o.label).joinToString("  ")) { pick(o.value) } }
    }
}

private val homeLanguageNames = listOf(
    "en" to "English", "es" to "Español", "fr" to "Français", "de" to "Deutsch", "it" to "Italiano", "sv" to "Svenska", "pt" to "Português", "ru" to "Русский",
    "tr" to "Türkçe", "ar" to "العربية", "hi" to "हिन्दी", "ta" to "தமிழ்", "zh" to "中文", "ja" to "日本語", "ko" to "한국어",
)

/** The languages Home's catalogs are in; none picked is all of them. */
@Composable
internal fun HomeLanguagesPage() {
    val s = LocalApp.current?.app?.phoneSettings ?: return
    val picked = s.homeLanguages.value
    SetPage(tr("Home catalogs")) {
        SetGroup(foot = tr("Only show titles in these original languages on the Home rows. Leave all off to show everything.")) {
            homeLanguageNames.forEachIndexed { i, (code, name) ->
                if (i > 0) SetBetween()
                SetSwitch(name, code in picked) { on -> s.homeLanguages.set(if (on) picked + code else picked - code) }
            }
        }
    }
}

/** Home's rows: dragged into their order, hidden, renamed. */
@Composable
internal fun HomeRowsPage() {
    val desk = LocalBrowseDesk.current
    val app = LocalApp.current?.app
    val model = desk.home
    val none = remember { MutableStateFlow(HomeModel.State()) }
    val state by (model?.state ?: none).collectAsState()
    var doc by remember { mutableStateOf(app?.active?.let { app.vault.home(it.syncId) } ?: JsonObject(emptyMap())) }
    var renaming by remember { mutableStateOf<String?>(null) }
    fun arrange(edit: (JsonObject) -> JsonObject) { doc = edit(doc); desk.arrangeHome(edit) }

    val look = HomeArrangement.from(doc)
    val by = state.choices.associateBy { it.key }
    val all = look.ordered(state.choices.map { it.key }.distinct())
    SetPage(tr("Rows")) {
        if (all.isEmpty()) Nothing("square.stack", tr("Nothing to show yet"))
        else {
            SetGroup(foot = tr("Tap a row to rename it. Changes show on every device this profile is on.")) {
                SetReorder(all, { it }, { from, to -> arrange { HomeArrangement.place(it, all[from], all[to], all) } }) { k ->
                    val choice = by.getValue(k)
                    val hidden = k in look.hidden
                    Box(Modifier.weight(1f).clickable(role = Role.Button, onClickLabel = tr("Rename")) { renaming = k }.heightIn(min = 50.dp).padding(vertical = 8.dp), Alignment.CenterStart) {
                        SetWords(look.renamed[k] ?: choice.name, choice.addon, Modifier.graphicsLayer { alpha = if (hidden) 0.45f else 1f })
                    }
                    Box(Modifier.size(48.dp).clickable(role = Role.Button) { arrange { HomeArrangement.hide(it, k, !hidden) } }.semantics { contentDescription = if (hidden) tr("Show row") else tr("Hide row") }, Alignment.Center) {
                        SymbolSwap(if (hidden) "eye.slash" else "eye", 22.dp, if (hidden) Theme.inkSubtle else Theme.ink)
                    }
                }
            }
            if (look != HomeArrangement.from(null)) SetGroup {
                SetLine(tr("Reset"), danger = true) {
                    Says.ask(Question(tr("Reset"), tr("Every row goes back to its place and its name."), tr("Reset"), danger = true) { arrange { HomeArrangement.reset(it) } })
                }
            }
        }
    }
    val k = renaming
    HarborSheet(k, { renaming = null }, Detents.Fits) { key ->
        val name = by[key]?.name.orEmpty()
        var typed by remember(key) { mutableStateOf(look.renamed[key] ?: name) }
        fun save() {
            val new = typed.trim()
            arrange { HomeArrangement.rename(it, key, if (new == name) "" else new) }
            renaming = null
        }
        SheetHead(tr("Rename row"), { renaming = null }, end = { WordButton(tr("common.save"), strong = true) { save() } })
        SetField(typed, name, Modifier.padding(horizontal = Theme.inset), done = ::save) { typed = it }
        Spacer(Modifier.height(LocalBarRoom.current))
    }
}

/** A service's key: whose, whether it is there, and the way to type it. */
@Composable
internal fun KeyPage(row: KeyRow) {
    val app = LocalApp.current?.app ?: return
    val nav = LocalSettingsNav.current
    val here = LocalStop.current
    val me = app.active ?: return
    val main = app.profiles.firstOrNull { it.isPrimary }
    nav.turn
    app.hasKey(row.field)
    val state: KeyState = app.keys.state(me.syncId, row.field)
    var draft by remember(state.own, state.value) { mutableStateOf(state.value.orEmpty()) }
    var shown by remember { mutableStateOf(false) }
    var sent by remember { mutableStateOf<String?>(null) }
    val typed = draft.trim()
    val ready = state.own && typed.isNotEmpty() && typed != state.value.orEmpty()
    val help = KeyHelp.of(row.field)
    fun save() { if (ready) { sent = typed; app.setKey(row.field, typed) } }
    // Kept, the page is left.
    LaunchedEffect(sent, state.value) { if (sent != null && state.value == sent) { sent = null; nav.back(here) } }

    SetPage(tr(row.label), end = { if (state.own) WordButton(tr("common.save"), strong = true, enabled = ready) { save() } }) {
        if (main != null && !me.isPrimary) SetGroup {
            fun whose(own: Boolean) { if (own != state.own) { app.keys.useOwn(me.syncId, row.field, own); nav.turn++ } }
            SetLine(tr("Use {name}'s", "name" to main.name), checked = !state.own) { whose(false) }
            SetBetween()
            SetLine(tr("Use my own"), checked = state.own) { whose(true) }
        }
        if (state.own) {
            val words = help?.let { "${tr(it.lead)} ${it.site}.${it.tail?.let { t -> " " + tr(t) }.orEmpty()}" } ?: row.desc.takeIf { it.isNotEmpty() }?.let { tr(it) }
            SetGroup(foot = words, bad = app.settingsNote?.let { tr("Couldn't save the change. Try again.") }) {
                Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    SetField(draft, tr(row.placeholder), Modifier.weight(1f), secret = !shown, keyboard = KeyboardType.Password, done = ::save) { draft = it }
                    Box(Modifier.size(48.dp).clickable(role = Role.Button) { shown = !shown }.semantics { contentDescription = if (shown) tr("Hide") else tr("Reveal") }, Alignment.Center) {
                        SymbolSwap(if (shown) "eye.slash" else "eye", 22.dp, Theme.inkMuted)
                    }
                }
            }
            SetGroup {
                val guide = help?.guide
                when {
                    guide != null -> SetLine(tr(guide.title), opens = true) { nav.push(Stop.Guide(row.field)) }
                    row.page != null -> SetWeb(tr(row.page.first), row.page.second)
                    help != null -> SetWeb(help.site, help.address)
                }
            }
            if (state.value != null) SetGroup { SetLine(tr("common.remove"), danger = true) { sent = null; draft = ""; app.setKey(row.field, null) } }
        }
    }
}

/** How to get a key, step by step. */
@Composable
internal fun GuidePage(field: String) {
    val guide = KeyHelp.of(field)?.guide ?: return
    val web = LocalUriHandler.current
    SetPage(tr(guide.title), scrolls = false) {
        LazyColumn(Modifier.fillMaxWidth().weight(1f).padding(horizontal = Theme.inset), verticalArrangement = Arrangement.spacedBy(18.dp)) {
            items(guide.steps.size) { n ->
                val s = guide.steps[n]
                Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(14.dp)) {
                    Text("${n + 1}", Modifier.widthIn(min = 22.dp), Theme.inkMuted, style = Type.headline)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                        Text(tr(s.title), style = Type.headline)
                        Text(tr(s.body), color = Theme.inkMuted, style = Type.subheadline)
                        s.note?.let { Text(tr(it), color = Theme.inkMuted, style = Type.footnote) }
                    }
                }
            }
            item { Text(tr(guide.about), color = Theme.inkMuted, style = Type.footnote) }
        }
        // The first step speaks of the button below.
        MainButton(tr(guide.open), Modifier.padding(start = 20.dp, end = 20.dp, bottom = LocalBarRoom.current), symbol = "arrow.up.forward") { runCatching { web.openUri(guide.address) } }
    }
}

/** Three questions any adult could answer, before adult addons show. */
@Composable
internal fun AdultPage() {
    val app = LocalApp.current?.app ?: return
    val nav = LocalSettingsNav.current
    fun three() = AgeQuestion.all.shuffled().take(3)
    var questions by remember { mutableStateOf(three()) }
    var picks by remember { mutableStateOf(listOf<Int?>(null, null, null)) }
    var wrong by remember { mutableStateOf(false) }
    SetPage(tr("Quick age check")) {
        SetFoot(tr("A quick age check before adult add-ons unlock. Answer three everyday questions any adult would know, and you're in."))
        questions.forEachIndexed { i, q ->
            SetGroup(tr(q.words)) {
                q.options.forEachIndexed { n, o ->
                    if (n > 0) SetBetween()
                    SetLine(tr(o), checked = picks[i] == n) { picks = picks.toMutableList().also { it[i] = n }; wrong = false }
                }
            }
        }
        SetGroup(bad = if (wrong) tr("That's not it. Try a fresh round in a moment.") else null) {
            SetLine(tr("Continue"), enabled = null !in picks) {
                if (questions.indices.all { picks[it] == questions[it].right }) { app.phoneSettings.showAdultAddons.set(true); nav.back() }
                else { questions = three(); picks = listOf(null, null, null); wrong = true }
            }
        }
    }
}

/** How the words will look, over something like a film. */
@Composable
internal fun LookPreview() {
    val app = LocalApp.current?.app ?: return
    val s = app.phoneSettings
    // The look's own fields, read one by one so a change not yet saved shows.
    val look = SubtitleLook.of(JsonObject(app.phoneSettings.let { p -> LOOK_FIELDS.mapNotNull { k -> p.raw(k)?.let { k to it } }.toMap() }))
    val words = tr("This is how your subtitles will look.")
    BoxWithConstraints(
        Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Brush.linearGradient(listOf(Color(0.42f, 0.42f, 0.42f), Color(0.2f, 0.2f, 0.2f), Color(0.06f, 0.06f, 0.06f))))
            .clearAndDescribe(words),
    ) {
        // As they stand on a phone held sideways, a little larger: whole they would be too small to judge.
        val one = maxWidth.value * 9 / 16 / 720 * 1.5f
        val size = with(LocalDensity.current) { (look.size.toFloat() * one).dp.toSp() }
        val style = Type.body.copy(fontSize = size, lineHeight = size * 1.25f, fontWeight = if (look.bold) FontWeight.Bold else FontWeight.Medium, textAlign = TextAlign.Center)
        val ink = Color(SubtitleLook.color(look.color, look.opacity))
        val edge = Color(SubtitleLook.color(look.borderColor, look.opacity))
        Box(
            Modifier.align(if (s.subAlignX.value == "left") Alignment.BottomStart else if (s.subAlignX.value == "right") Alignment.BottomEnd else Alignment.BottomCenter)
                .padding(start = 14.dp, end = 14.dp, bottom = (8 + look.marginY.toFloat() * one).dp)
                .then(if (look.style == "box") Modifier.background(Color(SubtitleLook.color(look.boxColor, look.boxOpacity))).padding(horizontal = 6.dp) else Modifier),
        ) {
            val width = with(LocalDensity.current) { (maxOf(1.0, look.borderSize).toFloat() * one * 2).dp.toPx() }
            if (look.style == "outline") Text(words, style = style.copy(color = edge, drawStyle = Stroke(width)))
            Text(words, style = style.copy(color = ink, shadow = if (look.style == "shadow") Shadow(Color.Black.copy(alpha = 0.9f), blurRadius = 6f) else null))
        }
    }
}

private val LOOK_FIELDS = listOf(
    "subFontSize", "subBold", "subAlignX", "subMarginY", "subStyle", "subBoxOpacity", "subBoxColor", "subBorderSize", "subFontColor", "subBorderColor", "subOpacity",
)

private fun Modifier.clearAndDescribe(words: String) = semantics(mergeDescendants = true) { contentDescription = words }
