package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/*
 * A Harbor account made on the TV, as the Mac makes one (account/identity.ts `registerIdentity`,
 * then profile-sync/vault-keys.ts `settleWithPassword` on the first pull): the account, then a
 * new vault key locked with the password, so the Mac signing in with that password opens it.
 */

/** The Mac's sign-up form's rule (account-auth-form.tsx); the service allows a little more. */
private val USERNAME = Regex("^[a-zA-Z0-9_]{3,24}$")

/** What is wrong with a new account's details, in the words to show; null when nothing is. */
internal fun signupProblem(username: String, password: String, again: String): GateAnswer.Refused? = when {
    !USERNAME.matches(username) -> GateAnswer.Refused("A username is 3 to 24 letters, numbers or underscores.", TypedPart.Name)
    password.length < 8 -> GateAnswer.Refused("Your password needs to be at least 8 characters.", TypedPart.Password)
    password != again -> GateAnswer.Refused("The two passwords don't match.", TypedPart.Again)
    else -> null
}

/**
 * The account's `vaultkeys` document for a new key `raw` (vault-keys.ts `VaultKeysDoc`): its id,
 * the key under the recovery code and under the password's key. As on the Mac when the vault
 * comes on at sign-up, the recovery code isn't shown: the password opens the key.
 */
internal fun vaultKeysDoc(raw: ByteArray, wrapKey: ByteArray, accountId: String, recoveryCode: String): JsonObject {
    val kid = VaultCrypto.keyIdOf(raw)
    val (salt, recovery) = VaultCrypto.wrapWithRecovery(raw, recoveryCode, accountId)
    val password = VaultCrypto.wrapWithPassword(raw, wrapKey, accountId)
    return buildJsonObject {
        put("kid", kid)
        put("recovery", buildJsonObject { put("v", 1); put("kid", kid); put("salt", salt); put("iv", recovery.iv); put("ct", recovery.ct) })
        put("password", buildJsonObject { put("v", 1); put("kid", kid); put("iv", password.iv); put("ct", password.ct) })
    }
}
