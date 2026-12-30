package app.harbor.tv

/* What the TV asks for, and how a phone answers (PhoneInput.kt shows it, PhoneHandover.kt passes it on). */

data class AskField(val key: String, val label: String, val secret: Boolean = false, val initial: String = "")

sealed interface Ask {
    val title: String
    val hint: String
}

/** Text to paste or type: the answer maps each field's key to what was given. */
data class TextAsk(override val title: String, override val hint: String, val fields: List<AskField>, val help: String? = null, val done: String = "Done") : Ask

/** A sign-in only a browser can do ("mal" or "anilist"): the answer carries the service's tokens. */
data class SignInAsk(override val title: String, override val hint: String, val service: String) : Ask

/** Signing this TV in to Harbor. `device` is what the phone calls it, for whoever holds it to compare. */
data class SetupAsk(override val title: String, override val hint: String, val device: String) : Ask

/** How a phone answers an [Ask]. */
interface Handover {
    /** Opens a session for [ask] on Harbor's service, or null when it can't be reached. */
    suspend fun open(ask: Ask): HandoverSession?
}

interface HandoverSession {
    /** The short code shown on the TV, as "K7QX-4MD2". */
    val code: String
    /** The address the phone opens, which the QR code carries. */
    val url: String
    /** The phone's answer, by field key; null when cancelled or expired. */
    suspend fun await(): Map<String, String>?
    suspend fun cancel()
}

/** No phone: only the remote. */
object NoHandover : Handover {
    override suspend fun open(ask: Ask): HandoverSession? = null
}
