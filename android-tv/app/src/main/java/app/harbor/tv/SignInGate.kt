package app.harbor.tv

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** What the sign-in page has up. */
internal sealed interface SignInStep {
    /** A code for a phone. */
    data object Phone : SignInStep
    data class Ask(val place: GateDesk.Place) : SignInStep
    /** A new account's recovery key, shown this once; "" when the service sent none. */
    data class Key(val code: String) : SignInStep
}

/**
 * What the sign-in page is at: a code for a phone first; the questions the remote answers, one at a time ([GateDesk]), when
 * they are asked for, or at once when the service has no code to give; and at the end a new account's recovery key.
 */
@Stable
internal class SignInGate(private val model: AppModel) {
    private val edits = model.accountEdits
    /** Signed out by Harbor, it is the same account coming back: only its password is asked for. */
    private val last = model.harbor.username?.takeIf { model.harborEnded && model.harbor.signedIn }

    var desk by mutableStateOf(asks(create = false, named = ""))
        private set
    private var typing by mutableStateOf(false)
    /** The questions were asked for, so Back leads to the code. Ones that are there for want of a code have none behind them. */
    private var chosen by mutableStateOf(false)
    /** The recovery key is said to be saved. */
    var saved by mutableStateOf(false)

    val step: SignInStep
        get() = edits.recovery?.let(SignInStep::Key) ?: if (typing) SignInStep.Ask(desk.place) else SignInStep.Phone
    /** How far in the page is. */
    val depth: Int get() = when (step) { SignInStep.Phone -> 0; is SignInStep.Ask -> 1 + desk.trail.size; is SignInStep.Key -> 20 }

    /** What a phone sent is on its way in, or has let someone in. */
    val working: Boolean get() = step == SignInStep.Phone && (model.busy || model.screen != Screen.HarborLogin)
    /** An answer from a phone is taken: never while somebody types. */
    val listens: Boolean get() = step == SignInStep.Phone && !working

    private fun asks(create: Boolean, named: String) = GateDesk(known = !create, last = last.takeIf { !create }) { d, answer ->
        model.signIn(d) {
            // The desk says it, at the question it is about.
            hush()
            answer(it)
        }
    }.apply { if (username.isEmpty()) username = named }

    private fun hush() { model.error = null; edits.note = null }

    fun type() = ask(create = false)
    fun create() = ask(create = true)
    private fun ask(create: Boolean) {
        if (step != SignInStep.Phone || working) return
        hush()
        // The name stands, a password doesn't.
        desk = asks(create, desk.username.takeIf { it != last }.orEmpty())
        chosen = true
        typing = true
    }

    fun toPhone() {
        if (desk.busy) return
        hush()
        chosen = true
        typing = false
    }

    /** The service has no code to give: said only to somebody who asked for one. */
    fun noCode() {
        if (step != SignInStep.Phone) return
        if (chosen && model.error == null) model.error = "Couldn't get a code for your phone. Check the connection, or sign in here."
        chosen = false
        if (desk.form != GateDesk.Form.SignIn) desk = asks(create = false, desk.username)
        typing = true
    }

    /** Back in the app, the service may be within reach again; what was wrong before goes with the questions. */
    fun returned() {
        if (!typing || chosen || desk.busy || desk.form != GateDesk.Form.SignIn) return
        hush()
        typing = false
    }

    /** Back is taken here. Once an account is made, leaving would lose its key; while Harbor is asked, there is nowhere to go. */
    val takesBack: Boolean get() = edits.recovery != null || typing && (desk.busy || desk.canGoBack || chosen)
    fun back() {
        if (edits.recovery != null || !typing || desk.busy) return
        hush()
        if (desk.canGoBack) desk.back() else if (chosen) toPhone()
    }

    /** On to the new account's profiles. */
    fun proceed() = edits.finishSignup()

    /** What is wrong with the answer, or why the questions are here. */
    val trouble: String? get() = desk.trouble ?: model.error
    fun typed(put: () -> Unit) { put(); desk.touched(); hush() }
}
