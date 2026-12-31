package app.harbor.tv

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

// The account's vault key from Settings › Harbor account (vault-keys.ts on the Mac): turning the
// vault on, a new recovery key, a new password, and handing the key to a new device.

private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
private fun JsonElement?.long(): Long? = (this as? JsonPrimitive)?.longOrNull
private fun keysOf(state: JsonArray): JsonObject? = state.firstOrNull { (it as? JsonObject)?.get("key").text() == Vault.KEYS } as? JsonObject

/** Whether this device kept what the password unlocks the vault with, at a sign-in. */
val Vault.knowsPassword: Boolean get() = harbor.accountId?.let(::passwordKey) != null

/**
 * The first device on the account: a new key, and the recovery key to show once. Null when the
 * account has a key already, which this device then has to be given. `sends`: as for [newRecoveryKey].
 */
suspend fun Vault.setUp(sends: (seal: String) -> Unit = {}): String? {
    val account = harbor.accountId ?: return null
    val raw = VaultCrypto.newVaultKey()
    val code = VaultCrypto.randomCode(VaultCrypto.RECOVERY_CODE_LENGTH)
    val doc = passwordKey(account)?.let { vaultKeysDoc(raw, it, account, code) } ?: recoveryWrap(raw, code, account, JsonObject(emptyMap()))
    sealOf(doc)?.let(sends)
    if (putKeys(0L, doc) != null) return null
    // Someone else may have signed in meanwhile: nothing of this account is kept for them.
    if (harbor.accountId == account) {
        wrote(Vault.KEYS, doc, 0L)
        store(raw)
    }
    return code
}

/** What the recovery key locks, as the account has it: another one with every new recovery key, and no secret. */
private fun sealOf(keys: JsonElement?): String? = ((keys as? JsonObject)?.get("recovery") as? JsonObject)?.get("ct").text()

/** The lock of the recovery key the account goes by, as far as this device knows. */
val Vault.recoverySeal: String? get() = sealOf(keysHere)

/**
 * Sends the account's keys: null once they are there, else what another device put there. Where the
 * answer was lost they may have arrived all the same, and with them a recovery key nobody has seen.
 */
private suspend fun Vault.putKeys(rev: Long, doc: JsonObject): JsonObject? = try {
    sync.push(Vault.KEYS, rev, doc)
} catch (e: HarborException) {
    if (!e.retryable) throw e
    val there = try {
        keysOf(sync.state())
    } catch (stopped: kotlinx.coroutines.CancellationException) {
        throw stopped
    } catch (_: Exception) {
        throw e
    }
    if (sealOf(there?.get("value")) != sealOf(doc)) throw e
    null
}

/**
 * A new recovery key for the same vault key; the old one stops working. Null when this device doesn't hold the key.
 * `sends` is told the new one's lock before it goes out: from then on it may be the account's, whatever comes back.
 */
suspend fun Vault.newRecoveryKey(sends: (seal: String) -> Unit = {}): String? {
    val account = harbor.accountId ?: return null
    val raw = usableKey() ?: return null
    val code = VaultCrypto.randomCode(VaultCrypto.RECOVERY_CODE_LENGTH)
    var current = keysOf(sync.state())
    repeat(4) {
        if (harbor.accountId != account) return null
        val value = current?.get("value") as? JsonObject
        // Another device put a different key in meanwhile: this one is no longer the account's.
        if (value != null && value["kid"].text() != VaultCrypto.keyIdOf(raw)) return null
        val next = recoveryWrap(raw, code, account, value ?: JsonObject(emptyMap()))
        sealOf(next)?.let(sends)
        val rev = current?.get("rev").long() ?: 0L
        current = putKeys(rev, next) ?: run {
            if (harbor.accountId == account) wrote(Vault.KEYS, next, rev)
            return code
        }
    }
    return null
}

private fun recoveryWrap(raw: ByteArray, code: String, account: String, over: JsonObject): JsonObject {
    val kid = VaultCrypto.keyIdOf(raw)
    val (salt, sealed) = VaultCrypto.wrapWithRecovery(raw, code, account)
    return JsonObject(over + mapOf(
        "kid" to JsonPrimitive(kid),
        "recovery" to buildJsonObject { put("v", 1); put("kid", kid); put("salt", salt); put("iv", sealed.iv); put("ct", sealed.ct) },
    ))
}

/**
 * After a new password: locks the key with it, where this device holds the key and the account's
 * copy doesn't open with the password any more. `state` is what was just pulled.
 */
suspend fun Vault.settlePassword(state: JsonArray) {
    val account = harbor.accountId ?: return
    val wrapKey = passwordKey(account) ?: return
    val raw = usableKey() ?: return
    val current = keysOf(state) ?: return
    val doc = current["value"] as? JsonObject ?: return
    val kid = VaultCrypto.keyIdOf(raw)
    if (doc["kid"].text() != kid || openedWithPassword(account) != null) return
    val wrap = VaultCrypto.wrapWithPassword(raw, wrapKey, account)
    val next = JsonObject(doc + ("password" to buildJsonObject { put("v", 1); put("kid", kid); put("iv", wrap.iv); put("ct", wrap.ct) }))
    val rev = current["rev"].long() ?: 0L
    if (sync.push(Vault.KEYS, rev, next) == null && harbor.accountId == account) wrote(Vault.KEYS, next, rev)
}

/**
 * The code a new device shows, typed here: the key goes to it. Its name, or null when no device
 * is asking with that code (yet).
 */
suspend fun Vault.approveLink(input: String): String? {
    val raw = usableKey() ?: return null
    val code = VaultCrypto.normalizeCode(input, VaultCrypto.LINK_CODE_LENGTH) ?: return null
    var name: String? = null
    editLink { requests, responses ->
        // Run again on a conflict, when the one it answered may have gone.
        name = null
        for (e in requests.values) {
            val o = e as? JsonObject ?: continue
            val request = VaultCrypto.LinkRequest(o["id"].text() ?: continue, o["pub"].text() ?: continue, o["name"].text().orEmpty(), o["at"].long() ?: continue, o["mac"].text() ?: continue)
            val a = withContext(Dispatchers.Default) { VaultCrypto.answer(request, code, raw, now()) } ?: continue
            responses[a.id] = buildJsonObject { put("id", a.id); put("pub", a.pub); put("iv", a.iv); put("ct", a.ct); put("mac", a.mac); put("at", a.at) }
            name = request.name
            break
        }
    }
    return name
}

/** Takes the profile's Stremio login out of its vault (a sign-out here), as long as it is still the one meant. */
suspend fun Vault.clearStremio(syncId: String, authKey: String): Boolean = editSealedIf(syncId, "vault") { next ->
    if ((next["stremio"] as? JsonObject)?.get("authKey").text() != authKey) return@editSealedIf false
    next.remove("stremio")
    true
}

/** The parent PIN of a kid profile as its vault carries it, with when it was changed. */
fun Vault.sharedParentPin(syncId: String): SharedPin? = SharedPin.of(open(syncId, "vault"), "parentPin")

/** Seals a child's PINs set or taken off here, unless another device changed them later. */
suspend fun Vault.writeKidPins(syncId: String, parent: SharedPin?, own: SharedPin?): Boolean = editSealedIf(syncId, "vault") { next ->
    var changed = false
    for ((field, pin) in listOf("parentPin" to parent, "pin" to own)) {
        if (pin == null || !pin.newerThan(SharedPin.of(JsonObject(next), field))) continue
        next[field] = pin.json()
        changed = true
    }
    changed
}
