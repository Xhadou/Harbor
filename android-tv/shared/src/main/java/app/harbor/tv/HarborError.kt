package app.harbor.tv

import app.harbor.core.base.tr
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * A refusal or failure from Harbor's servers, with `message` already fit to show.
 * `status` is 0 when the servers were not reached at all; `about` which of the things typed it is about,
 * where it is one of them alone.
 */
class HarborException(val status: Int, val code: String?, message: String, val about: TypedPart? = null) : Exception(message) {
    /** Passing trouble (no connection, a busy or restarting server); the same request may get through later. */
    val retryable: Boolean get() = status == 0 || status == 408 || status == 409 || status == 429 || status >= 500
}

/**
 * What went wrong, for the log: its kind and the server's number, never its own words. Those can quote an
 * address with a key in it, or a piece of the answer that couldn't be read.
 */
fun Throwable.forLog(): String = when (this) {
    is HarborException -> "$status $code"
    is HttpError -> "HTTP ${this.code}"
    else -> javaClass.simpleName
}

// The wording of src/lib/account/error-messages.ts, for the codes the service sends.
private val BY_CODE = mapOf(
    "username_taken" to "That username is already taken. Try a different one.",
    "bad_credentials" to "That username and password don't match. Check both and try again.",
    "banned" to "This account has been suspended. Reach out to support if you think that's wrong.",
    "rate_limited" to "Too many attempts in a row. Wait a minute, then try again.",
    "auth_required" to "Please sign in again to continue.",
    "recovery_invalid" to "That username and recovery key don't match.",
    "refresh_invalid" to "Your session expired. Sign in again.",
    "slow_down" to "You're doing that too fast. Wait a moment and try again.",
    "blocked_text" to "That text isn't allowed. Try different wording.",
    "password_too_short" to "Your password needs to be at least 8 characters.",
    "challenge_invalid" to "That verification attempt expired. Start it again.",
    "too_large" to TOO_LARGE,
    "too_many_writes" to "That is too much to sync at once. Try again in a moment.",
)

/** For a page that asks only for the password of the account already signed in. */
internal fun passwordMessage(e: HarborException): String? =
    if (e.code == "bad_credentials") tr("That password isn't right. Try again.") else e.message

private val BY_REASON = mapOf(
    "password_too_short" to "Your password needs to be at least 8 characters.",
    "too-short" to "That name is too short. Use at least 3 characters.",
    "invalid" to "That name has characters that aren't allowed. Stick to letters, numbers, and underscores.",
    "reserved" to "That name is reserved. Pick a different one.",
    "taken" to "That name is already taken. Try another.",
    "profanity" to "Please choose a different name.",
    "max-length" to "That name is too long.",
)

private const val TOO_LARGE = "That is too much to sync. Older entries were dropped, but it still did not fit."
private const val VALIDATION = "Please check the details you entered and try again."
private const val NETWORK = "Couldn't reach Harbor. Check your connection and try again."
private const val UNAVAILABLE = "Harbor isn't answering right now. Try again in a moment."
private const val GENERIC = "Something went wrong. Try again."

/** What to tell the user for a service `{error}` code (and `message` reason), else for the HTTP status alone. */
internal fun accountMessage(code: String?, reason: String?, status: Int): String = tr(plainMessage(code, reason, status))

private fun plainMessage(code: String?, reason: String?, status: Int): String {
    if (code == "validation") return BY_REASON[reason] ?: VALIDATION
    BY_REASON[reason]?.let { return it }
    BY_CODE[code]?.let { return it }
    return when {
        status == 429 -> BY_CODE.getValue("rate_limited")
        status == 401 -> BY_CODE.getValue("auth_required")
        status == 413 -> TOO_LARGE
        status == 408 || status >= 500 -> UNAVAILABLE
        else -> GENERIC
    }
}

/** Which of the things somebody typed. */
enum class TypedPart { Name, Password, Again, Key }

/** What a refusal is about, for a page that asks for one thing at a time; found as [plainMessage] finds its words. */
internal fun typedPart(code: String?, reason: String?): TypedPart? = when (if (code == "validation" || reason in BY_REASON) reason else code) {
    "too-short", "invalid", "reserved", "taken", "profanity", "max-length", "username_taken", "blocked_text" -> TypedPart.Name
    "password_too_short" -> TypedPart.Password
    "recovery_invalid" -> TypedPart.Key
    else -> null
}

/**
 * The failure behind a non-success answer. `body` is JSON `{error, message?}` from the service,
 * but may be anything: Cloudflare answers with an HTML page when it refuses or the service is down.
 */
internal fun apiFailure(status: Int, body: String): HarborException {
    val o = runCatching { Parser.parseToJsonElement(body) }.getOrNull() as? JsonObject
    val code = (o?.get("error") as? JsonPrimitive)?.contentOrNull
    val reason = (o?.get("message") as? JsonPrimitive)?.contentOrNull
    return HarborException(status, code, accountMessage(code, reason, status), typedPart(code, reason))
}

internal fun networkFailure() = HarborException(0, "network", tr(NETWORK))

internal fun unexpectedAnswer() = HarborException(0, "unexpected", tr(GENERIC))

/** Every attempt met a newer revision of the document: others keep writing it. */
internal fun keptRefusing() = HarborException(409, "conflict", tr("Harbor kept refusing the change. Try again in a moment."))

/** Nothing left to give up and the document still doesn't fit. */
internal fun tooLarge() = HarborException(413, "too_large", tr(TOO_LARGE))

/**
 * One renewal at a time. Several requests refused together (a state pull asks two servers at once)
 * must not each renew: every renewal issues a fresh secret, and a stale reply stored last ends
 * the session at its next renewal. A request refused after another one has already renewed
 * simply uses the new token.
 *
 * A renewal the server refused for good is remembered for [REMEMBER_FAILURE_MS], so a run of
 * saves against a dead session does not ask again each time; a signing in forgets it. A renewal
 * that could not reach the server throws instead and is not remembered: the session is still good.
 *
 * A [reset] (signing in or out) ends the session a renewal was started for: that renewal's
 * result, whichever way it went, is discarded. `renew` is given the epoch it runs in and stores
 * what it got through [commitIf], which refuses once the epoch has passed.
 */
internal class Renewals(private val now: () -> Long = System::currentTimeMillis, private val renew: suspend (epoch: Long) -> Boolean) {
    private val lock = Mutex()
    private val gate = Any()
    @Volatile var generation = 0L
        private set
    @Volatile var epoch = 0L
        private set
    @Volatile private var failedAt = NEVER
    /** When a renewal made ahead of a request last found the server out of reach or busy. */
    @Volatile private var troubledAt = NEVER

    /** True when the token is fresh to try again: renewed now, or already renewed since `began` (the generation the request was sent under). */
    suspend fun after401(began: Long): Boolean = lock.withLock {
        when {
            generation != began -> true
            lately(failedAt) -> false
            else -> renewLocked()
        }
    }

    /**
     * Renews before a request whose token has run out, so that it isn't sent just to be refused. A server out of
     * reach or busy is not told of here: the request goes as it is, and those waiting behind don't each try too.
     */
    suspend fun ahead(began: Long): Unit = lock.withLock {
        if (generation != began || lately(failedAt) || lately(troubledAt)) return@withLock
        try {
            renewLocked()
        } catch (e: HarborException) {
            troubledAt = now()
        }
    }

    private fun lately(at: Long) = at != NEVER && now() - at < REMEMBER_FAILURE_MS

    private suspend fun renewLocked(): Boolean {
        val started = epoch
        val renewed = renew(started)
        return synchronized(gate) {
            when {
                epoch != started -> false
                renewed -> { failedAt = NEVER; troubledAt = NEVER; generation++; true }
                else -> { failedAt = now(); false }
            }
        }
    }

    /** Runs `store` unless a [reset] has come since `started`; false when it was refused. */
    fun commitIf(started: Long, store: () -> Unit): Boolean = synchronized(gate) {
        if (epoch != started) false else { store(); true }
    }

    /** A sign-in or sign-out: the session behind an earlier failure, or a renewal still on its way, is gone. */
    fun reset() = synchronized(gate) { epoch++; failedAt = NEVER; troubledAt = NEVER }

    companion object {
        const val REMEMBER_FAILURE_MS = 30_000L
        private const val NEVER = Long.MIN_VALUE
    }
}
