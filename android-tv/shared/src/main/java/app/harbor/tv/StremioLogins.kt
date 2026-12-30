package app.harbor.tv

import app.harbor.core.base.tr

/** Stremio answered, and said no: [message] is its own words for the person signing in. */
class StremioRefused(message: String) : IllegalStateException(message)

/** Why a Stremio sign-in didn't go through. Anything but Stremio's own answer may quote what it was reading, a key even. */
internal fun stremioProblem(e: Throwable): String =
    (e as? StremioRefused)?.message?.takeIf { it.isNotBlank() } ?: tr("Something went wrong. Try again.")

/** Runs a write to a profile's vault: null once it is through, else why not. False from it: this device can't open that vault. */
internal suspend fun vaultProblem(write: suspend () -> Boolean): String? = try {
    if (write()) null else tr("This device needs your key")
} catch (e: kotlinx.coroutines.CancellationException) {
    throw e
} catch (e: Exception) {
    (e as? HarborException)?.message ?: tr("Couldn't reach Harbor. Check your connection and try again.")
}

/**
 * Whether the login typed on this device goes too when `profile` signs out of Stremio. It would be used
 * again at once, and sealed anew for the profile whose login the primary uses (`primary`). `own`: the
 * login its vault had; `holder`: the profile whose login it uses.
 */
internal fun typedLoginGoes(typed: String?, own: String?, profile: String, holder: String, primary: String?): Boolean =
    typed != null && holder == profile && (own == null || own == typed || profile == primary)
