package app.harbor.tv

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class HarborSignupTest {
    @Test fun wrapOpensWithExistingUnwrap() {
        val raw = VaultCrypto.newVaultKey()
        val wrapKey = ByteArray(32) { (it * 7 + 3).toByte() }
        val code = VaultCrypto.randomCode(VaultCrypto.RECOVERY_CODE_LENGTH)
        val doc = vaultKeysDoc(raw, wrapKey, "acct-1", code)
        assertEquals(VaultCrypto.keyIdOf(raw), doc["kid"]!!.jsonPrimitive.content)

        // vault-crypto.ts isPasswordWrap / isRecoveryWrap: v is the number 1, and the key's id rides along.
        val password = doc["password"] as JsonObject
        val recovery = doc["recovery"] as JsonObject
        fun f(o: JsonObject, k: String) = o[k]!!.jsonPrimitive.content
        assertEquals(true, password["v"]!!.jsonPrimitive.isString.not())
        assertEquals("1", f(password, "v"))
        assertEquals("1", f(recovery, "v"))

        // What Vault.unlockWithPassword and unlockWithRecovery already open.
        assertArrayEquals(raw, VaultCrypto.unwrapWithPassword(f(password, "kid"), f(password, "iv"), f(password, "ct"), wrapKey, "acct-1"))
        assertArrayEquals(raw, VaultCrypto.unwrapWithRecovery(f(recovery, "kid"), f(recovery, "salt"), f(recovery, "iv"), f(recovery, "ct"), code, "acct-1"))
        // Bound to its account and its password.
        assertNull(VaultCrypto.unwrapWithPassword(f(password, "kid"), f(password, "iv"), f(password, "ct"), wrapKey, "acct-2"))
        assertNull(VaultCrypto.unwrapWithPassword(f(password, "kid"), f(password, "iv"), f(password, "ct"), ByteArray(32), "acct-1"))
    }

    @Test fun checksWhatTheMacChecks() {
        assertNull(signupProblem("sam_1", "longenough", "longenough"))
        assertNotNull(signupProblem("sa", "longenough", "longenough"))
        assertNotNull(signupProblem("sam smith", "longenough", "longenough"))
        assertNotNull(signupProblem("sam", "short", "short"))
        assertNotNull(signupProblem("sam", "longenough", "longenougH"))
    }
}
