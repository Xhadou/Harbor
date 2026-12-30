package app.harbor.tv

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * How the account's copy of what is kept here stands, and Settings' "Sync now" (WatchingDesk.swift's
 * `standing` and `syncNow`). On the main thread.
 */
class AccountSync internal constructor(
    private val vault: Vault,
    /** How many changes the account hasn't got. */
    private val waiting: () -> Int,
    /** Sends them; true when nothing is left. */
    private val send: suspend () -> Boolean,
    /** Reads the account; true when it was reached. */
    private val pull: suspend () -> Boolean,
) {
    sealed interface Standing {
        data object Stuck : Standing
        data object TooLarge : Standing
        data class Waiting(val changes: Int) : Standing
        data class Sent(val at: Long) : Standing
        data object Automatic : Standing
    }

    private var unsent by mutableIntStateOf(0)
    private var stuck by mutableStateOf(false)
    private var reachedAt by mutableStateOf<Long?>(null)

    /** The most pressing first (sync-read.ts). */
    val standing: Standing
        get() = when {
            stuck -> Standing.Stuck
            vault.leftBehind.isNotEmpty() -> Standing.TooLarge
            unsent > 0 -> Standing.Waiting(unsent)
            else -> listOfNotNull(reachedAt, vault.sentAt).maxOrNull()?.let(Standing::Sent) ?: Standing.Automatic
        }

    fun count() { unsent = waiting() }

    /** What waits goes out, and what other devices sent comes in. `also`: what else an app has to send, true when nothing of it is left. */
    suspend fun now(also: suspend () -> Boolean = { true }) {
        val sent = send()
        val told = also()
        val reached = pull()
        count()
        stuck = !sent || !told || !reached
        if (!stuck && unsent == 0) reachedAt = vault.now()
    }

    /** The account was read in passing: what didn't get through before may have by now. */
    internal fun reached() { count(); if (unsent == 0) stuck = false }

    internal fun forget() { unsent = 0; stuck = false; reachedAt = null }
}
