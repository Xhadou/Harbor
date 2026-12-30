package app.harbor.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import app.harbor.tv.GateDesk.Ask
import app.harbor.tv.GateDesk.Form
import app.harbor.tv.GateDesk.Place
import kotlinx.coroutines.delay

/** Into Harbor: with a phone, or one question at a time with the remote ([SignInGate]); then a new account's recovery key. */
@Composable
fun HarborLoginScreen(model: AppModel) {
    val gate = remember { SignInGate(model) }
    // On its way out the page stays as it was.
    val up = model.screen == Screen.HarborLogin
    val working = gate.working

    val ask = remember { SetupAsk("Set up your TV", "Signs this TV in to your Harbor account.", model.host.deviceName) }
    var tries by remember { mutableStateOf(0) }
    val line = phoneLine(model, ask.takeIf { gate.listens }, tries, CODE_PATIENCE_MS, inFront = true) { model.setUpFromPhone(it); tries++ }
    // After standby a TV is often back before its network is: where a code was shown, a few more tries.
    var spare by remember { mutableStateOf(0) }
    LaunchedEffect(line.session) { if (line.session != null) spare = 3 }
    LaunchedEffect(line, line.unreachable) {
        if (!line.unreachable) return@LaunchedEffect
        if (spare > 0) { spare--; delay(3_000); line.retry() } else gate.noCode()
    }
    LifecycleEventEffect(Lifecycle.Event.ON_START) { gate.returned() }
    BackHandler(up && gate.takesBack) { gate.back() }

    // Kept as it was while someone is signed in: the reason goes with the first step of it, and the page would jump.
    val note = kept(up && !working && !gate.desk.busy, signInNote(model))
    val page = kept(up, gate.step)
    val code = CodeState.of(line.session, "Signing in…".takeIf { working })
    StepFrame(model, page, kept(up, gate.depth), count(gate.desk.form, page), placed = page == SignInStep.Phone) { p ->
        val here = up && p == page
        when (p) {
            SignInStep.Phone -> PhoneStep(kept(here, code), kept(here, model.error), note, here, gate::type, gate::create)
            is SignInStep.Ask -> AskStep(gate, p.place, here, note)
            is SignInStep.Key -> KeyStep(p.code, gate.saved, here, { gate.saved = it }, gate::proceed)
        }
    }
}

/**
 * How long a code may take before the form is there instead. The request has its own, shorter limit
 * (PhoneHandover.kt); this is for what that can't stop, a name server that doesn't answer, with room
 * for a slow TV to work the code out.
 */
private const val CODE_PATIENCE_MS = 20_000L

/** Why this TV asks for a sign-in, where there is more to say than that it needs one. */
private fun signInNote(model: AppModel): String? = when {
    model.harborEnded && model.harbor.signedIn -> "Harbor signed this TV out. Sign in again to go on."
    model.bringsAlong -> "Harbor now needs an account. What is on this TV moves into it."
    else -> null
}

/** The recovery key at the end counts as a step too. */
private fun count(form: Form, page: SignInStep): StepCount {
    val all = form.asks.size + if (form == Form.SignIn) 0 else 1
    return StepCount(all, when (page) { is SignInStep.Ask -> form.asks.indexOf(page.place.ask); is SignInStep.Key -> all - 1; SignInStep.Phone -> null })
}

/** One question. `here`: the desk is at this one, not on by now while this still leaves. */
@Composable
private fun AskStep(gate: SignInGate, place: Place, here: Boolean, note: String?) = StepColumn {
    val desk = gate.desk
    val busy = kept(here, desk.busy)
    val trouble = kept(here, gate.trouble)
    val name = kept(here, desk.name)
    val first = place == desk.start
    val go = { if (here) desk.next() }
    StepHead(title(place)) { text(place, note, name.takeIf { first })?.let { StepText(it, if (place == Place(Form.Reset, Ask.Name)) TwoLines else Modifier) } ?: StepName(name) { if (here) desk.rename() } }
    if (place.ask == Ask.Agree) {
        StepText("We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password.", Modifier.padding(top = 10.dp).stepPart(2))
        StepWord("By creating an account you agree to the Terms of Use and the Privacy Policy,\nat github.com/Xhadou/Harbor.", null, Modifier.stepPart(2))
        StepButton("Create my account", Modifier.padding(top = 22.dp).stepPart(3).focusRequester(stepFocus(here)), busy, go = go)
        StepWord(null, trouble, Modifier.stepPart(3))
        return@StepColumn
    }
    val lit = kept(here, desk.answers(place.ask))
    val field = Modifier.padding(top = 6.dp).stepPart(2)
    fun typed(put: () -> Unit) { if (here) gate.typed(put) }
    when (place.ask) {
        Ask.Name -> StepField(kept(here, desk.username), "Username", here, lit, field, busy, go = go) { typed { desk.username = it } }
        Ask.Key -> StepField(kept(here, desk.keyLetters), "Recovery key", here, lit, field, busy, blocks = 5, go = go) { typed { desk.pasteKey(it) } }
        Ask.Password -> StepField(
            kept(here, desk.password), if (place.form == Form.Reset) "New password" else "Password", here, lit, field, busy, secret = true, last = place.form == Form.SignIn, go = go,
        ) { typed { desk.password = it } }
        else -> StepField(kept(here, desk.again), "Re-enter password", here, lit, field, busy, secret = true, last = place.form == Form.Reset, go = go) { typed { desk.again = it } }
    }
    StepWord(GateDesk.rule(place), trouble, Modifier.stepPart(3))
    Row(Modifier.padding(top = 8.dp).asideWhileTyping().stepPart(4), Arrangement.spacedBy(6.dp)) {
        when {
            place == Place(Form.SignIn, Ask.Name) -> StepLink("Create account") { if (here) desk.turn(Form.Create) }
            place == Place(Form.SignIn, Ask.Password) -> StepLink("Forgot password?") { if (here) desk.turn(Form.Reset) }
            place.ask == Ask.Name -> StepLink("Sign in instead") { if (here) desk.turn(Form.SignIn) }
        }
        // On the page's first question, whichever that is.
        if (place.form == Form.SignIn && (place.ask == Ask.Name || first)) StepLink("Use your phone") { if (here) gate.toPhone() }
    }
}

/** Words of two lines fill the room under the question; this keeps them as far from it as one line is. */
internal val TwoLines = Modifier.padding(top = 7.dp)

private fun title(p: Place): String = when (p.ask) {
    Ask.Name -> if (p.form == Form.Create) "Choose a username" else "What's your username?"
    Ask.Key -> "What's your recovery key?"
    Ask.Password -> when (p.form) { Form.SignIn -> "What's your password?"; Form.Create -> "Choose a password"; Form.Reset -> "Choose a new password" }
    Ask.Again -> "Enter it again"
    Ask.Agree -> "One last thing"
}

/** What a first step has to say; later ones say whose account it is. `again`: it is that account's, signed out by Harbor. */
private fun text(p: Place, note: String?, again: String?): String? = when {
    p == Place(Form.SignIn, Ask.Password) && again != null && note != null -> "Harbor signed this TV out. Enter the password for $again to go on."
    p.ask != Ask.Name -> null
    p.form == Form.Reset -> "Enter your username and the recovery key you saved. We'll set a new password and sign you in."
    note != null -> note
    p.form == Form.SignIn -> "Sign in to pick up where you left off."
    else -> "Keep your settings and profiles in sync across your devices."
}

/** A new account's recovery key, shown this once: on only when it is said to be saved. An account whose key didn't come has none to save. */
@Composable
private fun KeyStep(code: String, saved: Boolean, here: Boolean, save: (Boolean) -> Unit, go: () -> Unit) = StepColumn {
    val first = stepFocus(here)
    if (code.isEmpty()) {
        StepHead("Your account is ready") { StepText("Your profiles, library and progress now follow you to every device.") }
        StepButton("Continue", Modifier.padding(top = 22.dp).stepPart(2).focusRequester(first)) { if (here) go() }
        return@StepColumn
    }
    val on = remember { FocusRequester() }
    // Said to be saved, it is one more press on.
    LaunchedEffect(saved) { if (saved) on.take() }
    StepHead("Save your recovery code") { StepText("This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe.", TwoLines) }
    StepCode(code, Modifier.padding(top = 26.dp).stepPart(2))
    StepTick("I've saved my recovery code somewhere safe.", saved, Modifier.padding(top = 22.dp).stepPart(3).focusRequester(first)) { if (here) save(!saved) }
    StepButton("Continue", Modifier.padding(top = 14.dp).stepPart(4).focusRequester(on), enabled = saved) { if (here) go() }
}
