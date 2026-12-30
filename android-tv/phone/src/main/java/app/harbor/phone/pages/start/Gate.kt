package app.harbor.phone.pages.start

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.Words
import app.harbor.tv.AppModel
import app.harbor.tv.GateDesk
import app.harbor.tv.signIn

/**
 * What the sign-in page is at, from the first question to the account's key. Kept outside the page, which is drawn anew
 * in another language, so that nothing typed is lost.
 */
class Gate(private val app: AppModel, known: Boolean, private val keySaved: () -> Unit) {
    /** Ended by something other than a sign-out here. */
    val ended = app.harborEnded
    val desk = GateDesk(known, if (ended) app.harbor.username else null) { desk, answer ->
        app.signIn(desk) {
            // The desk says it now, at the question it is about.
            app.error = null
            app.accountEdits.note = null
            answer(it)
        }
    }
    /** What opens the account's sign-ins, where this phone lacks it. */
    val keys = KeyDesk(app)

    /** A new account's recovery key, to be saved now. */
    val code: String? get() = app.accountEdits.recovery
    /** It is said to be. */
    var saved by mutableStateOf(false)

    /** On from the recovery key. */
    fun proceed() { if (!code.isNullOrEmpty()) keySaved(); app.accountEdits.finishSignup() }
}

/** The model's own messages are its English words, which are also their keys. */
internal fun said(message: String?): String? = message?.let { Words.current.text(it) }
