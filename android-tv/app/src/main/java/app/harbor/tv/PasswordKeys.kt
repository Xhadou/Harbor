package app.harbor.tv

import java.text.Normalizer
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * src/lib/account/password-keys.ts: the password stays on the TV. `authKey` is what the server
 * checks at sign-in; `wrapKey` locks the vault key and is never sent.
 */
class PasswordKeys(val authKey: String, val wrapKey: ByteArray)

private const val ITERATIONS = 600_000
private const val LABEL = "harbor-account-v1"

/** Takes a couple of seconds on a slow TV: call off the main thread. */
fun passwordKeys(username: String, password: String): PasswordKeys {
    // Written out because Android has PBKDF2WithHmacSHA256 only from API 26.
    val mac = Mac.getInstance("HmacSHA256")
    mac.init(SecretKeySpec(Normalizer.normalize(password, Normalizer.Form.NFC).toByteArray(Charsets.UTF_8), "HmacSHA256"))
    var block = mac.doFinal("$LABEL|${username.trim().lowercase()}".toByteArray(Charsets.UTF_8) + byteArrayOf(0, 0, 0, 1))
    val master = block.copyOf()
    repeat(ITERATIONS - 1) {
        block = mac.doFinal(block)
        for (i in master.indices) master[i] = (master[i].toInt() xor block[i].toInt()).toByte()
    }
    fun expand(info: String) = VaultCrypto.hkdf(master, LABEL.toByteArray(), info)
    val authKey = VaultCrypto.toBase64(expand("harbor-auth-v1")).replace('+', '-').replace('/', '_').trimEnd('=')
    return PasswordKeys(authKey, expand("harbor-vault-password-v1"))
}
