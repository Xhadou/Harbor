package app.harbor.phone.pages.start

import android.content.ClipboardManager
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentDataType
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.autofill.FillableData
import androidx.compose.ui.autofill.createFromText
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDataType
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.fillableData
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.onFillData
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.compose.animation.core.animateFloatAsState
import app.harbor.core.base.tr
import app.harbor.phone.base.LocalApp
import app.harbor.phone.base.PhoneParts
import app.harbor.phone.look.Motion
import app.harbor.phone.look.Symbol
import app.harbor.phone.look.Text
import app.harbor.phone.look.Theme
import app.harbor.phone.look.Type
import app.harbor.phone.look.here
import app.harbor.phone.look.medium
import app.harbor.phone.look.press
import app.harbor.phone.pages.tv.TvWaits
import app.harbor.phone.pages.tv.hasCamera
import app.harbor.tv.GateDesk
import app.harbor.tv.GateDesk.Ask
import app.harbor.tv.GateDesk.Form
import app.harbor.tv.GateDesk.Place
import app.harbor.tv.Screen

private const val REPO = "https://github.com/Xhadou/Loaf"

/** Into Loaf, one question at a time (GateDesk): sign in, make an account or reset a forgotten password; then its recovery key when it is new, and what opens its sign-ins. */
@Composable
fun SignInPage(parts: PhoneParts, gate: Gate) {
    val app = parts.app
    val desk = gate.desk; val keys = gate.keys
    val out = app.stack.firstOrNull() == Screen.HarborLogin
    val up = out || parts.asksKey
    val code = gate.code
    // On its way out it stays as it was.
    val page = kept(up, if (!out) StepPage.Key(keys.at) else if (code != null) StepPage.Code(code) else StepPage.Ask(desk.place))
    val enter = { parts.signsIn = false }
    when (page) {
        is StepPage.Ask -> BackHandler(desk.trail.isNotEmpty()) { desk.back() }
        // There is an account by now, and leaving here would lose its key.
        is StepPage.Code -> BackHandler { }
        is StepPage.Key -> if (up) KeyWork(app, keys, enter, enter)
    }
    StepFrame(
        page, depth = when (page) { is StepPage.Ask -> desk.trail.size; is StepPage.Code -> 20; is StepPage.Key -> 21 + keys.depth }, up = up,
        // Beside a link that leads to the same place there is no arrow; the system's back goes there all the same.
        back = if (page is StepPage.Ask && page.place.ask != Ask.Name && desk.canGoBack) desk::back else null,
        count = count(desk.form, page), speaks = true,
    ) { p ->
        val here = up && p == page
        when (p) {
            is StepPage.Ask -> AskStep(gate, p.place, here)
            is StepPage.Code -> CodeStep(gate, p.code)
            is StepPage.Key -> KeyPane(keys, p.at, here, skips = true, leave = null, enter)
        }
    }
    if (page is StepPage.Ask && page.place.ask != Ask.Name) NameForPasswords(desk)
    if (page is StepPage.Ask && page.place.ask == Ask.Name && page.place.form == Form.SignIn) PasswordForNames(desk)
}

/** The recovery key at the end counts as a step too. */
private fun count(form: Form, page: StepPage): StepCount {
    val all = form.asks.size + if (form == Form.SignIn) 0 else 1
    return StepCount(all, when (page) { is StepPage.Ask -> form.asks.indexOf(page.place.ask); is StepPage.Code -> all - 1; is StepPage.Key -> null })
}

/** The name a password is for: what keeps passwords finds it beside the field, though it was asked for a step before. */
@Composable
private fun NameForPasswords(desk: GateDesk) = Box(Modifier.size(1.dp).semantics {
    contentType = if (desk.form == Form.Create) ContentType.NewUsername else ContentType.Username
    contentDataType = ContentDataType.Text
    FillableData.createFromText(desk.name)?.let { fillableData = it }
    onFillData { new -> new.textValue?.takeIf { desk.form == Form.SignIn && !desk.busy }?.let { desk.username = it.toString() } != null }
    hideFromAccessibility()
})

/** The password for the name being asked for: filled here, it is there when its own step comes. */
@Composable
private fun PasswordForNames(desk: GateDesk) = Box(Modifier.size(1.dp).semantics {
    contentType = ContentType.Password
    contentDataType = ContentDataType.Text
    FillableData.createFromText(desk.password)?.let { fillableData = it }
    onFillData { new -> new.textValue?.takeIf { !desk.busy }?.let { desk.password = it.toString() } != null }
    hideFromAccessibility()
})

// ------------------------------------------------------------ one question

/** `here`: the desk is at this one, not on by now while this still leaves. */
@Composable
private fun AskStep(gate: Gate, place: Place, here: Boolean) = Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
    val desk = gate.desk
    val busy = kept(here, desk.busy)
    val trouble = said(desk.trouble.takeIf { here })
    val go = { if (here) desk.next() }
    // Where somebody comes in, not where a password is reset.
    val tvs = LocalApp.current?.tvs?.takeIf { place.ask == Ask.Name && place.form != Form.Reset }
    val waits = kept(here, tvs?.waitsForSignIn == true)
    StepHead(title(place)) {
        Swap(waits) { tv -> if (tv) TvWaits() else text(gate, place)?.let { StepText(it) } ?: Who(kept(here, desk.name), !busy, desk::rename) }
    }
    if (place.ask == Ask.Agree) {
        StepText(tr("We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password."), Modifier.padding(top = 4.dp).stepPart(2))
        Text(agreed(), Modifier.padding(top = 8.dp).stepPart(2), Theme.inkSubtle, style = Type.footnote, textAlign = TextAlign.Center)
        // Where there are keys to press, theirs is this one and not the way back, once the field before has let go.
        val button = remember { FocusRequester() }
        LaunchedEffect(here) { if (here) { withFrameNanos { }; button.requestFocus() } }
        StepButton(tr("Create my account"), Modifier.padding(top = 24.dp).stepPart(3).focusRequester(button), busy, go = go)
        StepWord(null, trouble, Modifier.padding(top = 10.dp).stepPart(3))
        return@Column
    }
    val focus = stepFocus(here)
    val lit = kept(here, desk.answers(place.ask))
    val field = Modifier.fieldGap().stepPart(2)
    fun typed(put: () -> Unit) { if (here) { put(); desk.touched() } }
    val new = place.form != Form.SignIn
    when (place.ask) {
        Ask.Name -> StepField(kept(here, desk.username), tr("Username"), focus, lit, field, busy, kind = if (place.form == Form.Create) ContentType.NewUsername else ContentType.Username, go = go) { typed { desk.username = it } }
        Ask.Key -> {
            // It is typed in the clear.
            HiddenAway()
            StepField(kept(here, desk.keyLetters), tr("Recovery key"), focus, lit, field, busy, blocks = 5, go = go) { typed { desk.pasteKey(it) } }
        }
        Ask.Password -> StepField(
            kept(here, desk.password), if (place.form == Form.Reset) tr("New password") else tr("Password"), focus, lit, field, busy, secret = true,
            kind = if (new) ContentType.NewPassword else ContentType.Password, last = !new, go = go,
        ) { typed { desk.password = it } }
        else -> StepField(kept(here, desk.again), tr("Re-enter password"), focus, lit, field, busy, secret = true, kind = ContentType.NewPassword, last = place.form == Form.Reset, go = go) { typed { desk.again = it } }
    }
    StepWord(GateDesk.rule(place), trouble, Modifier.padding(top = 10.dp).stepPart(3))
    val context = LocalContext.current
    val link: Pair<String, () -> Unit>? = when {
        place == Place(Form.SignIn, Ask.Name) -> tr("Create account") to { desk.turn(Form.Create) }
        place == Place(Form.SignIn, Ask.Password) -> tr("Forgot password?") to { desk.turn(Form.Reset) }
        place.ask == Ask.Name -> tr("Sign in instead") to { desk.turn(Form.SignIn) }
        place.ask == Ask.Key -> tr("Paste") to { copied(context)?.let { typed { desk.pasteKey(it) } }; focus.requestFocus() }
        else -> null
    }
    if (link != null) StepLink(link.first, Modifier.stepPart(4), !busy) { if (here) link.second() }
    val typing = LocalFocusManager.current
    if (tvs != null && context.hasCamera()) Swap(!waits, Modifier.stepPart(5)) { if (it) StepLink(tr("Set up a TV"), enabled = !busy, symbol = "tv") { if (here) { typing.clearFocus(); tvs.scan() } } }
}

/** One thing in the place of another, with nothing around them moved for it. */
@Composable
private fun Swap(on: Boolean, modifier: Modifier = Modifier, of: @Composable (Boolean) -> Unit) {
    val spec = Motion.quick.here<Float>()
    AnimatedContent(on, modifier, { fadeIn(spec) togetherWith fadeOut(spec) using SizeTransform(clip = false) }, Alignment.Center, "swap") { of(it) }
}

private fun copied(context: Context): String? =
    (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString()?.takeIf { it.isNotBlank() }

private fun title(p: Place): String = when (p.ask) {
    Ask.Name -> if (p.form == Form.Create) tr("Choose a username") else tr("What's your username?")
    Ask.Key -> tr("What's your recovery key?")
    Ask.Password -> when (p.form) { Form.SignIn -> tr("What's your password?"); Form.Create -> tr("Choose a password"); Form.Reset -> tr("Choose a new password") }
    Ask.Again -> tr("Enter it again")
    Ask.Agree -> tr("One last thing")
}

/** What a first step has to say; later ones say whose account it is. */
private fun text(gate: Gate, p: Place): String? = when {
    gate.ended && p == gate.desk.start -> tr("You've been signed out.") + " " + tr("Nothing on this device is syncing. Sign in again and it carries on.")
    p.ask != Ask.Name -> null
    p.form == Form.SignIn -> tr("Sign in to pick up where you left off.")
    p.form == Form.Create -> tr("Keep your settings and profiles in sync across your devices.")
    else -> tr("Enter your username and the recovery key you saved. We'll set a new password and sign you in.")
}

/** Whose account it is, a press away from being another. */
@Composable
private fun Who(name: String, enabled: Boolean, go: () -> Unit) = Row(
    Modifier.press(enabled, tr("Change"), go = go).semantics(mergeDescendants = true) { contentDescription = tr("Username"); stateDescription = name }.heightIn(min = 48.dp).padding(horizontal = 14.dp),
    Arrangement.spacedBy(7.dp), Alignment.CenterVertically,
) {
    Text(name, Modifier.weight(1f, fill = false), Theme.inkMuted, style = Type.callout.medium, overflow = TextOverflow.Ellipsis, maxLines = 1)
    Symbol("pencil.line", size = 15.dp, tint = Theme.inkMuted)
}

/** What making an account agrees to, with both documents a press away; their names stand where the language puts them. */
private fun agreed(): AnnotatedString = buildAnnotatedString {
    val pages = mapOf("{terms}" to (tr("Terms of Use") to "$REPO/blob/HEAD/TERMS.md"), "{privacy}" to (tr("Privacy Policy") to "$REPO/blob/HEAD/PRIVACY.md"))
    var rest = tr("By creating an account you agree to the {terms} and the {privacy}.", "terms" to "{terms}", "privacy" to "{privacy}")
    while (true) {
        val (mark, at) = pages.keys.map { it to rest.indexOf(it) }.filter { it.second >= 0 }.minByOrNull { it.second } ?: break
        append(rest.take(at))
        val (name, address) = pages.getValue(mark)
        withLink(LinkAnnotation.Url(address, TextLinkStyles(SpanStyle(Theme.inkMuted, textDecoration = TextDecoration.Underline)))) { append(name) }
        rest = rest.drop(at + mark.length)
    }
    append(rest)
}

// ------------------------------------------------------------ after the account

/** The recovery key, shown this once: on only when it is said to be saved. */
@Composable
private fun CodeStep(gate: Gate, code: String) = Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
    HiddenAway()
    StepHead(tr("Save your recovery code")) { StepText(tr("This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe.")) }
    // An account whose key didn't come has none to save.
    if (code.isNotEmpty()) Column(Modifier.padding(top = 20.dp).stepPart(2), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) { StepCode(code); CopySecret(code) }
    Saved(gate.saved, Modifier.padding(top = 4.dp).stepPart(3)) { gate.saved = it }
    StepButton(tr("Continue"), Modifier.padding(top = 16.dp, bottom = 16.dp).stepPart(4), enabled = gate.saved || code.isEmpty(), go = gate::proceed)
}

@Composable
private fun Saved(on: Boolean, modifier: Modifier, change: (Boolean) -> Unit) {
    val ticked by animateFloatAsState(if (on) 1f else 0f, Motion.quick.here(), label = "saved")
    Row(modifier.toggleable(on, role = Role.Checkbox, onValueChange = change).heightIn(min = 48.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(22.dp).drawBehind { drawRoundRect(Theme.ink, cornerRadius = CornerRadius(6.5.dp.toPx()), alpha = 0.12f + 0.88f * ticked) }, Alignment.Center) {
            Symbol("checkmark", Modifier.graphicsLayer { alpha = ticked }, 17.dp, Theme.canvas)
        }
        Text(tr("I've saved my recovery code somewhere safe."), Modifier.weight(1f, fill = false), Theme.inkMuted, style = Type.subheadline.medium)
    }
}
