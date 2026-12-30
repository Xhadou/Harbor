package app.harbor.phone.base

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import app.harbor.core.base.tr
import app.harbor.tv.SharedPin
import app.harbor.tv.TvProfile
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.spec.MGF1ParameterSpec
import java.security.spec.X509EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource
import kotlin.coroutines.resume
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/** What a finger is to unlock. */
class FingerLock(val cipher: Cipher?)

/** Where the right of a finger to stand in for a PIN is kept: per profile, the moment its PIN was set. Never the PIN or its hash. */
interface FingerKeys {
    /** What is kept, readable without a finger. */
    val kept: Map<String, Long>
    fun keep(id: String, stamp: Long): Boolean
    /** Null where it is gone: another finger was enrolled, or the phone's own lock was taken off. */
    fun lock(id: String): FingerLock?
    /** The stamp, given only once a finger the phone knew when it was kept has opened `lock`. */
    fun open(id: String, lock: FingerLock): Long?
    fun drop(id: String)
    /** Everything, also what no list knows of any more. */
    fun clear()
}

/** The PINs as the door needs them. */
interface DoorPins {
    fun entry(id: String): SharedPin?
    fun waitMs(id: String): Long
    fun forgetTries(id: String)
}

/**
 * A fingerprint, or whatever strong lock like it the phone has, in place of a profile's PIN on the way into it, on this
 * phone, once the PIN itself was typed here. It opens nothing else: Settings, a child's profile and whatever else asks
 * for a PIN want it typed. A PIN that changes, a profile that goes and an account that signs out take it with them.
 */
class FingerDoor(private val keys: FingerKeys, private val pins: DoorPins, private val asked: SharedPreferences) {
    private var kept by mutableStateOf(keys.kept)

    /** When the PIN was set that opens `p`. None where a finger may not stand in for it: a child's is its parent's. */
    fun stamp(p: TvProfile): Long? = if (p.kid) null else pins.entry(p.syncId)?.takeIf { it.hash != null }?.t

    fun isOn(p: TvProfile): Boolean = kept[p.syncId].let { it != null && it == stamp(p) }

    /** `typed`: the stamp of the PIN that was typed here, taken as it was. Another device may have set a new one since. */
    suspend fun allow(p: TvProfile, typed: Long?): Boolean {
        if (typed == null || typed != stamp(p)) return false
        // The phone's chip takes its time to make a key.
        if (!withContext(Dispatchers.IO) { keys.keep(p.syncId, typed) }) return false
        if (typed != stamp(p)) { keys.drop(p.syncId); return false }
        kept = kept + (p.syncId to typed)
        return true
    }

    fun forbid(p: TvProfile) = drop(p.syncId)

    private fun drop(id: String) { keys.drop(id); kept = kept - id }

    /** Whether a finger opened it. Not while wrong tries make the PIN wait. `look` asks for the finger. */
    suspend fun opens(p: TvProfile, look: suspend (FingerLock) -> Boolean): Boolean {
        if (!isOn(p) || pins.waitMs(p.syncId) > 0) return false
        val lock = keys.lock(p.syncId)
        if (lock == null) { drop(p.syncId); return false }
        if (!look(lock)) return false
        val t = keys.open(p.syncId, lock)
        // The PIN changed meanwhile, or what was kept isn't this phone's any more.
        if (t == null || t != stamp(p)) { drop(p.syncId); return false }
        pins.forgetTries(p.syncId)
        return true
    }

    /**
     * Puts away what no longer stands for a PIN there is. `out`: the app is at its sign-in page, where nobody is signed in
     * whatever the account still says: on the way out it stands a few seconds longer, to tell the other devices.
     */
    fun settle(profiles: List<TvProfile>, signedIn: Boolean, out: Boolean) {
        if (!signedIn || out) {
            keys.clear(); kept = emptyMap()
            return asked.edit().remove(ASKED).apply()
        }
        // None yet: they have still to come.
        if (profiles.isEmpty()) return
        val stamps = profiles.associate { it.syncId to stamp(it) }
        for ((id, t) in kept) if (stamps[id] != t) drop(id)
        val known = askedOf(); val there = known intersect stamps.keys
        if (there != known) asked.edit().putString(ASKED, there.sorted().joinToString("|")).apply()
    }

    private fun askedOf(): Set<String> = asked.getString(ASKED, null).orEmpty().split('|').filter { it.isNotEmpty() }.toSet()

    /** Whether `p` was never asked about its finger. It is from now on. */
    fun asksFirst(p: TvProfile): Boolean {
        val known = askedOf()
        if (p.syncId in known) return false
        asked.edit().putString(ASKED, (known + p.syncId).sorted().joinToString("|")).apply()
        return true
    }

    companion object {
        private const val ASKED = "fingerAsked"

        /** One is enrolled that is good enough to guard a key. */
        fun ready(context: Context): Boolean = BiometricManager.from(context).canAuthenticate(BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS

        /** The system's own question; false when it was put away. The way round it is the PIN, on the page under it. */
        suspend fun look(activity: FragmentActivity, lock: FingerLock): Boolean = suspendCancellableCoroutine { on ->
            val prompt = BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) { if (on.isActive) on.resume(true) }
                override fun onAuthenticationError(code: Int, words: CharSequence) { if (on.isActive) on.resume(false) }
            })
            val info = BiometricPrompt.PromptInfo.Builder().setTitle(tr("Open the profile without typing its PIN.")).setNegativeButtonText(tr("common.cancel"))
                .setAllowedAuthenticators(BIOMETRIC_STRONG).setConfirmationRequired(false).build()
            on.invokeOnCancellation { prompt.cancelAuthentication() }
            val cipher = lock.cipher
            if (cipher == null) on.resume(false) else runCatching { prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher)) }.onFailure { if (on.isActive) on.resume(false) }
        }
    }
}

/**
 * In Android's keystore: the stamp is locked with a key's open half, and only its other half, which wants a finger each
 * time, gives it back. The key is gone by itself when another finger is enrolled. Which profiles have one, and the
 * locked stamps, stand in `notes`.
 */
class FingerKeystore(private val notes: SharedPreferences) : FingerKeys {
    private val store by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }
    private fun alias(id: String) = PREFIX + id

    override val kept: Map<String, Long>
        get() = notes.all.keys.filter { it.startsWith(PREFIX) }.mapNotNull { k -> notes.getString(k, null)?.substringBefore('|')?.toLongOrNull()?.let { k.removePrefix(PREFIX) to it } }.toMap()

    override fun keep(id: String, stamp: Long): Boolean {
        drop(id)
        return runCatching {
            val spec = KeyGenParameterSpec.Builder(alias(id), KeyProperties.PURPOSE_DECRYPT)
                .setDigests(KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_SHA1).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP).setKeySize(2048)
                .setUserAuthenticationRequired(true).setInvalidatedByBiometricEnrollment(true)
                .apply { if (android.os.Build.VERSION.SDK_INT >= 30) setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG) }
                .build()
            val pair = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, "AndroidKeyStore").apply { initialize(spec) }.generateKeyPair()
            // The open half is used outside the keystore, which would want a finger for it too.
            val open = KeyFactory.getInstance("RSA").generatePublic(X509EncodedKeySpec(pair.public.encoded))
            val locked = Cipher.getInstance(OAEP).apply { init(Cipher.ENCRYPT_MODE, open, PADDING) }.doFinal(stamp.toString().toByteArray())
            notes.edit().putString(alias(id), "$stamp|${Base64.encodeToString(locked, Base64.NO_WRAP)}").apply()
        }.onFailure { drop(id) }.isSuccess
    }

    override fun lock(id: String): FingerLock? = runCatching {
        val key = store.getKey(alias(id), null) as? PrivateKey ?: return null
        FingerLock(Cipher.getInstance(OAEP).apply { init(Cipher.DECRYPT_MODE, key, PADDING) })
    }.getOrNull()

    override fun open(id: String, lock: FingerLock): Long? = runCatching {
        val locked = Base64.decode(notes.getString(alias(id), null)!!.substringAfter('|'), Base64.NO_WRAP)
        String(lock.cipher!!.doFinal(locked)).toLongOrNull()
    }.getOrNull()

    override fun drop(id: String) {
        runCatching { store.deleteEntry(alias(id)) }
        notes.edit().remove(alias(id)).apply()
    }

    override fun clear() {
        val known = notes.all.keys.filter { it.startsWith(PREFIX) }
        val there = runCatching { store.aliases().toList().filter { it.startsWith(PREFIX) } }.getOrDefault(emptyList())
        for (k in (known + there).toSet()) drop(k.removePrefix(PREFIX))
    }

    private companion object {
        const val PREFIX = "finger."
        const val OAEP = "RSA/ECB/OAEPPadding"
        // The keystore's own second digest is SHA-1 on every Android this runs on.
        val PADDING = OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT)
    }
}
