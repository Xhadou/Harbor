package app.harbor.phone.pages.start

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.tv.AppModel

/**
 * What the sign-in page is at. Kept outside the page, which is drawn anew in another language, so that nothing
 * typed is lost.
 */
class Gate(private val app: AppModel, known: Boolean) {
    enum class Form { SignIn, Create, Reset }

    var form by mutableStateOf(if (known) Form.SignIn else Form.Create)
        private set
    /** Ended by something other than a sign-out here. */
    val ended: Boolean get() = app.harborEnded
    var username by mutableStateOf(if (app.harborEnded) app.harbor.username.orEmpty() else "")
    var password by mutableStateOf("")
    var again by mutableStateOf("")
    var key by mutableStateOf("")
        private set

    val busy: Boolean get() = app.busy || app.accountEdits.working
    val note: String? get() = if (form == Form.SignIn) app.error else app.accountEdits.note
    /** A new account's recovery key, to be saved now. */
    val code: String? get() = app.accountEdits.recovery

    val name: String get() = username.trim()
    val nameIsRight: Boolean get() = Regex("[a-zA-Z0-9_]{3,24}").matches(name)
    val differs: Boolean get() = again.isNotEmpty() && again != password
    val ready: Boolean
        get() = when (form) {
            Form.SignIn -> name.isNotEmpty() && password.isNotEmpty()
            Form.Create -> nameIsRight && password.length >= 8 && again == password
            Form.Reset -> nameIsRight && letters(key).length == 20 && password.length >= 8 && again == password
        }

    fun turn(to: Form) {
        if (busy || to == form) return
        // A password typed for one is not the other's, but signing in and signing up share theirs.
        if (to == Form.Reset || form == Form.Reset) { password = ""; again = ""; key = "" }
        form = to
        hush()
    }

    /** Typing takes back what was said about it. */
    fun hush() { app.error = null; app.accountEdits.note = null }

    /** The key's blocks are told apart while it grows; taking a letter off leaves the rest alone. */
    fun typeKey(new: String) {
        hush()
        key = if (new.length > key.length) letters(new).take(20).chunked(5).joinToString("-") else new
    }

    fun send() {
        if (!ready || busy) return
        hush()
        when (form) {
            Form.SignIn -> app.signInHarbor(name, password)
            Form.Create -> app.accountEdits.createAccount(name, password, again)
            Form.Reset -> recovers?.invoke(app, name, letters(key), password, again)
        }
    }

    fun saved() { password = ""; again = ""; app.accountEdits.finishSignup() }

    companion object {
        /** A new password for the recovery key (`AccountEdits.recover`); the page offers it once this is set. */
        var recovers: ((app: AppModel, username: String, key: String, password: String, again: String) -> Unit)? = null

        internal fun letters(s: String) = s.uppercase(java.util.Locale.ROOT).filter { it in 'A'..'Z' || it in '0'..'9' }
    }
}

/** The model's own messages are its English words, which are also their keys. */
internal fun said(message: String?): String? = message?.let { app.harbor.core.base.Words.current.text(it) }
internal val nameRule: String get() = tr("3 to 24 letters, numbers, or underscores.")
