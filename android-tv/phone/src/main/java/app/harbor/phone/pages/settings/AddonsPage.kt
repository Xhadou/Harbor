package app.harbor.phone.pages.settings

import android.annotation.SuppressLint
import android.content.ClipboardManager
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.look.Detents
import app.harbor.phone.look.FieldLine
import app.harbor.phone.look.HarborSheet
import app.harbor.phone.look.InkSwitch
import app.harbor.phone.look.LazyColumn
import app.harbor.phone.look.LeadsOn
import app.harbor.phone.look.Line
import app.harbor.phone.look.LineWords
import app.harbor.phone.look.Lines
import app.harbor.phone.look.LinesPage
import app.harbor.phone.look.LocalBarRoom
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.MenuButton
import app.harbor.phone.look.MenuItem
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Nothing
import app.harbor.phone.look.OverPage
import app.harbor.phone.look.Pictures
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.look.SaysLayer
import app.harbor.phone.look.SheetHead
import app.harbor.phone.look.SwitchLine
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.WorkLine
import app.harbor.phone.look.Working
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.holdMenu
import app.harbor.phone.look.press
import app.harbor.phone.look.softEdge
import app.harbor.phone.look.webOpener
import app.harbor.phone.pages.start.copySecret
import app.harbor.tv.AddonDesk
import app.harbor.tv.AddonDirectory
import app.harbor.tv.AddonInstall
import app.harbor.tv.AddonManager
import app.harbor.tv.AddonOrder
import app.harbor.tv.DirectoryAddon
import app.harbor.tv.SettingsTopic
import app.harbor.tv.logo
import app.harbor.tv.maskedUrl
import app.harbor.tv.optionsPage
import app.harbor.tv.resources
import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

private fun JsonObject.about(): String? = ((this["manifest"] as? JsonObject)?.get("description") as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }
private fun JsonObject.told(k: String): String? = ((this["manifest"] as? JsonObject)?.get(k) as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }
private fun JsonObject.types(): List<String> = ((this["manifest"] as? JsonObject)?.get("types") as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }

/** What an addon says and is called (AddonWords.swift, AddonLooks.swift). */
object AddonWords {
    /** What the protocol calls the things an addon gives, in the app's words. */
    private val names = mapOf(
        "catalog" to trKey("Catalogs"), "addon_catalog" to trKey("Addons"), "meta" to trKey("Metadata"), "stream" to trKey("Streams"), "subtitles" to trKey("Subtitles"),
        "movie" to trKey("Movies"), "series" to trKey("Series"), "anime" to trKey("Anime"), "channel" to trKey("Channel"), "tv" to trKey("Live TV"),
    )

    private fun capital(s: String) = s.replaceFirstChar { it.uppercase() }
    fun known(s: String): String = names[s]?.let { tr(it) } ?: capital(s)

    /** Under its name: the first sentence of what it says of itself, or what it gives. */
    fun line(a: JsonObject): String =
        a.about()?.let { d -> capital(d.split('.', '\n', '\r').firstOrNull { it.isNotEmpty() }.orEmpty().take(90).trim()) } ?: AddonManager.resources(a).joinToString(" · ") { known(it) }

    fun letter(name: String): String = name.trim().take(1).uppercase().ifEmpty { "?" }

    private val colours = listOf(
        0xF97373 to 0xB53B3B, 0x7EB6FF to 0x3A6FB8, 0x9D7AF6 to 0x5D3EC1, 0x5AD6A4 to 0x2C8C66,
        0xF4B85A to 0xA76F1F, 0xEC78C9 to 0xA83A8A, 0x5AD0D6 to 0x1F7A85, 0xC0C8D4 to 0x5E6677,
    )

    /** Always the same two for the same addon. */
    fun colours(id: String, name: String): Pair<Int, Int> = colours[(id.ifEmpty { name.ifEmpty { "?" } }.fold(0) { h, c -> h * 31 + c.code }.toUInt() % colours.size.toUInt()).toInt()]
}

/** An addon's picture, or its letter on a colour that is always the same for it. */
@Composable
fun AddonMark(addon: JsonObject, side: Dp = 44.dp, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val name = AddonManager.nameOf(addon)
    val (from, to) = AddonWords.colours(AddonManager.idOf(addon).orEmpty(), name)
    val logo = AddonManager.logo(addon)
    val px = Pictures.bucket(with(LocalDensity.current) { side.toPx() })
    var picture by remember(logo) { mutableStateOf(logo?.let { Pictures.held(context, it, px) }) }
    LaunchedEffect(logo, px) { if (logo != null && picture == null) picture = Pictures.get(context, logo, px) }
    val spec = Motion.quick.here<Float>()
    Box(
        modifier.size(side).clip(RoundedCornerShape(side * 0.22f)).background(Brush.linearGradient(listOf(Color(0xFF000000 or from.toLong()), Color(0xFF000000 or to.toLong())))).clearAndSetSemantics { }, Alignment.Center,
    ) {
        BasicText(AddonWords.letter(name), style = Type.title.bold.copy(color = Color.White, fontSize = with(LocalDensity.current) { (side * 0.5f).toSp() }))
        AnimatedVisibility(picture != null, enter = fadeIn(spec), exit = fadeOut(spec)) {
            picture?.let { Image(remember(it) { it.asImageBitmap() }, null, Modifier.fillMaxSize().background(Theme.elevated), contentScale = ContentScale.Fit) }
        }
    }
}

/** Asks before one is taken off, and says when it couldn't be. */
internal fun askToRemove(name: String, remove: suspend () -> Boolean) = Says.ask(Question(tr("Remove {name}", "name" to name), "", tr("common.remove"), danger = true) {
    if (remove()) Says.say("${tr("Removed")} · $name", "checkmark") else Says.say(tr("Couldn't remove. Try again."), "exclamationmark.triangle")
})

/** The addons the profile watches from: on and off, their order, another by its address. */
@Composable
fun AddonsPage(parts: PhoneParts, way: AccountWay) {
    val app = parts.app
    val desk = app.addonDesk
    var link by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(app.active?.syncId) { desk.read() }
    val all = desk.installed
    LinesPage(tr("Addons"), way.back) {
        if (!app.accountEdits.topicShown(SettingsTopic.Addons)) return@LinesPage Restricted(app, tr("Stremio account credentials, install links, and synced addons are restricted to the primary profile."))
        if (desk.unreadable) Lines { WorkLine(tr("Try again"), tr("Couldn't reach Harbor. Check your connection and try again.")) { desk.read() } }
        else if (desk.account == null) Lines { Box(Modifier.fillMaxWidth().padding(18.dp), Alignment.Center) { Working() } }
        val sharing = app.active?.shareWith?.let { id -> app.profiles.firstOrNull { it.syncId == id } }
        if (all.isNotEmpty()) Lines(head = tr("Installed addons"), foot = sharing?.let { tr("Using {name}'s Stremio account.", "name" to it.name) }) {
            for (a in all) key(AddonManager.urlOf(a)) { InstalledLine(desk, a) { way.go(AccountStop.OneAddon(a)) } }
        }
        Lines(foot = tr("No addons installed yet").takeIf { desk.account != null && all.isEmpty() }) {
            Line(tr("Add from URL"), start = { Symbol("plus") }) { link = "" }
            LeadsOn(tr("Browse addons"), start = { Symbol("square.grid.2x2") }) { way.go(AccountStop.Directory) }
            if ((desk.account?.size ?: 0) > 1) LeadsOn(tr("Reorder"), start = { Symbol("arrow.up.arrow.down") }) { way.go(AccountStop.AddonOrder) }
        }
    }
    HarborSheet(link, { link = null }, Detents.Large) { InstallSheet(parts, it) { link = null } }
}

@Composable
private fun InstalledLine(desk: AddonDesk, a: JsonObject, open: () -> Unit) {
    val url = AddonManager.urlOf(a).orEmpty()
    val name = AddonManager.nameOf(a)
    val on = desk.isOn(url)
    val remove = if (AddonManager.isProtected(a)) null else ({ askToRemove(name) { desk.remove(a) } })
    val seen by animateFloatAsState(if (url in desk.busy) 0.5f else if (on) 1f else 0.6f, Motion.quick.here(), label = "seen")
    Row(
        Modifier.fillMaxWidth().holdMenu(items = { listOfNotNull(remove?.let { MenuItem.Deed(tr("common.remove"), "trash", danger = true, go = it) }) }, go = open).heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 8.dp),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
    ) {
        AddonMark(a, modifier = Modifier.graphicsLayer { alpha = seen })
        LineWords(name, if (!on) tr("Off · catalogs and streams hidden") else if (desk.isHere(url)) tr("On this device only") else AddonWords.line(a), Modifier.weight(1f).graphicsLayer { alpha = seen }, lines = if (bigText) 6 else 2)
        InkSwitch(on, Modifier.semantics { contentDescription = name }) { desk.turn(url, it) }
    }
}

// ------------------------------------------------------------ the order

/**
 * The order the account's addons are asked in. One let go stays where it was put until the account has it; where that
 * can't be, the account's own order is shown again. `held`: the account's list; `save` writes the second in place of the first.
 */
class OrderDesk(
    private val scope: CoroutineScope, private val held: () -> List<JsonObject>?, private val save: suspend (List<JsonObject>, List<JsonObject>) -> Unit, private val failed: () -> Unit,
) {
    private var made by mutableStateOf<List<JsonObject>?>(null)
    private var saving = false
    val shown: List<JsonObject> get() = made ?: held().orEmpty()

    fun move(from: Int, to: Int) {
        val now = shown
        if (from != to && from in now.indices && to in now.indices) made = AddonOrder.move(now, from, to)
    }

    /** Let go: the order is saved, and once more when it was changed meanwhile. */
    fun drop() {
        if (saving || made == null) return
        saving = true
        scope.launch {
            try {
                while (true) {
                    val next = made ?: break
                    val base = held() ?: break
                    if (next == base) break
                    save(base, next)
                    if (made == next) break
                }
            } catch (e: CancellationException) { throw e } catch (e: Exception) { failed() }
            finally { made = null; saving = false }
        }
    }
}

@Composable
fun AddonOrderPage(parts: PhoneParts, back: () -> Unit) {
    val app = parts.app
    val order = parts.mine?.addonOrder ?: return
    LaunchedEffect(Unit) { if (app.addonDesk.account == null) app.addonDesk.read() }
    LinesPage(tr("Reorder"), back) {
        if (!app.accountEdits.topicShown(SettingsTopic.Addons)) return@LinesPage
        if (app.addonDesk.unreadable) Lines { WorkLine(tr("Try again"), tr("Couldn't reach Harbor. Check your connection and try again.")) { app.addonDesk.read() } }
        else if (app.addonDesk.account == null) Lines { Box(Modifier.fillMaxWidth().padding(18.dp), Alignment.Center) { Working() } }
        else Lines(foot = tr("Addons are asked in this order.")) { OrderRows(order) }
    }
}

/** Dragged by its handle; one that is passed gives way. TalkBack moves it by one. */
@Composable
private fun OrderRows(order: OrderDesk) {
    val feel = LocalHapticFeedback.current
    val high = remember { HashMap<String, Int>() }
    var held by remember { mutableStateOf<String?>(null) }
    var off by remember { mutableFloatStateOf(0f) }
    fun at(url: String) = order.shown.indexOfFirst { AddonManager.urlOf(it) == url }
    /** The line is where its finger is: it changes places with the next once it is half over it. */
    fun follow(url: String) {
        while (true) {
            val i = at(url)
            val next = if (off > 0) i + 1 else i - 1
            val room = order.shown.getOrNull(next)?.let { high[AddonManager.urlOf(it)] } ?: return
            if (i < 0 || abs(off) < room / 2f) return
            order.move(i, next)
            off += if (off > 0) -room else room
            feel.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        }
    }
    val rows = order.shown
    rows.forEachIndexed { i, a ->
        val url = AddonManager.urlOf(a) ?: return@forEachIndexed
        key(url) {
            val lifted by animateFloatAsState(if (held == url) 1f else 0f, Motion.quick.here(), label = "lifted")
            Row(
                Modifier.fillMaxWidth().onSizeChanged { high[url] = it.height }.zIndex(if (held == url) 1f else 0f)
                    .graphicsLayer { translationY = if (held == url) off else 0f; scaleX = 1 + 0.02f * lifted; scaleY = scaleX; shadowElevation = 12.dp.toPx() * lifted }
                    .background(if (held == url) Theme.elevated else Theme.surface).heightIn(min = 56.dp).padding(start = 16.dp, end = 6.dp)
                    .semantics(mergeDescendants = true) {
                        customActions = listOfNotNull(
                            CustomAccessibilityAction(tr("Move up")) { order.move(i, i - 1); order.drop(); true }.takeIf { i > 0 },
                            CustomAccessibilityAction(tr("Move down")) { order.move(i, i + 1); order.drop(); true }.takeIf { i < rows.lastIndex },
                        )
                    },
                Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
            ) {
                AddonMark(a, 34.dp)
                LineWords(AddonManager.nameOf(a), modifier = Modifier.weight(1f).padding(vertical = 8.dp))
                Box(
                    Modifier.size(48.dp).pointerInput(url) {
                        detectDragGestures(
                            onDragStart = { held = url; off = 0f; feel.performHapticFeedback(HapticFeedbackType.LongPress) },
                            onDragEnd = { held = null; off = 0f; order.drop() }, onDragCancel = { held = null; off = 0f; order.drop() },
                        ) { change, by -> change.consume(); off += by.y; follow(url) }
                    },
                    Alignment.Center,
                ) { Symbol("line.3.horizontal", tint = Theme.inkSubtle, label = tr("Drag to reorder")) }
            }
        }
    }
}

// ------------------------------------------------------------ one addon

/** One addon: what it is, having it or not, its options. */
@Composable
fun AddonPage(parts: PhoneParts, addon: JsonObject, back: () -> Unit) {
    val from = AddonManager.urlOf(addon).orEmpty()
    val app = parts.app
    val desk = app.addonDesk
    val context = LocalContext.current
    var shown by remember { mutableStateOf(false) }
    var setup by remember { mutableStateOf<Setup?>(null) }
    LaunchedEffect(Unit) { if (desk.account == null) desk.read() }
    // The profile's own copy: the one this page was opened from, or the one with its id.
    val own = desk.all.firstOrNull { AddonManager.urlOf(it) == from } ?: desk.own(AddonManager.idOf(addon))
    val a = own ?: addon
    val url = AddonManager.urlOf(a) ?: from
    val name = AddonManager.nameOf(a)
    val busy = url in desk.busy || from in desk.busy
    val options = AddonManager.configurable(a)
    LinesPage("", back) {
        if (!app.accountEdits.topicShown(SettingsTopic.Addons)) return@LinesPage
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
            AddonMark(a, 92.dp)
            Text(name, Modifier.semantics { heading() }, style = Type.title2.bold, textAlign = TextAlign.Center)
            a.about()?.let { Text(it, color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center) }
        }
        Lines {
            if (own != null) SwitchLine(tr("On"), desk.isOn(url)) { desk.turn(url, it) }
            if (options) Line(if (own == null) tr("Configure & install") else tr("Reconfigure"), enabled = !busy) { setup = Setup(url, name, own?.let(AddonManager::urlOf)) }
            if (own == null && !AddonManager.needsSetup(a)) Line(if (options) tr("Install default") else tr("Install"), busy = busy) {
                // The directory's copy can be old: what is installed is what the addon says now.
                parts.scope.launch { desk.add(from, known = addon)?.let { sayKept(it.kept, AddonManager.nameOf(it.found ?: addon)) } }
            }
            if (own != null && !AddonManager.isProtected(own)) Line(tr("common.remove"), danger = true, enabled = !busy) { askToRemove(name) { desk.remove(own).also { if (it) back() } } }
        }
        Lines(foot = tr("Hidden by default. Manifest paths often carry API keys (debrid tokens, OMDB keys, etc.) you don't want over a shoulder.")) {
            a.told("version")?.let { Line(tr("Version"), it) }
            AddonManager.resources(a).takeIf { it.isNotEmpty() }?.let { l -> Line(tr("Resources"), l.joinToString(", ") { AddonWords.known(it) }) }
            a.types().takeIf { it.isNotEmpty() }?.let { l -> Line(tr("Types"), l.joinToString(", ") { AddonWords.known(it) }) }
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) { Line(if (shown) url else AddonManager.maskedUrl(url), if (shown) tr("Hide") else tr("Reveal")) { shown = !shown } }
            Line(tr("Copy URL")) { copySecret(context, url, parts.scope); Says.say(tr("Manifest URL copied"), "checkmark") }
        }
    }
    setup?.let { s -> OverPage({ setup = null }) { SetupPage(parts, s) { setup = null } } }
}

private fun keptWords(k: AddonDesk.Kept) = if (k == AddonDesk.Kept.Shelf) tr("Installed") else tr("Installed locally")

/** Whether it is there now, said either way. */
private fun sayKept(k: AddonDesk.Kept?, name: String, words: String? = null) =
    if (k == null) Says.say(tr("Install failed."), "exclamationmark.triangle") else Says.say("${words ?: keptWords(k)} · $name", "checkmark")

// ------------------------------------------------------------ the directory

/** The community's list as far as it was looked through. It stays while the profile is on, so the page is as it was left. */
class DirectoryDesk(private val from: AddonDirectory, private val scope: CoroutineScope, private val adult: () -> Boolean) {
    var query by mutableStateOf("")
        private set
    var category by mutableStateOf<String?>(null)
        private set
    var categories by mutableStateOf<List<DirectoryAddon.Category>>(emptyList())
        private set
    var rows by mutableStateOf<List<DirectoryAddon>>(emptyList())
        private set
    var loading by mutableStateOf(false)
        private set
    var ended by mutableStateOf(false)
        private set
    /** The directory didn't answer the last time it was asked. */
    var unreached by mutableStateOf(false)
        private set
    private var page = 1
    private var asked: Job? = null

    fun search(words: String) { if (words != query) { query = words; restart(250) } }
    fun choose(slug: String?) { if (slug != category) { category = slug; restart() } }

    fun open() {
        if (rows.isEmpty() && !loading) restart()
        if (categories.isEmpty()) scope.launch { categories = from.categories() }
    }

    fun restart(wait: Long = 0) {
        asked?.cancel()
        page = 1; rows = emptyList(); ended = false; loading = false
        more(wait)
    }

    fun more(wait: Long = 0) {
        if (loading || ended) return
        loading = true
        val words = query.trim(); val at = page
        val slug = category.takeIf { words.isEmpty() }
        asked = scope.launch {
            delay(wait)
            val p = from.list(AddonDirectory.Order.Top, at, search = words, category = slug, adult = adult() || slug == "nsfw")
            val there = rows.map { it.id }.toSet()
            rows = rows + p.addons.filter { it.id !in there }.distinctBy { it.id }
            unreached = !p.reached; page = at + 1; ended = !p.more; loading = false
        }
    }
}

/** The community's list of addons, to look through. */
@Composable
fun DirectoryPage(parts: PhoneParts, way: AccountWay) {
    val desk = parts.mine?.directory ?: return
    val own = parts.app.addonDesk
    val focus = LocalFocusManager.current
    BackHandler(onBack = way.back)
    LaunchedEffect(desk) { desk.open() }
    if (!parts.app.accountEdits.topicShown(SettingsTopic.Addons)) return
    Column(Modifier.fillMaxSize()) {
        SheetHead(tr("Browse addons"), way.back, symbol = "chevron.backward") {
            MenuButton({
                listOf(MenuItem.Deed(tr("All"), on = desk.category == null) { desk.choose(null) }) + desk.categories.map { c -> MenuItem.Deed(tr(c.name), on = c.slug == desk.category) { desk.choose(c.slug) } }
            }, tr("Category"), Modifier.size(48.dp)) {
                val on = desk.category != null
                Box(Modifier.align(Alignment.Center).size(44.dp).background(if (on) Theme.ink else Color.White.copy(alpha = 0.13f), CircleShape), Alignment.Center) {
                    Symbol("line.3.horizontal.decrease", size = 21.dp, tint = if (on) Color.Black else Theme.ink)
                }
            }
        }
        Row(Modifier.softEdge().padding(horizontal = 16.dp, vertical = 8.dp).fillMaxWidth().background(Theme.surface, RoundedCornerShape(50)).padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Symbol("magnifyingglass", tint = Theme.inkMuted)
            FieldLine(desk.query, tr("Search"), Modifier.weight(1f), next = ImeAction.Search, enter = { focus.clearFocus() }, change = desk::search)
            if (desk.query.isNotEmpty()) Box(Modifier.press { desk.search("") }.size(48.dp).semantics { contentDescription = tr("Clear") }, Alignment.Center) { Symbol("xmark.circle.fill", size = 20.dp, tint = Theme.inkMuted) }
        }
        if (desk.rows.isEmpty() && !desk.loading) Box(Modifier.fillMaxSize().imePadding(), Alignment.Center) {
            if (desk.unreached) Nothing("wifi.slash", tr("Couldn't load this page"), action = tr("Try again")) { desk.restart() }
            else if (desk.ended) Nothing("magnifyingglass", tr("Nothing found for \"{q}\"", "q" to desk.query))
        } else LazyColumn(Modifier.fillMaxSize().imePadding(), contentPadding = PaddingValues(bottom = 16.dp + LocalBarRoom.current)) {
            items(desk.rows, { it.id }) { a ->
                if (a.id == desk.rows.lastOrNull()?.id) LaunchedEffect(a.id) { desk.more() }
                Line(a.name, if (own.own(a.manifestId) == null) AddonWords.line(a.descriptor) else tr("Installed"), lines = if (bigText) 6 else 2, start = { AddonMark(a.descriptor) }, end = { Symbol("chevron.forward", size = 20.dp, tint = Theme.inkSubtle) }) { focus.clearFocus(); way.go(AccountStop.OneAddon(a.descriptor)) }
            }
            if (desk.loading) item("more") { Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { Working() } }
            else item("from") { Text(tr("From stremio-addons.net"), Modifier.padding(horizontal = 16.dp, vertical = 12.dp), Theme.inkMuted, style = Type.footnote) }
        }
    }
}

// ------------------------------------------------------------ installing

/** An addon by its address: what was typed, and what was found there. Another address begins anew. */
class AddonEntry(link: String) {
    var link by mutableStateOf(link)
        private set
    var found by mutableStateOf<JsonObject?>(null)
        private set
    var match: AddonInstall.Match = AddonInstall.Match.New
        private set
    var problem by mutableStateOf<String?>(null)
    var busy by mutableStateOf(false)

    fun type(new: String) { if (new != link) { link = new; found = null; problem = null } }

    /** `look` reads what is behind an address; `there` is what the profile has. */
    suspend fun read(look: suspend (String) -> JsonObject?, there: suspend () -> List<JsonObject>) {
        if (busy) return
        val asked = link
        val url = AddonManager.normalise(asked)
        if (url == null) { problem = tr("Couldn't read that addon URL."); return }
        busy = true; problem = null
        try {
            val list = there()
            val a = look(url)
            // Something else was typed or pasted meanwhile: what was read isn't what stands there.
            if (link != asked) return
            if (a == null) problem = tr("Couldn't read that addon URL.") else match = AddonInstall.match(a, list)
            found = a
        } finally { busy = false }
    }
}

/** An addon by its address: read, shown, and installed only when asked to. */
@Composable
fun ColumnScope.InstallSheet(parts: PhoneParts, link: String, close: () -> Unit) {
    val desk = parts.app.addonDesk
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val entry = remember(link) { AddonEntry(link) }
    val field = remember { FocusRequester() }
    var setup by remember { mutableStateOf<Setup?>(null) }
    fun read() {
        if (AddonManager.normalise(entry.link) != null) focus.clearFocus()
        scope.launch { entry.read(desk::look) { if (desk.account == null) desk.read(); desk.all } }
    }
    LaunchedEffect(entry) { if (entry.link.isEmpty()) field.requestFocus() else read() }
    val found = entry.found
    LinesPage(tr("Add from URL"), close, symbol = "xmark") {
        Lines(foot = if (found == null) tr("Paste manifest URL or stremio:// link") else null, wrong = entry.problem) {
            FieldLine(entry.link, "https://…/manifest.json", address = true, enabled = !entry.busy, focus = field, next = ImeAction.Go, enter = ::read, change = entry::type)
            if (found == null) {
                Line(tr("Paste"), start = { Symbol("doc.on.doc") }, enabled = !entry.busy) {
                    val board = context.getSystemService(ClipboardManager::class.java)
                    board?.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let { entry.type(it); read() }
                }
            }
        }
        if (found == null) MainButton(tr("Continue"), busy = entry.busy, enabled = entry.link.isNotBlank(), go = ::read)
        else {
            val m = entry.match
            Lines(foot = (m as? AddonInstall.Match.Replace)?.let { tr("Looks like a re-configure of {name}. We'll replace the existing entry so you don't end up with two copies.", "name" to it.name) }) {
                Line(AddonManager.nameOf(found), found.about()?.take(400), start = { AddonMark(found, 56.dp) })
            }
            when {
                m == AddonInstall.Match.There -> Lines { Line(tr("Installed")) }
                AddonManager.needsSetup(found) -> MainButton(tr("Configure & install")) { setup = Setup(AddonManager.urlOf(found).orEmpty(), AddonManager.nameOf(found), null) }
                else -> MainButton(if (m == AddonInstall.Match.New) tr("Install") else tr("Update"), busy = entry.busy) {
                    entry.busy = true
                    // On its way it isn't called back by closing the sheet.
                    parts.scope.launch {
                        val kept = try { desk.install(found) } finally { entry.busy = false }
                        if (kept == null) entry.problem = tr("Install failed.") else { sayKept(kept, AddonManager.nameOf(found)); close() }
                    }
                }
            }
        }
    }
    setup?.let { s -> OverPage({ setup = null }) { SetupPage(parts, s) { setup = null; close() } } }
}

/** An addon's own page of options. `managed`: the address whose options are set again. */
class Setup(val url: String, val name: String, val managed: String?)

/** Whether `s` is a link to an addon, as its options' page gives one. */
internal fun isAddonLink(s: String): Boolean = s.length < 65_536 && (s.startsWith("stremio://", ignoreCase = true) || (s.startsWith("http", ignoreCase = true) && "manifest.json" in s))

/** The page itself, with nothing kept of it. The link its Install button makes is caught and installed. */
@Composable
private fun SetupPage(parts: PhoneParts, setup: Setup, close: () -> Unit) {
    val desk = parts.app.addonDesk
    val open = webOpener()
    val page = remember(setup) { AddonManager.optionsPage(setup.url)?.takeIf { it.startsWith("http", ignoreCase = true) } }
    var at by remember { mutableStateOf(if (page == null) SetupState.Failed else SetupState.Loading) }
    var turn by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    BackHandler { if (!busy) close() }
    fun take(raw: String) {
        val url = AddonManager.normalise(raw) ?: return
        if (busy) return
        busy = true
        parts.scope.launch {
            try {
                val added = desk.add(url, managed = setup.managed) ?: return@launch
                val a = added.found ?: return@launch Says.say(tr("Couldn't read that addon URL."), "exclamationmark.triangle")
                sayKept(added.kept, AddonManager.nameOf(a), tr("Updated").takeIf { setup.managed != null })
                if (added.kept != null) close()
            } finally { busy = false }
        }
    }
    Box(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
        Column(Modifier.fillMaxSize()) {
            SheetHead(setup.name, { if (!busy) close() }) {
                if (page != null) Box(Modifier.press { open(page) }.size(48.dp).semantics { contentDescription = tr("Open in browser") }, Alignment.Center) { Symbol("safari") }
            }
            Box(Modifier.fillMaxSize(), Alignment.Center) {
                val seen by animateFloatAsState(if (at == SetupState.Ready && !busy) 1f else 0f, Motion.quick.here(), label = "seen")
                // A page whose renderer died can't be used again: another try is another one.
                if (page != null) key(turn) { SetupWeb(page, Modifier.fillMaxSize().graphicsLayer { alpha = seen }, { at = it }, { open(it) }, ::take) }
                if (at == SetupState.Failed) Nothing(
                    "wifi.slash", tr("{title} won't load inside Harbor.", "title" to setup.name), text = tr("Open it in a regular browser, set it up there, then come back and paste the install link."), action = tr("Try again").takeIf { page != null },
                ) { at = SetupState.Loading; turn++ }
                else if (at == SetupState.Loading || busy) Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Working(size = 30.dp)
                    Text(if (busy) tr("Installing {name}", "name" to setup.name) else tr("Loading {title}", "title" to setup.name), color = Theme.inkMuted, style = Type.subheadline)
                }
            }
        }
        SaysLayer(Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp))
    }
}

private enum class SetupState { Loading, Ready, Failed }

/** Someone else's page: it reaches nothing of the phone, and all it can tell Harbor is the link to an addon. */
@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun SetupWeb(page: String, modifier: Modifier, stands: (SetupState) -> Unit, open: (String) -> Unit, caught: (String) -> Unit) {
    val told by rememberUpdatedState(caught)
    val state by rememberUpdatedState(stands)
    AndroidView(
        { context ->
            WebView(context).apply {
                val main = Handler(Looper.getMainLooper())
                var failed = false
                setBackgroundColor(android.graphics.Color.BLACK)
                settings.apply {
                    javaScriptEnabled = true; domStorageEnabled = true
                    allowFileAccess = false; allowContentAccess = false; setGeolocationEnabled(false)
                    javaScriptCanOpenWindowsAutomatically = false; setSupportMultipleWindows(true)
                    cacheMode = WebSettings.LOAD_NO_CACHE
                }
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, false)
                addJavascriptInterface(object {
                    @JavascriptInterface
                    fun take(s: String?) { if (s != null && isAddonLink(s)) main.post { told(s) } }
                }, "harborLink")
                webViewClient = object : WebViewClient() {
                    override fun onPageStarted(v: WebView, url: String?, icon: Bitmap?) { failed = false; v.evaluateJavascript(LISTENS, null) }
                    override fun onPageFinished(v: WebView, url: String?) { if (!failed) state(SetupState.Ready) }
                    override fun onReceivedError(v: WebView, r: WebResourceRequest, e: WebResourceError) { if (r.isForMainFrame) { failed = true; state(SetupState.Failed) } }
                    override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest): Boolean {
                        val url = r.url.toString()
                        if (r.url.scheme.equals("stremio", ignoreCase = true)) { told(url); return true }
                        if (r.isForMainFrame && r.url.path.orEmpty().endsWith("manifest.json")) { told(url); return true }
                        return r.url.scheme?.lowercase() !in setOf("http", "https", "about", "data", "blob")
                    }
                    // Nothing of the app dies with a page that does.
                    override fun onRenderProcessGone(v: WebView, d: RenderProcessGoneDetail): Boolean { state(SetupState.Failed); return true }
                }
                webChromeClient = object : WebChromeClient() {
                    /** A page for a window of its own goes to the browser: a key's sign-up, a guide. */
                    override fun onCreateWindow(v: WebView, dialog: Boolean, byHand: Boolean, result: Message): Boolean {
                        if (!byHand) return false
                        val asks = WebView(v.context)
                        asks.webViewClient = object : WebViewClient() {
                            override fun shouldOverrideUrlLoading(w: WebView, r: WebResourceRequest): Boolean {
                                val url = r.url.toString()
                                if (isAddonLink(url)) told(url) else open(url)
                                main.post { w.destroy() }
                                return true
                            }
                        }
                        (result.obj as WebView.WebViewTransport).webView = asks
                        result.sendToTarget()
                        return true
                    }
                }
                loadUrl(page)
            }
        },
        modifier,
        onRelease = { v ->
            v.stopLoading(); v.removeJavascriptInterface("harborLink")
            // What was typed there may be a key.
            v.clearCache(true); v.clearFormData(); v.clearHistory()
            WebStorage.getInstance().deleteAllData()
            CookieManager.getInstance().removeAllCookies(null)
            v.destroy()
        },
    )
}

/** Pages made to stand in another app tell their link by a message. */
private const val LISTENS = """(function () {
  if (window.harborListens || window.top !== window) return; window.harborListens = true;
  window.addEventListener("message", function (e) {
    var d = e.data, u = typeof d === "string" ? d : d && (typeof d.url === "string" ? d.url : d.manifestUrl);
    if (typeof u === "string" && u.length < 65536) window.harborLink.take(u);
  });
})();"""
