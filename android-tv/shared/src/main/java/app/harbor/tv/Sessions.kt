package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/**
 * This TV in the account's `devices` document, the list Settings › Harbor account shows on
 * the Mac (sessions.ts there, same rules): a heartbeat every ten minutes; a sign-out
 * written by another session counts only when that session was on the account before this
 * one (the order this TV first saw sessions in what the server sent), an inactivity end only
 * when this TV really was idle that long; anything else is refused and marked so.
 */
class Sessions(
    private val prefs: SharedPreferences,
    internal val harbor: HarborAccount,
    private val app: String,
    internal val device: String,
    internal val sync: SyncDocs = HarborSyncDocs(harbor),
    internal val now: () -> Long = System::currentTimeMillis,
) {
    private fun ownKey(account: String) = "session.$account"
    private fun orderKey(account: String) = "sessionOrder.$account"

    internal class Own(val id: String, val signedInAt: Long, val lastActive: Long)

    internal fun readOwn(account: String): Own? = runCatching {
        val o = Parser.parseToJsonElement(prefs.getString(ownKey(account), null) ?: return null).jsonObject
        Own(o.str("id")!!, o.num("signedInAt")!!, o.num("lastActive") ?: 0L)
    }.getOrNull()

    private fun writeOwn(account: String, own: Own?) {
        if (own == null) prefs.edit().remove(ownKey(account)).remove(orderKey(account)).apply()
        else prefs.edit().putString(ownKey(account), buildJsonObject {
            put("id", own.id); put("signedInAt", own.signedInAt); put("lastActive", own.lastActive)
        }.toString()).apply()
    }

    /** Session id → the place it first appeared in; sessions seen in the same pull share one. */
    internal fun readOrder(account: String): MutableMap<String, Long> = runCatching {
        Parser.parseToJsonElement(prefs.getString(orderKey(account), null) ?: "{}").jsonObject
            .mapValues { (_, v) -> v.jsonPrimitive.longOrNull ?: 0L }.toMutableMap()
    }.getOrDefault(mutableMapOf())

    internal fun observe(account: String, sessions: Map<String, JsonObject>): Map<String, Long> {
        val order = readOrder(account)
        val fresh = sessions.keys.filter { it !in order }
        if (fresh.isNotEmpty()) {
            val next = (order.values.maxOrNull() ?: -1L) + 1
            fresh.forEach { order[it] = next }
            prefs.edit().putString(orderKey(account), JsonObject(order.mapValues { JsonPrimitive(it.value) }).toString()).apply()
        }
        return order
    }

    internal fun isOlder(order: Map<String, Long>, older: String?, newer: String): Boolean {
        val a = order[older ?: return false] ?: return false
        val b = order[newer] ?: return false
        return a < b
    }

    internal fun sessionsOf(value: JsonElement?): Map<String, JsonObject> =
        ((value as? JsonObject)?.get("sessions") as? JsonObject)?.mapNotNull { (k, v) -> (v as? JsonObject)?.let { k to it } }?.toMap().orEmpty()

    /** `sessions` over what `value` had, so an entry this version can't make out is written back too. */
    internal fun written(value: JsonObject?, sessions: Map<String, JsonObject>): JsonObject =
        JsonObject((value?.get("sessions") as? JsonObject).orEmpty() + sessions)

    /**
     * After every pull. Returns true when another session signed this TV out: the caller
     * signs out of Harbor and forgets the vault key.
     */
    suspend fun settle(state: JsonArray): Boolean {
        val account = harbor.accountId ?: return false
        val now = now()
        val prior = readOwn(account)
        val own = Own(prior?.id ?: java.util.UUID.randomUUID().toString(), prior?.signedInAt ?: now, now)
        writeOwn(account, own)
        var current = state.firstOrNull { it.jsonObject.str("key") == KEY }?.jsonObject
        observe(account, sessionsOf(current?.get("value")))
        repeat(4) {
            val rev = current?.num("rev") ?: 0L
            val value = current?.get("value") as? JsonObject
            val sessions = sessionsOf(value).toMutableMap()
            val order = readOrder(account)
            val mine = sessions[own.id]
            val limit = ((value?.num("autoEndDays") ?: AUTO_END_DAYS) * DAY_MS)
            val next: JsonObject
            if (mine?.str("endedBy") != null) {
                val idle = now - (prior?.lastActive ?: own.signedInAt) > limit
                val allowed = if (mine.str("endReason") == "inactive") idle else isOlder(order, mine.str("endedBy"), own.id)
                if (allowed) {
                    writeOwn(account, null)
                    return true
                }
                next = entry(own, mine, refused = now)
            } else {
                val fresh = mine != null && mine.str("app") == app && mine.str("os") == os &&
                    now - (mine.num("lastSeen") ?: 0L) < HEARTBEAT_MS
                if (fresh) return false
                next = entry(own, mine, refused = null)
            }
            sessions[own.id] = next
            val doc = JsonObject((value ?: JsonObject(emptyMap())) + ("sessions" to written(value, sessions)))
            current = sync.push(KEY, rev, doc) ?: return false
            observe(account, sessionsOf(current.get("value")))
        }
        return false
    }

    /** At a sign-out on this TV: the other devices drop it from their lists. One try. */
    suspend fun announceSignOut() {
        val account = harbor.accountId ?: return
        val own = readOwn(account) ?: return
        writeOwn(account, null)
        runCatching {
            val current = sync.state().firstOrNull { it.jsonObject.str("key") == KEY }?.jsonObject ?: return
            val value = current["value"] as? JsonObject ?: return
            val sessions = sessionsOf(value).toMutableMap()
            val mine = sessions[own.id] ?: return
            val now = now()
            sessions[own.id] = JsonObject(mine + mapOf(
                "endedBy" to JsonPrimitive(own.id), "endedAt" to JsonPrimitive(now),
                "endReason" to JsonPrimitive("signed-out"), "updatedAt" to JsonPrimitive(now),
            ))
            sync.push(KEY, current.num("rev") ?: 0L, JsonObject(value + ("sessions" to written(value, sessions))))
        }
    }

    private val os get() = "Android ${android.os.Build.VERSION.RELEASE}"

    /** Written over what was there, so what a newer app added to it stays. */
    private fun entry(own: Own, previous: JsonObject?, refused: Long?): JsonObject {
        val now = now()
        return JsonObject(previous.orEmpty() + buildJsonObject {
            put("id", own.id)
            // A name given on another device (Rename on the Mac lists only its own) is kept.
            put("name", previous?.str("name")?.takeIf { it.isNotBlank() } ?: device)
            put("app", app); put("os", os)
            put("signedInAt", own.signedInAt); put("lastSeen", now); put("updatedAt", now)
            put("endedBy", JsonNull); put("endedAt", JsonNull); put("endReason", JsonNull)
            val r = refused ?: previous?.num("endRefusedAt")
            if (r != null) put("endRefusedAt", r) else put("endRefusedAt", JsonNull)
        })
    }

    internal companion object {
        const val KEY = "account:devices"
        const val HEARTBEAT_MS = 10 * 60_000L
        const val DAY_MS = 24 * 3600_000L
        const val AUTO_END_DAYS = 180L
    }
}

private fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
private fun JsonObject.num(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.longOrNull
