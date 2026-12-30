package app.harbor.phone.base

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.harbor.core.base.tr
import app.harbor.phone.look.Says
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * Recovery keys that nobody has saved, kept over a start. There are two, and one doesn't stand in for the other: the
 * account's, for a forgotten password, which only the service makes; and the one for the sealed sign-ins, made here.
 * `who`: the account that is signed in; `seal`: the lock of the second, as the account has it. No key is ever in here.
 */
class LostRecovery(private val notes: SharedPreferences, private val who: () -> String?, private val seal: () -> String?) {
    private var marked by mutableStateOf(notes.getString(MARK, null))
    /** It has only just happened, and nobody has said "OK": told over the whole app. */
    private var tells by mutableStateOf(false)
    private var seals by mutableStateOf(notes.getString(SEALS, null)?.split(' ').orEmpty())

    /** The account's key was used up, or shown and not saved. */
    val lost: Boolean get() = marked != null && marked == who()?.lowercase()
    val told: Boolean get() = tells && lost
    /** The sign-ins' key is one that was made here and not saved. Not so once another device has made the next. */
    val unsaved: Boolean get() = seals.isNotEmpty() && seal() in seals

    /** The account's next key never came. */
    fun happened() { mark(); tells = lost }

    /** The account's key is before someone who hasn't saved it yet. */
    fun shows() = mark()

    private fun mark() {
        val name = who()?.lowercase() ?: return
        notes.edit().putString(MARK, name).commit()
        marked = name
    }

    fun later() { tells = false }

    /** The account's key is saved somewhere. */
    fun settled() {
        notes.edit().remove(MARK).apply()
        marked = null; tells = false
    }

    /** A key made here goes out with this lock. Written down before it does. */
    fun sends(seal: String) {
        seals = seals + seal
        notes.edit().putString(SEALS, seals.joinToString(" ")).commit()
    }

    /** The key made here is saved somewhere. */
    fun saved() {
        notes.edit().remove(SEALS).apply()
        seals = emptyList()
    }

    /** Who a key being made is for. */
    internal val account: String? get() = who()

    private companion object { const val MARK = "recoveryLost"; const val SEALS = "recoverySeals" }
}

/** Makes the key for the sealed sign-ins, whatever becomes of the page it was asked for on: the old one is no good by then. */
class RecoveryKeys(private val scope: CoroutineScope, private val lost: LostRecovery) {
    /** The new one, till someone says it is saved. In memory alone. */
    var fresh by mutableStateOf<String?>(null)
        private set
    private var making: Job? = null

    /** Back once it is made and shown, or it was said why not. `none`: what is said where there was none to make. */
    suspend fun make(none: String?, work: suspend (sends: (String) -> Unit) -> String?) {
        // Asked for again on a page opened anew: a second key would undo the first.
        val now = making?.takeIf { it.isActive } ?: scope.launch {
            val account = lost.account
            try {
                val key = work(lost::sends)
                if (key == null) none?.let { Says.say(it, "exclamationmark.triangle") } else if (lost.account == account) fresh = key
            } catch (e: CancellationException) { throw e } catch (e: Exception) {
                Says.say(tr("Couldn't reach Harbor. Check your connection and try again."), "exclamationmark.triangle")
            }
        }.also { making = it }
        now.join()
    }

    fun saved() { fresh = null; lost.saved() }
}
