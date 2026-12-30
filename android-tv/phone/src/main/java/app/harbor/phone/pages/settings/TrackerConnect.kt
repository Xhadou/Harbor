package app.harbor.phone.pages.settings

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.Layout
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.harbor.core.base.tr
import app.harbor.core.tracking.LetterboxdChoice
import app.harbor.phone.base.lastingScope
import app.harbor.phone.look.Detents
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.InkSwitch
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WordButton
import app.harbor.phone.look.Working
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.press
import app.harbor.phone.look.semibold
import app.harbor.phone.pages.start.GateCodeBox
import app.harbor.phone.pages.title.open
import app.harbor.tv.PublicMetaDb
import app.harbor.tv.Tracker
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

// The tracker pages of Settings. Each part is a column of cards, for the settings sheet to put on its page.

private val Tracker.home: String
    get() = when (this) {
        Tracker.Trakt -> "https://trakt.tv"
        Tracker.Simkl -> "https://simkl.com"
        Tracker.Mal -> "https://myanimelist.net"
        Tracker.AniList -> "https://anilist.co"
    }

private fun Tracker.page(name: String): String {
    val n = android.net.Uri.encode(name, "!~*'()")
    return when (this) {
        Tracker.Trakt -> "https://trakt.tv/users/$n"
        Tracker.Simkl -> "https://simkl.com/$n"
        Tracker.Mal -> "https://myanimelist.net/profile/$n"
        Tracker.AniList -> "https://anilist.co/user/$n"
    }
}

private val Tracker.about: String
    get() = when (this) {
        Tracker.Trakt -> tr("Track what you watch, bring in your watchlist, and see recommendations on Home. Connect with a short code at trakt.tv.")
        Tracker.Simkl -> tr("Keep your movie, show, and anime lists in sync. Connect with a short code to update Simkl as you watch.")
        Tracker.Mal -> tr("Bring your anime list into Harbor and update your episode count as you watch. Your existing progress is kept.")
        Tracker.AniList -> tr("Browse your anime lists in Harbor and update your episode progress as you watch. Sign in to AniList to connect.")
    }

private val Tracker.works: String
    get() = when (this) {
        Tracker.Trakt -> tr("Harbor scrobbles your playback to Trakt and keeps your watchlist in sync.")
        Tracker.Simkl -> tr("Harbor will mark what you finish as watched on Simkl and sync your plan-to-watch list.")
        Tracker.Mal -> tr("Harbor keeps your MyAnimeList watch progress in sync.")
        Tracker.AniList -> tr("Harbor shows your AniList lists on the Anime page and keeps your progress in sync.")
    }

private val Tracker.leaving: String
    get() = when (this) {
        Tracker.Trakt -> app.harbor.core.base.trKey("Disconnect Trakt? Scrobbles and syncs will stop until you reconnect.")
        Tracker.Simkl -> app.harbor.core.base.trKey("Disconnect Simkl? Syncing will stop until you reconnect.")
        Tracker.Mal -> app.harbor.core.base.trKey("Disconnect MyAnimeList? Your progress will stop syncing until you reconnect.")
        Tracker.AniList -> app.harbor.core.base.trKey("Disconnect AniList? Your lists will stop showing on the Anime page until you reconnect.")
    }

private val Tracker.wearing: String
    get() = when (this) {
        Tracker.Trakt -> tr("Use my Trakt avatar as my Harbor avatar")
        Tracker.Simkl -> tr("Use my Simkl avatar as my Harbor avatar")
        Tracker.Mal -> tr("Use MyAnimeList avatar")
        Tracker.AniList -> tr("Use my AniList avatar as my Harbor avatar")
    }

/** The services that keep what was watched; [open] is given "trackers.trakt" and the like. */
@Composable
fun TrackersList(model: TrackersModel, open: (String) -> Unit) = Part {
    Card {
        for (t in listOf(Tracker.Trakt, Tracker.Simkl, Tracker.AniList, Tracker.Mal).filter { model.offers(it) }) {
            Line(t.label, trailing = if (model.connected(t)) tr("Connected") else null, opens = true) { open("trackers.${t.name.lowercase()}") }
        }
        Line("Letterboxd", trailing = if (model.letterboxdConnected()) tr("Connected") else null, opens = true) { open("trackers.letterboxd") }
        Line("PublicMetaDB", trailing = if (model.metaConnected()) tr("Connected") else null, opens = true) { open("trackers.publicmeta") }
    }
    Foot(tr("They keep what you watch, on every device and outside Harbor."))
}

/** One tracker's page: whose sign-in, who is signed in or the way to connect, and for Trakt the watchlist. */
@Composable
fun TrackerPart(model: TrackersModel, t: Tracker) {
    val context = LocalContext.current
    var connects by remember { mutableStateOf(false) }
    DisposableEffect(model) { onDispose { model.leave() } }
    Part {
        val connected = model.connected(t)
        val own = model.own(t.key)
        Card {
            Whose(model, t.key, tr("Account"))
            if (connected) {
                val since = model.since(t)
                Line(
                    model.name(t)?.let { "\u200E@$it" } ?: tr("Connected"),
                    under = since?.let { tr("Authorized {when}", "when" to trackerAge(it)) },
                )
                model.name(t)?.let { name -> Line(tr("Open profile"), symbol = "arrow.up.forward") { open(context, t.page(name)) } }
                model.wearing?.let { w -> Switch(t.wearing, w.wears(t)) { w.wear(t, it); model.touched() } }
                if (own) Line(tr("Disconnect"), danger = true) { model.disconnect(t, t.leaving) }
            } else {
                if (own) Line(tr("Connect {service}", "service" to t.label)) { connects = true } else Line(tr("Not connected"), muted = true)
                Line(tr("About {service}", "service" to t.label), symbol = "arrow.up.forward") { open(context, t.home) }
            }
        }
        Foot(if (connected) t.works else t.about)
        if (t == Tracker.Trakt && connected && model.watchlist != null) Mover(model)
    }
    ConnectSheet(model, t, connects) { connects = false }
}

@Composable
private fun Mover(model: TrackersModel) {
    val now = model.move
    Head(tr("Move your watchlist"))
    Card {
        Line(tr("Export to Trakt"), busy = now == MoveStep.Reading(true), enabled = !model.moving) { model.export() }
        Line(tr("Import from Trakt"), busy = now == MoveStep.Reading(false), enabled = !model.moving) { model.bring() }
        when (now) {
            is MoveStep.Moving -> Line(now.words, muted = true, busy = true)
            is MoveStep.Done -> Line(now.words, muted = true)
            else -> {}
        }
    }
    Foot(tr("Copy your Harbor watchlist over to Trakt, or pull your Trakt watchlist into Harbor."))
}

// ---------------------------------------------------------------- connecting

@Composable
private fun ConnectSheet(model: TrackersModel, t: Tracker, shown: Boolean, onClose: () -> Unit) {
    HarborSheet(shown, onClose, Detents.Large) {
        SheetHead(tr("Connect {service}", "service" to t.label), onClose)
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.inset, vertical = 20.dp),
            Arrangement.spacedBy(22.dp), Alignment.CenterHorizontally,
        ) {
            when (t) {
                Tracker.Trakt, Tracker.Simkl -> ByCode(model, t, onClose)
                Tracker.Mal -> Mal(model, onClose)
                Tracker.AniList -> AniList(model, onClose)
            }
        }
    }
}

@Composable
private fun ColumnScope.ByCode(model: TrackersModel, t: Tracker, onClose: () -> Unit) {
    val context = LocalContext.current
    val trakt = t == Tracker.Trakt
    var turn by remember { mutableIntStateOf(0) }
    LaunchedEffect(turn) {
        model.connectByCode(t)
        if (model.code is CodeStep.Connected) {
            delay(1600)
            onClose()
        }
    }
    val quick = Motion.quick.here<Float>(); val size = Motion.quick.here<IntSize>()
    AnimatedContent(model.code, Modifier.fillMaxWidth(), { fadeIn(quick) togetherWith fadeOut(quick) using SizeTransform(false) { _, _ -> size } }, label = "step", contentKey = { it::class }) { step ->
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(22.dp), Alignment.CenterHorizontally) {
            when (step) {
                CodeStep.Asking -> Waiting(if (trakt) tr("Requesting code from Trakt…") else tr("Requesting code from Simkl…"))
                is CodeStep.Waiting -> {
                    Gate("iphone", if (trakt) tr("Authorize Harbor on Trakt") else tr("Authorize Harbor on Simkl"), tr("Open {site} and enter this code there.", "site" to step.code.url))
                    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                        GateCodeBox(step.code.userCode)
                        WordButton(tr("Copy")) { copy(context, step.code.userCode) }
                    }
                    MainButton(tr("Open {site}", "site" to if (trakt) "trakt.tv" else "simkl.com")) {
                        copy(context, step.code.userCode)
                        open(context, "https://" + step.code.url)
                    }
                    Waiting(if (trakt) tr("Waiting for you to authorize on trakt.tv…") else tr("Waiting for you to authorize on simkl.com…"))
                }
                is CodeStep.Connected -> Gate("checkmark", tr("Connected"), step.words)
                is CodeStep.Stopped -> {
                    Gate("exclamationmark.triangle", step.name, step.why)
                    MainButton(tr("Try again")) { turn++ }
                }
            }
        }
    }
}

@Composable
private fun ColumnScope.Mal(model: TrackersModel, onClose: () -> Unit) {
    val context = LocalContext.current
    var draft by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { model.beginBrowser() }
    LaunchedEffect(model.signedIn) { if (model.signedIn == Tracker.Mal) onClose() }
    Gate("person.badge.key", tr("Authorize Harbor on MyAnimeList"), tr("Approve Harbor on its page. If it doesn't come back by itself, paste the code it shows below."))
    MainButton(tr("Open {site}", "site" to "myanimelist.net")) { open(context, model.malPage()) }
    Field(draft, tr("Paste the code or page URL")) { draft = it }
    model.error?.let { Why(it) }
    MainButton(tr("Connect"), busy = model.busy, enabled = TrackersModel.malCode(draft).isNotEmpty()) { model.malSend(TrackersModel.malCode(draft)) }
}

@Composable
private fun ColumnScope.AniList(model: TrackersModel, onClose: () -> Unit) {
    val context = LocalContext.current
    var draft by remember { mutableStateOf("") }
    LaunchedEffect(Unit) { model.beginBrowser() }
    LaunchedEffect(model.signedIn) { if (model.signedIn == Tracker.AniList) onClose() }
    Gate("person.badge.key", tr("Authorize Harbor on AniList"), tr("Approve Harbor on AniList's page, copy the token it shows, or the page's address, and paste it below."))
    MainButton(tr("Open {site}", "site" to "anilist.co")) { open(context, TrackersModel.ANILIST_PAGE) }
    Field(draft, tr("Paste the address or token from AniList"), secret = true) { draft = it }
    model.error?.let { Why(it) }
    MainButton(tr("Connect"), busy = model.busy, enabled = draft.isNotBlank()) { model.aniListSend(draft) }
}

// ---------------------------------------------------------------- Letterboxd

@Composable
fun LetterboxdPart(model: TrackersModel) {
    var asks by remember { mutableStateOf<Ask?>(null) }
    var signs by remember { mutableStateOf(false) }
    DisposableEffect(model) { onDispose { model.leave() } }
    val c = model.choice
    Part {
        Card { Switch(tr("Enable Letterboxd integration"), c.enabled) { on -> model.change { enabled = on } } }
        Foot(tr("Bring your Letterboxd watchlist, diary, liked films and lists into Harbor through the Stremboxd bridge."))
        if (!c.enabled) return@Part
        val connected = model.letterboxdConnected()
        val own = model.own(app.harbor.core.tracking.Letterboxd.KEY)
        Head(tr("Mode"))
        Card {
            Line(tr("Public"), symbol = if (c.full) null else "checkmark") { model.change { full = false } }
            Line(tr("Full"), symbol = if (c.full) "checkmark" else null) { model.change { full = true } }
            if (c.full) {
                Whose(model, app.harbor.core.tracking.Letterboxd.KEY, tr("Letterboxd account"))
                when {
                    connected -> {
                        Line(tr("Signed in"), trailing = model.letterboxdName())
                        if (own) Line(tr("Disconnect"), danger = true) { model.disconnectLetterboxd() }
                    }
                    own -> Line(tr("Connect")) { signs = true }
                    else -> Line(tr("Not connected"), muted = true)
                }
            } else {
                Line(tr("Letterboxd username"), trailing = c.username.ifEmpty { tr("Not set") }) {
                    asks = Ask(
                        tr("Letterboxd username"), tr("The handle in your profile address, letterboxd.com/your-name."),
                        tr("Letterboxd username"), tr("Connect"), c.username, model::publicName,
                    )
                }
            }
        }
        Foot(
            if (c.full) tr("Full mode signs in with your Letterboxd password so your diary, friends activity and personal ratings work too. The password goes only to Stremboxd to fetch a token, and Harbor never stores it.")
            else tr("Public mode reads your account with nothing but your username. You get your watchlist, liked films, popular this week and the Top 250, and no password is needed."),
        )
        val full = c.full && connected
        Head(tr("Catalogs to show"))
        Card {
            for (k in LetterboxdChoice.catalogues) {
                val locked = k.signedIn && !full
                Switch(tr(k.label), k.id in c.picked && !locked, enabled = !locked) { on ->
                    model.change {
                        picked = picked.filter { it != k.id } + (if (on) listOf(k.id) else emptyList())
                        if (on) hidden = hidden.filter { it != k.id }
                    }
                }
            }
        }
        if (!full) Foot(tr("Diary, friends and recommendations need the full mode."))
        Head(tr("Custom lists"))
        Card {
            for (l in c.lists) Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(l.name, Modifier.weight(1f).padding(vertical = 12.dp), style = Type.body)
                WordButton(tr("common.remove"), danger = true) { model.change { remove(l) } }
            }
            Line(tr("Add a list"), symbol = "plus") {
                asks = Ask(
                    tr("Add a list"), tr("Paste the address of any public Letterboxd list to add it as its own row."),
                    tr("letterboxd.com/username/list/slug"), tr("Add"), "", model::addList,
                )
            }
        }
    }
    AskSheet(asks) { asks = null }
    HarborSheet(signs, { signs = false }, Detents.Large) { LetterboxdSignIn(model) { signs = false } }
}

@Composable
private fun LetterboxdSignIn(model: TrackersModel, onClose: () -> Unit) {
    var name by remember { mutableStateOf(model.choice.username) }
    var password by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    val send = { model.signInLetterboxd(name, password, code, onClose) }
    SheetHead(tr("Connect {service}", "service" to "Letterboxd"), onClose)
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.inset, vertical = 16.dp), Arrangement.spacedBy(12.dp)) {
        Field(name, tr("Letterboxd username")) { name = it }
        Field(password, tr("Letterboxd password"), secret = true) { password = it }
        if (model.asksCode) Field(code, tr("Two-factor authentication code"), keyboard = KeyboardType.Number) { code = it }
        model.error?.let { Why(it) }
        Foot(
            if (model.asksCode) tr("Letterboxd asked for a second step. Enter the six digit code, then connect again.")
            else tr("Sent once to Stremboxd to obtain a sign-in token. Harbor never keeps it."),
        )
        MainButton(tr("Connect"), busy = model.busy, enabled = name.isNotBlank() && password.isNotEmpty(), go = send)
    }
}

// ---------------------------------------------------------------- PublicMetaDB

@Composable
fun PublicMetaPart(model: TrackersModel) {
    val context = LocalContext.current
    var connects by remember { mutableStateOf(false) }
    DisposableEffect(model) { onDispose { model.leave() } }
    val connected = model.metaConnected()
    val own = model.own(PublicMetaDb.KEY)
    Part {
        Card {
            Whose(model, PublicMetaDb.KEY, tr("Account"))
            when {
                connected -> {
                    Line(tr("Connected"), trailing = model.metaName())
                    Line(tr("Verify connection"), busy = model.busy) { model.verifyMeta() }
                    if (own) Line(tr("Disconnect"), danger = true) { model.disconnectMeta() }
                }
                own -> {
                    Line(tr("Connect {service}", "service" to "PublicMetaDB")) { connects = true }
                    Line(tr("Get an API key"), symbol = "arrow.up.forward") { open(context, PublicMetaDb.SITE) }
                }
                else -> Line(tr("Not connected"), muted = true)
            }
        }
        Foot(
            if (connected) tr("Harbor will scrobble your playback progress and sync watch history with PublicMetaDB.")
            else tr("Track your watch history and sync playback resume points with PublicMetaDB. Generate an API key from your PublicMetaDB profile settings to connect."),
        )
    }
    HarborSheet(connects && !connected, { connects = false }, Detents.Large) {
        var key by remember { mutableStateOf("") }
        SheetHead(tr("Connect {service}", "service" to "PublicMetaDB"), { connects = false })
        Column(Modifier.fillMaxWidth().padding(horizontal = Theme.inset, vertical = 16.dp), Arrangement.spacedBy(12.dp)) {
            Field(key, tr("API Key"), secret = true) { key = it }
            model.keyError?.let { Why(it) }
            MainButton(tr("Connect"), busy = model.busy, enabled = key.isNotBlank()) { model.connectMeta(key) }
        }
    }
}

// ---------------------------------------------------------------- what the pages are made of

private class Ask(val title: String, val text: String, val hint: String, val action: String, val start: String, val go: suspend (String) -> String?)

@Composable
private fun AskSheet(ask: Ask?, onClose: () -> Unit) {
    HarborSheet(ask, onClose, Detents.Large) { a ->
        val scope = lastingScope()
        val page = rememberCoroutineScope()
        var typed by remember(a) { mutableStateOf(a.start) }
        var why by remember(a) { mutableStateOf<String?>(null) }
        var busy by remember(a) { mutableStateOf(false) }
        SheetHead(a.title, onClose)
        Column(Modifier.fillMaxWidth().padding(horizontal = Theme.inset, vertical = 16.dp), Arrangement.spacedBy(12.dp)) {
            Text(a.text, color = Theme.inkMuted, style = Type.subheadline)
            Field(typed, a.hint) { typed = it }
            why?.let { Why(it) }
            MainButton(a.action, busy = busy, enabled = typed.isNotBlank()) {
                busy = true
                scope.launch {
                    why = a.go(typed)
                    busy = false
                    if (!page.isActive) why?.let(::unsaid) else if (why == null) onClose()
                }
            }
        }
    }
}

@Composable
private fun Whose(model: TrackersModel, key: String, title: String) {
    val main = model.mainName ?: return
    val own = model.own(key)
    Text(title, Modifier.padding(start = 16.dp, top = 12.dp).semantics { heading() }, color = Theme.inkMuted, style = Type.footnote)
    Line(tr("Use {name}'s", "name" to main), symbol = if (own) null else "checkmark") { if (own) model.use(key, false) }
    Line(tr("Use my own"), symbol = if (own) "checkmark" else null) { if (!own) model.use(key, true) }
}

@Composable
private fun Part(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), content = content)

@Composable
private fun Card(content: @Composable () -> Unit) {
    val between = remember { mutableStateListOf<Int>() }
    // A line between each two, whichever of them are there.
    Layout(content, Modifier.fillMaxWidth().clip(Theme.cardShape).background(Theme.surface).drawBehind {
        val start = 16.dp.toPx()
        for (y in between) drawRect(Color.White.copy(alpha = 0.1f), Offset(if (layoutDirection == LayoutDirection.Rtl) 0f else start, y.toFloat()), Size(size.width - start, 1.dp.toPx()))
    }) { all, c ->
        val lines = all.map { it.measure(c.copy(minHeight = 0)) }.filter { it.height > 0 }
        val tops = lines.runningFold(0) { y, l -> y + l.height }
        val inner = tops.drop(1).dropLast(1)
        if (between.toList() != inner) { between.clear(); between.addAll(inner) }
        layout(c.maxWidth, tops.last()) { lines.forEachIndexed { i, l -> l.placeRelative(0, tops[i]) } }
    }
}

@Composable
private fun Head(words: String) = Text(words, Modifier.padding(start = 16.dp, top = 16.dp).semantics { heading() }, color = Theme.inkMuted, style = Type.footnote.semibold)

@Composable
private fun Foot(words: String) = Text(words, Modifier.padding(horizontal = 16.dp), color = Theme.inkMuted, style = Type.footnote)

/** One line of a card. What is beside its words goes under them when there is no room. */
@Composable
private fun Line(
    words: String, under: String? = null, trailing: String? = null, symbol: String? = null, opens: Boolean = false,
    danger: Boolean = false, muted: Boolean = false, busy: Boolean = false, enabled: Boolean = true, go: (() -> Unit)? = null,
) {
    val ink = if (danger) Theme.danger else if (muted) Theme.inkMuted else Theme.ink
    Row(
        Modifier.fillMaxWidth().then(if (go != null) Modifier.press(enabled, to = 0.99f, go = go) else Modifier).heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(words, color = ink, style = Type.body)
            if (under != null) Text(under, color = Theme.inkMuted, style = Type.footnote)
        }
        if (trailing != null) Text(trailing, Modifier.weight(1f, fill = false), color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.End)
        if (busy) Working()
        if (symbol != null) Symbol(symbol, size = 16.dp, tint = Theme.inkSubtle)
        if (opens) Symbol("chevron.forward", size = 18.dp, tint = Theme.inkSubtle)
    }
}

@Composable
private fun Switch(words: String, on: Boolean, enabled: Boolean = true, change: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(words, Modifier.weight(1f), color = if (enabled) Theme.ink else Theme.inkSubtle, style = Type.body)
        InkSwitch(on, enabled = enabled, change = change)
    }
}

@Composable
private fun Field(text: String, hint: String, secret: Boolean = false, keyboard: KeyboardType = KeyboardType.Uri, change: (String) -> Unit) {
    BasicTextField(
        text, change, Modifier.fillMaxWidth(), singleLine = true, textStyle = Type.body.copy(color = Theme.ink), cursorBrush = SolidColor(Theme.ink),
        keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, keyboardType = if (secret && keyboard == KeyboardType.Uri) KeyboardType.Password else keyboard),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        decorationBox = { field ->
            Box(Modifier.fillMaxWidth().background(Theme.elevated, RoundedCornerShape(Theme.card)).heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 12.dp), Alignment.CenterStart) {
                if (text.isEmpty()) Text(hint, color = Theme.inkSubtle, style = Type.body)
                field()
            }
        },
    )
}

@Composable
private fun Gate(symbol: String, title: String, text: String) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Symbol(symbol, size = 44.dp, tint = Theme.inkMuted)
        Text(title, Modifier.semantics { heading() }, style = Type.title2.bold, textAlign = TextAlign.Center)
        Text(text, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
    }
}

@Composable
private fun Waiting(words: String) {
    Row(Modifier.heightIn(min = 48.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Working()
        Text(words, Modifier.weight(1f, fill = false), color = Theme.inkMuted, style = Type.subheadline)
    }
}

@Composable
private fun Why(words: String) = Text(words, color = Theme.danger, style = Type.footnote)

private fun copy(context: Context, text: String) {
    (context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager)?.setPrimaryClip(ClipData.newPlainText("code", text))
}
