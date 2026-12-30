package app.harbor.phone.pages.start

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.tv.PinAsk

/** What a question for a PIN comes to, answered by the digits, a finger or the password. `stands`: the model still asks it. */
class PinFlow(private val ask: PinAsk, private val stands: () -> Boolean, private val back: () -> Unit) {
    private var over = false
    private var looks = false

    /** Answered: the page goes first, for another question may come in its place at once. A finger and the last digit may both get here. */
    fun done() {
        if (over) return
        over = true
        if (stands()) back()
        when (ask) { is PinAsk.Own -> ask.then(); is PinAsk.Parent -> ask.then(); PinAsk.Set -> Unit }
    }

    /** Asks for a finger, once at a time. */
    suspend fun look(opens: suspend () -> Boolean) {
        if (looks) return
        looks = true
        try { if (opens() && stands()) done() } finally { looks = false }
    }
}

/** "Forgot PIN?": the password on its way. `take` says why the PIN couldn't be taken off, null once it is. */
class ForgotFlow(private val take: suspend (String) -> String?, private val tells: (String) -> Unit, private val done: () -> Unit) {
    var password by mutableStateOf("")
    var busy by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    /** Put away, it opens nothing any more; what went wrong is told all the same. */
    var away = false

    suspend fun send() {
        if (busy || password.isEmpty()) return
        busy = true; error = null
        val why = try { take(password) } finally { busy = false }
        error = why
        if (away) why?.let(tells) else if (why == null) { password = ""; done() }
    }
}
