package app.harbor.phone.base

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * The account's password was changed, which used its recovery key up, and the next key never came. Kept, also over a
 * start, until someone has a new one before them. `who`: the account that is signed in. No key is ever in here.
 */
class LostRecovery(private val notes: SharedPreferences, private val who: () -> String?) {
    private var marked by mutableStateOf(notes.getString(MARK, null))
    /** It has only just happened, and nobody has said "Not now": told over the whole app. */
    private var tells by mutableStateOf(false)

    val lost: Boolean get() = marked != null && marked == who()?.lowercase()
    val told: Boolean get() = tells && lost

    fun happened() {
        val name = who()?.lowercase() ?: return
        notes.edit().putString(MARK, name).apply()
        marked = name; tells = true
    }

    fun later() { tells = false }

    /** A new key was made and said to be saved. */
    fun settled() {
        notes.edit().remove(MARK).apply()
        marked = null; tells = false
    }

    private companion object { const val MARK = "recoveryLost" }
}
