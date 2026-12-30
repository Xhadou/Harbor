package app.harbor.tv

import java.io.ByteArrayInputStream
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import java.util.zip.GZIPInputStream
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * The Mac's account vault (src/lib/profile-sync/vault-crypto.ts), byte for byte: AES-256-GCM,
 * HKDF-SHA256, HMAC-SHA256 and ECDH P-256 with the same labels, so what a Mac sealed opens
 * here and a Mac can answer this TV's link request. Plain JVM, no Android classes, so the
 * unit tests check it against fixtures the TypeScript made.
 */
object VaultCrypto {
    private val random = SecureRandom()

    // ------------------------------------------------------------ encoding
    // android.util.Base64 is missing in unit tests and java.util.Base64 needs API 26.

    private const val B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

    fun toBase64(bytes: ByteArray): String {
        val out = StringBuilder((bytes.size + 2) / 3 * 4)
        var i = 0
        while (i < bytes.size) {
            val b0 = bytes[i].toInt() and 0xff
            val b1 = if (i + 1 < bytes.size) bytes[i + 1].toInt() and 0xff else -1
            val b2 = if (i + 2 < bytes.size) bytes[i + 2].toInt() and 0xff else -1
            out.append(B64[b0 shr 2])
            out.append(B64[((b0 and 3) shl 4) or (if (b1 < 0) 0 else b1 shr 4)])
            out.append(if (b1 < 0) '=' else B64[((b1 and 15) shl 2) or (if (b2 < 0) 0 else b2 shr 6)])
            out.append(if (b2 < 0) '=' else B64[b2 and 63])
            i += 3
        }
        return out.toString()
    }

    fun fromBase64(text: String): ByteArray {
        val clean = text.trimEnd('=')
        val out = java.io.ByteArrayOutputStream(clean.length * 3 / 4)
        var buffer = 0
        var bits = 0
        for (ch in clean) {
            val v = B64.indexOf(ch)
            require(v >= 0) { "not base64" }
            buffer = (buffer shl 6) or v
            bits += 6
            if (bits >= 8) {
                bits -= 8
                out.write((buffer shr bits) and 0xff)
            }
        }
        return out.toByteArray()
    }

    /** No I, O, 0 or 1: nothing a person can misread. */
    private const val ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    const val LINK_CODE_LENGTH = 16
    const val RECOVERY_CODE_LENGTH = 24

    fun randomCode(length: Int): String {
        val bytes = ByteArray(length).also(random::nextBytes)
        return bytes.joinToString("") { ALPHABET[it.toInt() and 31].toString() }
    }

    /** What the user typed, without spaces or dashes; null if it is not a code. */
    fun normalizeCode(input: String, length: Int): String? {
        val s = input.uppercase().filter { it != '-' && !it.isWhitespace() }
        return s.takeIf { it.length == length && it.all { ch -> ch in ALPHABET } }
    }

    fun formatCode(code: String): String = code.chunked(4).joinToString("-")

    // ------------------------------------------------------------ primitives

    internal fun hmac(key: ByteArray, data: ByteArray): ByteArray =
        Mac.getInstance("HmacSHA256").run { init(SecretKeySpec(key, "HmacSHA256")); doFinal(data) }

    /** HKDF-SHA256 for one 32-byte block, as WebCrypto's deriveBits(…, 256). */
    fun hkdf(secret: ByteArray, salt: ByteArray, info: String): ByteArray {
        val prk = hmac(salt, secret)
        return hmac(prk, info.toByteArray() + byteArrayOf(1))
    }

    /** PBKDF2-HMAC-SHA256 for one 32-byte block, as WebCrypto's deriveBits(PBKDF2, 256). */
    fun pbkdf2(password: ByteArray, salt: ByteArray, rounds: Int): ByteArray {
        // Written out as passwordKeys is, whose time on a slow TV is known: 600,000 rounds in a couple of seconds.
        val mac = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(password, "HmacSHA256")) }
        var block = mac.doFinal(salt + byteArrayOf(0, 0, 0, 1))
        val out = block.copyOf()
        repeat(rounds - 1) {
            block = mac.doFinal(block)
            for (i in out.indices) out[i] = (out[i].toInt() xor block[i].toInt()).toByte()
        }
        return out
    }

    class Sealed(val iv: String, val ct: String)

    internal fun aesSeal(key: ByteArray, plain: ByteArray, aad: String, iv: ByteArray = ByteArray(12).also(random::nextBytes)): Sealed {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
        c.updateAAD(aad.toByteArray())
        return Sealed(toBase64(iv), toBase64(c.doFinal(plain)))
    }

    /** Null unless this key sealed it with this `aad`, unaltered. WebCrypto puts the tag after the ciphertext, as Java does. */
    internal fun aesOpen(key: ByteArray, iv: String, ct: String, aad: String): ByteArray? = runCatching {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, fromBase64(iv)))
        c.updateAAD(aad.toByteArray())
        c.doFinal(fromBase64(ct))
    }.getOrNull()

    /** A short public name for a vault key, to tell whether two devices hold the same one. */
    fun keyIdOf(raw: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest("harbor-vault-kid|".toByteArray() + raw)
        return toBase64(digest.copyOf(12))
    }

    // ------------------------------------------------------------ vault documents

    /** The plain JSON text a profile's sealed document holds, or null unless this key sealed it for `context`. */
    fun openVault(raw: ByteArray, context: String, kid: String, iv: String, ct: String): String? {
        if (kid != keyIdOf(raw)) return null
        return aesOpen(raw, iv, ct, "harbor-vault-v2|$context")?.toString(Charsets.UTF_8)
    }

    /** The sealed sections that grow are gzipped before sealing (sealed-section.ts `pack`). */
    fun gunzip(bytes: ByteArray): String = GZIPInputStream(ByteArrayInputStream(bytes)).use { it.readBytes().toString(Charsets.UTF_8) }

    fun gzip(text: String): ByteArray = java.io.ByteArrayOutputStream().also { out ->
        java.util.zip.GZIPOutputStream(out).use { it.write(text.toByteArray(Charsets.UTF_8)) }
    }.toByteArray()

    /** vault-crypto.ts `sealVault`: `{ v: 2, kid, iv, ct }` over the JSON text, bound to `context`. */
    fun sealVault(raw: ByteArray, context: String, plainJson: String): Map<String, Any> {
        val sealed = aesSeal(raw, plainJson.toByteArray(Charsets.UTF_8), "harbor-vault-v2|$context")
        return mapOf("v" to 2, "kid" to keyIdOf(raw), "iv" to sealed.iv, "ct" to sealed.ct)
    }

    // ------------------------------------------------------------ recovery key

    /** The vault key, or null if the code is wrong or the wrap was altered. */
    fun unwrapWithRecovery(kid: String, salt: String, iv: String, ct: String, code: String, accountId: String): ByteArray? {
        val label = "harbor-vault-recovery|$accountId"
        // 120 random bits need no slow KDF: there is nothing to guess faster than the key itself.
        val key = hkdf(code.toByteArray(), fromBase64(salt), label)
        val raw = aesOpen(key, iv, ct, label) ?: return null
        return raw.takeIf { it.size == 32 && keyIdOf(it) == kid }
    }

    // ------------------------------------------------------------ password

    /** The vault key, or null if the password's key is not the one it was locked with. */
    fun unwrapWithPassword(kid: String, iv: String, ct: String, wrapKey: ByteArray, accountId: String): ByteArray? {
        val raw = aesOpen(wrapKey, iv, ct, "harbor-vault-password|$accountId") ?: return null
        return raw.takeIf { it.size == 32 && keyIdOf(it) == kid }
    }

    // ------------------------------------------------------------ a new account's key

    /** vault-crypto.ts `newVaultKey`. */
    fun newVaultKey(): ByteArray = ByteArray(32).also(random::nextBytes)

    /** vault-crypto.ts `wrapWithPassword`: the key locked with what the password unlocks it with. */
    fun wrapWithPassword(raw: ByteArray, wrapKey: ByteArray, accountId: String): Sealed =
        aesSeal(wrapKey, raw, "harbor-vault-password|$accountId")

    /** vault-crypto.ts `wrapWithRecovery`: the salt, and the key locked with the recovery code. */
    fun wrapWithRecovery(raw: ByteArray, code: String, accountId: String): Pair<String, Sealed> {
        val label = "harbor-vault-recovery|$accountId"
        val salt = ByteArray(16).also(random::nextBytes)
        return toBase64(salt) to aesSeal(hkdf(code.toByteArray(), salt, label), raw, label)
    }

    // ------------------------------------------------------------ linking a device

    class LinkRequest(val id: String, val pub: String, val name: String, val at: Long, val mac: String)
    class PendingLink(val code: String, val request: LinkRequest, val privateKey: PrivateKey)

    private fun linkMacKey(code: String, id: String) = hkdf(code.toByteArray(), id.toByteArray(), "harbor-vault-link-mac")

    private fun mac(key: ByteArray, parts: List<String>): ByteArray = hmac(key, parts.joinToString("|").toByteArray())

    internal fun newEcdh(): KeyPair = KeyPairGenerator.getInstance("EC").run { initialize(ECGenParameterSpec("secp256r1")); generateKeyPair() }

    private fun fixed32(n: BigInteger): ByteArray {
        val b = n.toByteArray()
        return when {
            b.size == 32 -> b
            b.size > 32 -> b.copyOfRange(b.size - 32, b.size)
            else -> ByteArray(32 - b.size) + b
        }
    }

    /** WebCrypto's "raw" P-256 public key: 0x04, X, Y. */
    internal fun exportPub(key: ECPublicKey): String = toBase64(byteArrayOf(4) + fixed32(key.w.affineX) + fixed32(key.w.affineY))

    private val p256 by lazy { (newEcdh().public as ECPublicKey).params }

    internal fun importPub(pub: String): java.security.PublicKey {
        val b = fromBase64(pub)
        require(b.size == 65 && b[0] == 4.toByte()) { "not a P-256 key" }
        val point = ECPoint(BigInteger(1, b.copyOfRange(1, 33)), BigInteger(1, b.copyOfRange(33, 65)))
        return KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(point, p256))
    }

    private fun transportKey(privateKey: PrivateKey, peerPub: String, code: String, id: String): ByteArray {
        val shared = KeyAgreement.getInstance("ECDH").run {
            init(privateKey)
            doPhase(importPub(peerPub), true)
            generateSecret()
        }
        // The code goes into the key too: even a broken MAC check could not hand over the key.
        return hkdf(shared, id.toByteArray() + code.toByteArray(), "harbor-vault-link-key")
    }

    /** This TV asks: a request to publish, the code to show, and the key to keep in memory. */
    fun createLinkRequest(name: String, now: Long = System.currentTimeMillis()): PendingLink {
        val code = randomCode(LINK_CODE_LENGTH)
        val id = randomCode(16)
        val pair = newEcdh()
        val pub = exportPub(pair.public as ECPublicKey)
        val tag = toBase64(mac(linkMacKey(code, id), listOf("req", id, pub, name, now.toString())))
        return PendingLink(code, LinkRequest(id, pub, name, now, tag), pair.private)
    }

    /** Whether the device showing `code` made this request, unaltered (vault-crypto.ts `linkRequestMatches`). */
    fun matches(request: LinkRequest, code: String): Boolean = runCatching {
        val said = mac(linkMacKey(code, request.id), listOf("req", request.id, request.pub, request.name, request.at.toString()))
        MessageDigest.isEqual(said, fromBase64(request.mac))
    }.getOrDefault(false)

    /** What a device that asked is answered with. */
    class LinkAnswer(val id: String, val pub: String, val iv: String, val ct: String, val mac: String, val at: Long)

    /**
     * The vault key for the device that asked, which only the one showing `code` can open
     * (vault-crypto.ts `answerLinkRequest`). Null when the code isn't that request's.
     */
    fun answer(request: LinkRequest, code: String, raw: ByteArray, now: Long): LinkAnswer? {
        if (!matches(request, code)) return null
        val mine = newEcdh()
        val pub = exportPub(mine.public as ECPublicKey)
        val key = runCatching { transportKey(mine.private, request.pub, code, request.id) }.getOrNull() ?: return null
        val sealed = aesSeal(key, raw, "harbor-vault-link|${request.id}|${request.pub}|$pub")
        val tag = mac(linkMacKey(code, request.id), listOf("res", request.id, request.pub, pub, sealed.iv, sealed.ct, now.toString()))
        return LinkAnswer(request.id, pub, sealed.iv, sealed.ct, toBase64(tag), now)
    }

    /** The vault key, or null if this response is not from a device the user typed the code on. */
    fun openLinkResponse(
        pending: PendingLink,
        responseId: String,
        responsePub: String,
        iv: String,
        ct: String,
        at: Long,
        tag: String,
    ): ByteArray? = runCatching {
        val req = pending.request
        if (responseId != req.id) return null
        val expected = mac(linkMacKey(pending.code, req.id), listOf("res", req.id, req.pub, responsePub, iv, ct, at.toString()))
        if (!MessageDigest.isEqual(expected, fromBase64(tag))) return null
        val key = transportKey(pending.privateKey, responsePub, pending.code, req.id)
        aesOpen(key, iv, ct, "harbor-vault-link|${req.id}|${req.pub}|$responsePub")?.takeIf { it.size == 32 }
    }.getOrNull()

    /** For tests: the same request with a key pair made elsewhere. */
    internal fun linkRequestWith(code: String, id: String, privateKey: PrivateKey, pub: String, name: String, at: Long): PendingLink =
        PendingLink(code, LinkRequest(id, pub, name, at, toBase64(mac(linkMacKey(code, id), listOf("req", id, pub, name, at.toString())))), privateKey)
}
