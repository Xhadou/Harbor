package app.harbor.phone.pages.start

import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.fragment.app.FragmentActivity
import app.harbor.core.base.tr
import app.harbor.phone.base.FingerDoor
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.base.lastingScope
import app.harbor.phone.base.onTabs
import app.harbor.phone.look.Face
import app.harbor.phone.look.LocalReduced
import app.harbor.phone.look.MainButton
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Question
import app.harbor.phone.look.Says
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.bigText
import app.harbor.phone.look.bold
import app.harbor.phone.look.here
import app.harbor.phone.look.press
import app.harbor.phone.pages.settings.unsaid
import app.harbor.tv.AppModel
import app.harbor.tv.PinAnswer
import app.harbor.tv.PinAsk
import app.harbor.tv.Screen
import app.harbor.tv.TvProfile
import kotlin.math.PI
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * How far a pad is from standing there: 0 when it does, 1 where it hasn't come or has gone. Its face flies between
 * `from`, a place on the screen, and its own; the rest comes up under it.
 */
class PadWay(val far: () -> Float = { 0f }, val from: () -> Rect? = { null }, /** Where the face stands, for whoever goes on from there. */ val at: (Rect) -> Unit = {})

/** What comes up under the face, seen from `within` of the way on. */
private fun Modifier.rises(way: PadWay, within: Float) = graphicsLayer {
    val far = way.far()
    alpha = 1 - (far / within).coerceIn(0f, 1f)
    translationY = 90.dp.toPx() * far
}

/** Four digits on keys of the phone's own size, checked on the fourth. `wait`: milliseconds until it may be tried again. */
@Composable
fun DigitPad(title: String, text: String, face: TvProfile? = null, way: PadWay = PadWay(), wait: () -> Long = { 0 }, other: Triple<String, String, () -> Unit>? = null, check: (String) -> Boolean) {
    var digits by remember { mutableStateOf("") }
    var wrong by remember { mutableIntStateOf(0) }
    var waits by remember { mutableStateOf(wait()) }
    val shake = remember { Animatable(0f) }
    val reduced = LocalReduced.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    LaunchedEffect(wrong) {
        if (wrong > 0) {
            view.performHapticFeedback(if (android.os.Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.LONG_PRESS)
            if (!reduced) launch { shake.snapTo(0f); shake.animateTo(1f, tween(400, easing = LinearEasing)) }
        }
        while (true) { waits = wait(); if (waits <= 0) break; delay(500) }
    }
    fun type(k: String) {
        if (digits.length >= 4 || waits > 0) return
        digits += k
        if (digits.length < 4) return
        val pin = digits
        // The last dot is seen before the page answers.
        scope.launch { delay(Motion.DIGIT_MS); val right = check(pin); digits = ""; if (!right) wrong++ }
    }

    val density = LocalDensity.current
    // Larger words would push the keys off the screen.
    CompositionLocalProvider(LocalDensity provides Density(density.density, density.fontScale.coerceAtMost(1.6f))) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(24.dp)) {
            if (face != null && !bigText) {
                var own by remember { mutableStateOf<Rect?>(null) }
                Box(
                    Modifier.onGloballyPositioned { own = it.boundsInRoot(); way.at(it.boundsInRoot()) }.graphicsLayer {
                        val far = way.far(); val here = own; val to = way.from() ?: here
                        if (here == null || to == null || far == 0f) return@graphicsLayer
                        val s = 1 + (to.width / here.width.coerceAtLeast(1f) - 1) * far
                        scaleX = s; scaleY = s
                        translationX = (to.center.x - here.center.x) * far
                        translationY = (to.center.y - here.center.y) * far
                    },
                ) { Face(face, size = 84.dp) }
            }
            val bad = if (waits > 0) tr("Too many tries. Try again in {seconds}s.", "seconds" to (waits + 999) / 1000) else tr("Wrong PIN").takeIf { wrong > 0 && digits.isEmpty() }
            Column(Modifier.rises(way, 0.35f), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Text(title, Modifier.semantics { heading() }, style = Type.title2.bold, textAlign = TextAlign.Center)
                Text(bad ?: text, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, if (bad == null) Theme.inkMuted else Theme.danger, style = Type.subheadline, textAlign = TextAlign.Center, minLines = 2, maxLines = 4)
            }
            Row(
                Modifier.rises(way, 0.35f).graphicsLayer { translationX = sin(shake.value * PI * 6).toFloat() * 9.dp.toPx() }.clearAndSetSemantics { contentDescription = tr("PIN"); stateDescription = "${digits.length}" },
                Arrangement.spacedBy(20.dp),
            ) { repeat(4) { i -> Box(Modifier.size(14.dp).background(if (i < digits.length) Theme.ink else Color.Transparent, CircleShape).border(1.5.dp, Theme.ink.copy(alpha = 0.5f), CircleShape)) } }
            val rest by animateFloatAsState(if (waits > 0) 0.4f else 1f, Motion.quick.here(), label = "rest")
            // Digits run from the left in every language.
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Column(Modifier.rises(way, 0.6f).alpha(rest), Arrangement.spacedBy(14.dp)) {
                    for (row in listOf("123", "456", "789")) Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) { for (k in row) Key("$k", waits <= 0) { type("$k") } }
                    Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                        if (other == null) Box(Modifier.size(76.dp)) else Quiet(other.first, other.second, other.third)
                        Key("0", waits <= 0) { type("0") }
                        if (digits.isEmpty()) Box(Modifier.size(76.dp)) else Quiet("delete.backward", tr("Delete")) { digits = digits.dropLast(1) }
                    }
                }
            }
        }
    }
}

@Composable
private fun Key(k: String, enabled: Boolean, go: () -> Unit) =
    Box(Modifier.press(enabled, to = 0.9f, go = go).size(76.dp).background(Color.White.copy(alpha = 0.15f), CircleShape), Alignment.Center) { Text(k, style = Type.title) }

@Composable
private fun Quiet(symbol: String, label: String, go: () -> Unit) =
    Box(Modifier.press(to = 0.9f, go = go).size(76.dp).semantics { contentDescription = label }, Alignment.Center) { Symbol(symbol, size = 26.dp) }

/**
 * Asks for the PIN `s` is about: typed, a finger in its place, or taken off with the Harbor password. The model's own
 * question, answered here. `faces`: it is the way into the profile, which a finger may open; whatever else asks for a
 * PIN wants the PIN itself.
 */
@Composable
fun PinPad(app: AppModel, s: Screen.Pin, way: PadWay = PadWay(), faces: Boolean = false, cancel: () -> Unit) {
    var forgot by remember { mutableStateOf(false) }
    val parent = s.ask is PinAsk.Parent
    val parts = LocalApp.current
    val scope = rememberCoroutineScope()
    val activity = LocalActivity.current as? FragmentActivity
    val opens = faces && !parent && parts != null && activity != null
    val finger = opens && parts.finger.isOn(s.profile) && remember { FingerDoor.ready(activity) }
    fun done() {
        // Another question may come in its place at once.
        if (app.screen == s) app.back()
        when (val ask = s.ask) { is PinAsk.Own -> ask.then(); is PinAsk.Parent -> ask.then(); PinAsk.Set -> Unit }
    }
    var looks by remember { mutableStateOf(false) }
    fun look() {
        if (looks || !finger) return
        looks = true
        scope.launch { try { if (parts.finger.opens(s.profile) { FingerDoor.look(activity, it) } && app.screen == s) done() } finally { looks = false } }
    }
    LaunchedEffect(finger) { look() }
    if (s.ask == PinAsk.Set) return NewPin(tr("Set a PIN"), tr("Pick a 4-digit PIN. You'll be asked for it before this profile opens."), cancel) { app.setPin(s.profile, it); if (app.screen == s) app.back() }
    val spec = Motion.quick.here<Float>()
    AnimatedContent(forgot, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "pad") { off ->
        GatePage {
            if (off) ForgotPin(app, s, { forgot = false }, ::done) else {
                Column(verticalArrangement = Arrangement.spacedBy(18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    DigitPad(
                        if (parent) tr("Grown-ups only") else tr("Enter {name}'s PIN", "name" to s.profile.name),
                        if (parent) tr("Ask a grown-up to enter the parent PIN.") else tr("Profile is locked. Enter the 4-digit PIN to continue."),
                        s.profile, way, { app.pinGuard.waitMs(s.profile.syncId, parent) },
                        if (finger) Triple("touchid", tr("Use fingerprint"), ::look) else null,
                    ) { typed ->
                        // Taken as it is now: another device may set a new one while this is still being asked.
                        val stamp = if (opens) parts.finger.stamp(s.profile) else null
                        app.pinRight(s, typed).also { right -> if (right) { done(); if (opens) offerFinger(parts, activity, s.profile, stamp) } }
                    }
                    Row(Modifier.widthIn(max = 320.dp).fillMaxWidth().rises(way, 0.6f), Arrangement.SpaceBetween) {
                        QuietWords(tr("common.cancel"), go = cancel)
                        // Only the account's password can vouch for someone.
                        if (app.harbor.username != null) QuietWords(tr("Forgot PIN?")) { forgot = true }
                    }
                }
            }
        }
    }
}

/** Asked once, over its Home: whether a finger may open the profile from now on. */
private fun offerFinger(parts: PhoneParts, activity: FragmentActivity, p: TvProfile, stamp: Long?) {
    if (stamp == null || !FingerDoor.ready(activity) || parts.finger.isOn(p) || !parts.finger.asksFirst(p)) return
    parts.scope.launch {
        if (withTimeoutOrNull(10_000) { snapshotFlow { parts.app.onTabs && parts.mine?.profile?.syncId == p.syncId }.first { it } } == null) return@launch
        delay(600)
        if (parts.app.active?.syncId == p.syncId) Says.ask(Question(
            tr("Open {name} with your fingerprint?", "name" to p.name), tr("Everyone whose face or finger opens this device could open the profile too."), tr("Use fingerprint"), dismiss = tr("Not now"),
        ) { parts.finger.allow(p, stamp) })
    }
}

/**
 * Any of a profile's PINs, the parent's for a child, typed before something in Settings that it guards; no finger does.
 * `done`'s word: with the digits, not the password that takes the PIN off.
 */
@Composable
fun ProvePin(app: AppModel, p: TvProfile, title: String, text: String, cancel: () -> Unit, done: (typed: Boolean) -> Unit) {
    var forgot by remember { mutableStateOf(false) }
    val parent = app.profilePins.hasParent(p)
    BackHandler(onBack = cancel)
    val spec = Motion.quick.here<Float>()
    AnimatedContent(forgot, Modifier.fillMaxSize(), { fadeIn(spec) togetherWith fadeOut(spec) }, label = "prove") { off ->
        GatePage {
            if (off) ForgotPin(app, remember { Screen.Pin(p, if (parent) PinAsk.Parent { } else PinAsk.Own { }) }, { forgot = false }) { done(false) } else {
                DigitPad(title, text, p, wait = { app.pinGuard.waitMs(p.syncId, parent) }) { typed -> (app.profilePins.prove(p, typed) == PinAnswer.Right).also { if (it) done(true) } }
                Row(Modifier.widthIn(max = 320.dp).fillMaxWidth(), Arrangement.SpaceBetween) {
                    QuietWords(tr("common.cancel"), go = cancel)
                    if (app.harbor.username != null) QuietWords(tr("Forgot PIN?")) { forgot = true }
                }
            }
        }
    }
}

/** The account's Harbor password takes a forgotten PIN off everywhere. */
@Composable
private fun ForgotPin(app: AppModel, s: Screen.Pin, back: () -> Unit, done: () -> Unit) {
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val page = rememberCoroutineScope()
    val scope = lastingScope()
    val field = remember { FocusRequester() }
    LaunchedEffect(Unit) { field.requestFocus() }
    BackHandler(onBack = back)
    fun send() {
        if (busy || password.isEmpty()) return
        busy = true; error = null
        scope.launch {
            val why = app.forgetPin(s, password)
            busy = false; error = why
            // Put away meanwhile, it opens nothing any more.
            if (!page.isActive) why?.let(::unsaid) else if (why == null) { password = ""; done() }
        }
    }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        Text(tr("Forgot PIN?"), Modifier.semantics { heading() }, style = Type.title2.bold)
        Text(tr("Type the Harbor password for {name}. It takes this PIN off on all your devices.", "name" to app.harbor.username.orEmpty()), color = Theme.inkMuted, style = Type.subheadline, textAlign = TextAlign.Center)
        GateField(password, tr("Your password"), secret = true, kind = ContentType.Password, focus = field, next = ImeAction.Go, enter = ::send) { password = it }
        said(error)?.let { GateWhy(it) }
        MainButton(tr("Take the PIN off"), busy = busy, enabled = password.isNotEmpty(), go = ::send)
        QuietWords(tr("Back"), go = back)
    }
}

/** A new PIN: typed, and typed again. */
@Composable
fun NewPin(title: String, text: String, cancel: () -> Unit, done: (String) -> Unit) {
    var first by remember { mutableStateOf<String?>(null) }
    var missed by remember { mutableStateOf(false) }
    BackHandler(onBack = cancel)
    GatePage {
        Column(verticalArrangement = Arrangement.spacedBy(18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            DigitPad(if (first == null) title else tr("Confirm your PIN"), if (missed) tr("PINs didn't match. Start over.") else if (first == null) text else tr("Type the same 4-digit PIN again.")) { typed ->
                if (first == typed) done(typed) else { missed = first != null; first = if (first == null) typed else null }
                true
            }
            QuietWords(tr("common.cancel"), go = cancel)
        }
    }
}
