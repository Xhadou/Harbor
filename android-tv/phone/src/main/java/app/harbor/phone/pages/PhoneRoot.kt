package app.harbor.phone.pages

import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.flow.first
import androidx.compose.runtime.snapshotFlow
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.harbor.core.base.Words
import app.harbor.phone.base.BarDesk
import app.harbor.phone.base.Follows
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.LocalBarDesk
import app.harbor.phone.base.LocalWay
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.Way
import app.harbor.phone.base.onTabs
import app.harbor.phone.look.AskLayer
import app.harbor.phone.look.HarborTheme
import app.harbor.phone.look.LocalPageWidth
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MenuStage
import app.harbor.phone.look.Motion
import app.harbor.phone.look.PlainBars
import app.harbor.phone.look.Theme
import app.harbor.phone.look.here
import app.harbor.phone.pages.settings.LostRecoveryPage
import app.harbor.phone.pages.settings.RecoveryKeyPage
import app.harbor.phone.pages.start.CurfewPage
import app.harbor.phone.pages.start.KeyStep
import app.harbor.phone.pages.start.LocalOpening
import app.harbor.phone.pages.start.OpeningCover
import app.harbor.phone.pages.start.PinPad
import app.harbor.phone.pages.start.SignInPage
import app.harbor.phone.pages.start.StartOpening
import app.harbor.phone.pages.start.WhoPage
import app.harbor.phone.pages.tv.TvLayer
import app.harbor.tv.AppModel
import app.harbor.tv.Screen
import app.harbor.tv.VaultStatus
import kotlinx.coroutines.CoroutineScope

/** Which page there is: the sign-in, who is watching, or everything else. */
private enum class Part { SignIn, Who, Main }

private fun part(parts: PhoneParts): Part = when (parts.app.stack.firstOrNull()) {
    Screen.HarborLogin -> Part.SignIn
    Screen.Who -> if (parts.asksKey) Part.SignIn else Part.Who
    // Left again at once (PhoneParts).
    Screen.Login -> Part.Who
    else -> Part.Main
}

@Composable
fun PhoneRoot(parts: PhoneParts, opening: StartOpening) {
    val app = parts.app
    val now = part(parts)
    // Between who is watching and Home both stand there till the one has opened or closed over the other.
    var settled by remember { mutableStateOf(now) }
    val open = remember { Animatable(if (now == Part.Main) 1f else 0f) }
    val reduced = Motion.reduced(LocalContext.current)
    LaunchedEffect(now) {
        val to = if (now == Part.Main) 1f else 0f
        if (open.value != to && now != Part.SignIn && settled != Part.SignIn) {
            // Making Home takes longer than a frame: the door moves once it stands there, or nobody would see it move.
            repeat(3) { withFrameNanos { } }
            // On the way in it opens on a Home that has its rows, not one still filling. Not for long: a slow line waits
            // behind an open door.
            if (now == Part.Main) withTimeoutOrNull(300) { snapshotFlow { app.rows.isNotEmpty() }.first { it } }
            open.animateTo(to, if (reduced) Motion.pick(Motion.screen, true) else Motion.door)
        }
        open.snapTo(to)
        settled = now
    }
    // After the sign-in, who is watching comes once that page has left: two pages of words over each other read as a fault.
    val arrives = remember { Animatable(1f) }
    LaunchedEffect(now) {
        if (now == Part.SignIn) arrives.snapTo(0f)
        else if (arrives.value < 1f) { delay(220); arrives.animateTo(1f, tween(380)) }
    }
    LaunchedEffect(now, app.profiles) {
        val only = app.profiles.singleOrNull()
        if (now == Part.Who && parts.fresh && only != null && !app.pins.has(only.syncId) && app.screen == Screen.Who) app.choose(only)
    }

    val door = now != settled && now != Part.SignIn && settled != Part.SignIn
    Harbor(parts.way, parts.scope) {
        CompositionLocalProvider(LocalApp provides parts, LocalOpening provides opening) {
            if (now == Part.Main || door) Inside(parts, app.stack.firstOrNull() == Screen.TimeUp)
            if (now == Part.Who || door) Box(Modifier.fillMaxSize().graphicsLayer { alpha = arrives.value; translationY = (1 - arrives.value) * 24.dp.toPx() }) {
                WhoPage(app, now == Part.Who) { open.value }
            }
            val key = parts.recoveryKeys.fresh
            if (key != null) RecoveryKeyPage(key, parts.recoveryKeys::saved)
            else if (parts.lostRecovery.told && now != Part.SignIn && app.vaultStatus == VaultStatus.Ready) LostRecoveryPage(parts)
            val spec = Motion.open.here<Float>()
            AnimatedContent(now == Part.SignIn, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(tween(220)) }, label = "sign-in") { signsIn ->
                if (signsIn) Box(Modifier.fillMaxSize().background(Theme.canvas).pointerInput(Unit) { detectTapGestures { } }) { SignInPage(parts, remember { parts.gate() }) }
            }
            TvLayer(parts)
        }
        OpeningCover(opening)
    }
}

/** The tabs of whoever is on, or the page that ends a child's day. */
@Composable
private fun Inside(parts: PhoneParts, over: Boolean) {
    val app = parts.app
    if (over) return CurfewPage(app)
    // The last one's page stays under a door that closes.
    val mine = parts.mine ?: return
    val on = app.active?.takeIf { it.syncId == mine.profile.syncId } ?: mine.profile
    key(mine) {
        CompositionLocalProvider(*mine.provides, LocalMe provides Me(on) { app.switchProfile() }) { MainTabs(held = app::holds) }
        if (app.onTabs) Follows(app, parts.way) { mine.films }
        Asked(app)
    }
}

/** What the model asks over the tabs and all sheets: a PIN from Settings, this phone's key. */
@Composable
private fun Asked(app: AppModel) {
    val s = app.screen
    if (!app.onTabs || (s !is Screen.Pin && s != Screen.Unlock)) return
    Dialog({ app.back() }, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        PlainBars()
        Box(Modifier.fillMaxSize().background(Theme.canvas)) {
            if (s is Screen.Pin) key(s) { PinPad(app, s) { app.back() } } else KeyStep(app) { if (app.screen == Screen.Unlock) app.back() }
        }
    }
}

/** What every page stands in: the look, the language's side, the page's width, menus and questions. */
@Composable
fun Harbor(way: Way, lasts: CoroutineScope = rememberCoroutineScope(), content: @Composable BoxScope.() -> Unit) {
    val words by Words.shown.collectAsState()
    val context = LocalContext.current
    HarborTheme(rightToLeft = words.language == "ar") {
        BoxWithConstraints(Modifier.fillMaxSize().background(Theme.canvas)) {
            CompositionLocalProvider(
                LocalWay provides way, LocalBarDesk provides remember { BarDesk() }, LocalPageWidth provides maxWidth, LocalReduced provides remember { Motion.reduced(context) },
            ) {
                // The words are read as they are drawn: in another language everything is drawn anew.
                key(words) { MenuStage(Modifier.fillMaxSize(), content = content) }
                AskLayer(lasts)
            }
        }
    }
}
