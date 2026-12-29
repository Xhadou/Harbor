package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import java.security.MessageDigest
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/*
 * Profile PINs, the same on every device of the account (shared-pins.ts on the Mac), and how
 * often one may be guessed (pin-guard.ts).
 */

/** profile-password.ts, so a PIN set on the Mac opens here and the other way round. */
internal fun pinHash(pin: String): String = sha256("harbor-profile-v1|$pin")

private fun sha256(text: String): String =
    MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

/** A PIN as it travels in a profile's vault: its hash (null: taken off) and when it was changed. */
data class SharedPin(val t: Long, val hash: String?) {
    fun json(): JsonObject = buildJsonObject { put("t", t); put("v", hash?.let(::JsonPrimitive) ?: JsonNull) }

    /** As the Mac's: with the same time, one of the two wins on every device. */
    fun newerThan(other: SharedPin?): Boolean =
        other == null || t > other.t || (t == other.t && hash.orEmpty() > other.hash.orEmpty())

    /** Four digits are quickly found from their hash: it stays out of logs. */
    override fun toString() = "SharedPin(t=$t, ${if (hash == null) "off" else "set"})"

    companion object {
        /** The vault's `pin` or `parentPin`; null when the profile never had one. */
        fun of(vault: JsonElement?, field: String): SharedPin? {
            val o = (vault as? JsonObject)?.get(field) as? JsonObject ?: return null
            val t = (o["t"] as? JsonPrimitive)?.longOrNull ?: return null
            return SharedPin(t, (o["v"] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull)
        }
    }
}

/**
 * The profiles' own PINs on this TV: what the vaults said last, or a change made here on its way
 * there. A PIN set on this TV before PINs travelled is hashed for this TV alone; it still opens
 * its profile, and goes to the other devices the first time it is typed, unless the account has
 * one for the profile by then.
 */
class PinStore(private val prefs: SharedPreferences, private val now: () -> Long = System::currentTimeMillis) {
    /** Read by whatever shows a PIN, so a change shows at once. */
    private var changes by mutableIntStateOf(0)

    private fun alone(id: String): String? = prefs.getString("pin.$id", null)

    fun entry(id: String): SharedPin? {
        val (t, hash) = prefs.getString("sharedPin.$id", null)?.split('|')?.takeIf { it.size == 2 } ?: return null
        return SharedPin(t.toLongOrNull() ?: return null, hash.ifEmpty { null })
    }

    private fun keep(id: String, pin: SharedPin) {
        prefs.edit().putString("sharedPin.$id", "${pin.t}|${pin.hash.orEmpty()}").remove("pin.$id").apply()
        changes++
    }

    fun has(id: String): Boolean {
        changes
        return entry(id)?.let { it.hash != null } ?: (alone(id) != null)
    }

    fun check(id: String, pin: String): Boolean {
        entry(id)?.let { return it.hash == pinHash(pin) }
        if (alone(id) != sha256("harbor-tv|$id|$pin")) return false
        set(id, pin)
        return true
    }

    /** `hash` is asked for `id` from now on, null for none: a child's one PIN, kept for the way in and the way out. */
    internal fun keep(id: String, hash: String?) = keep(id, SharedPin(stamp(id), hash))

    /** Whether the profile opens with the very PIN `hash` stands for. */
    fun same(id: String, hash: String?): Boolean = hash != null && entry(id)?.hash == hash

    private fun stamp(id: String) = maxOf(now(), (entry(id)?.t ?: 0) + 1)

    fun set(id: String, pin: String) = keep(id, SharedPin(stamp(id), pinHash(pin)))
    fun clear(id: String) = keep(id, SharedPin(stamp(id), null))

    /** What the profile's vault says, taken when it is newer than what is known here. */
    fun take(id: String, theirs: SharedPin) {
        if (theirs.newerThan(entry(id))) keep(id, theirs)
    }

    /** The preferences changed under it: whatever shows a PIN looks again. */
    fun changed() { changes++ }

    companion object {
        /** Where the PIN a grown-up holds a child's profile with is kept, beside the profile's own. */
        fun parent(id: String): String = "parent.$id"
    }
}

/**
 * Four digits are quickly run through with a remote, so what keeps a PIN is the waiting: five
 * wrong tries are free, then each one more costs a wait that doubles. Kept in the preferences,
 * so going back or restarting the app doesn't give the tries back.
 */
class PinGuard(private val prefs: SharedPreferences, private val now: () -> Long = System::currentTimeMillis) {
    private fun key(id: String, parent: Boolean) = if (parent) "pinTries.parent.$id" else "pinTries.own.$id"

    private fun read(key: String): Pair<Int, Long> {
        val parts = prefs.getString(key, null)?.split('|')
        return (parts?.getOrNull(0)?.toIntOrNull() ?: 0) to (parts?.getOrNull(1)?.toLongOrNull() ?: 0L)
    }

    private fun write(key: String, wrong: Int, until: Long) = prefs.edit().putString(key, "$wrong|$until").apply()

    /** How long until this PIN may be tried again; 0 when it may be now. */
    fun waitMs(id: String, parent: Boolean): Long {
        val key = key(id, parent)
        val (wrong, until) = read(key)
        val left = until - now()
        if (left <= MAX_WAIT_MS) return maxOf(0, left)
        // The clock was set back: the wait starts over rather than lasting for days.
        write(key, wrong, now() + MAX_WAIT_MS)
        return MAX_WAIT_MS
    }

    /** Runs [verify] unless the PIN has to wait, and counts what it answers. */
    fun guard(id: String, parent: Boolean, verify: () -> Boolean): Boolean {
        if (waitMs(id, parent) > 0) return false
        val key = key(id, parent)
        if (verify()) {
            prefs.edit().remove(key).apply()
            return true
        }
        val wrong = read(key).first + 1
        val over = wrong - FREE_TRIES
        val wait = if (over < 0) 0 else minOf(FIRST_WAIT_MS shl minOf(over, 10), MAX_WAIT_MS)
        write(key, wrong, if (wait > 0) now() + wait else 0)
        return false
    }

    /** The PIN is off: the tries against it count for nothing any more. */
    fun forget(id: String, parent: Boolean) = prefs.edit().remove(key(id, parent)).apply()

    private companion object {
        const val FREE_TRIES = 5
        const val FIRST_WAIT_MS = 30_000L
        const val MAX_WAIT_MS = 15 * 60_000L
    }
}

/** "30 seconds", "2 minutes": how a wait is said. */
fun waitText(ms: Long): String {
    val seconds = (ms + 999) / 1000
    if (seconds < 60) return if (seconds == 1L) "1 second" else "$seconds seconds"
    val minutes = (seconds + 59) / 60
    return if (minutes == 1L) "1 minute" else "$minutes minutes"
}
