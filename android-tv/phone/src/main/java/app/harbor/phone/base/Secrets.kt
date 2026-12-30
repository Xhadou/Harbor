package app.harbor.phone.base

import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import app.harbor.tv.SecretStore
import java.security.KeyStore
import java.security.SecureRandom
import java.util.Base64
import java.util.WeakHashMap
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** What keeps the key the values are sealed with. Throws where it can't give one back. */
interface KeyKeeper {
    fun seal(key: ByteArray): ByteArray
    fun open(sealed: ByteArray): ByteArray
}

/** The phone's own Keystore: its key never leaves it, and is no use on another phone. */
class PhoneKeystore(private val alias: String = "harbor.secrets") : KeyKeeper {
    private val store by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }

    private fun held(): SecretKey? = store.getKey(alias, null) as? SecretKey

    private fun made(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
        init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build(),
        )
        generateKey()
    }

    override fun seal(key: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(Sealed.CIPHER)
        try { cipher.init(Cipher.ENCRYPT_MODE, held() ?: made()) } catch (_: java.security.GeneralSecurityException) {
            runCatching { store.deleteEntry(alias) }
            cipher.init(Cipher.ENCRYPT_MODE, made())
        }
        return cipher.iv + cipher.doFinal(key)
    }

    override fun open(sealed: ByteArray): ByteArray {
        // Right after the phone starts the Keystore may be busy for a moment; that isn't a lost key.
        var last: Exception? = null
        repeat(4) { turn ->
            try {
                val key = held() ?: throw LostKey()
                return Cipher.getInstance(Sealed.CIPHER).run { init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, sealed, 0, Sealed.IV)); doFinal(sealed, Sealed.IV, sealed.size - Sealed.IV) }
            } catch (e: LostKey) {
                throw e
            } catch (e: Exception) {
                last = e
                Thread.sleep(50L shl turn)
            }
        }
        throw LostKey(last)
    }
}

class LostKey(cause: Throwable? = null) : Exception("the key for the kept values is gone", cause)

/**
 * Preferences whose values are sealed on the disk, names in the clear. They are opened once and then read from memory.
 * Where the key is lost nothing of them can be read again: they are emptied, and Harbor asks for a sign-in.
 */
class Sealed(private val file: SharedPreferences, private val keeper: KeyKeeper) : SharedPreferences {
    private val key: SecretKeySpec
    private val values = HashMap<String, Any>()
    private val listeners = WeakHashMap<SharedPreferences.OnSharedPreferenceChangeListener, Unit>()

    init {
        val kept = file.getString(KEY, null)?.let { runCatching { keeper.open(decoded(it)) }.getOrNull()?.takeIf { k -> k.size == 32 } }
        if (kept == null) {
            val fresh = ByteArray(32).also(SecureRandom()::nextBytes)
            // A phone whose Keystore doesn't work at all still runs Harbor; it asks for the sign-in at every start.
            val shut = runCatching { encoded(keeper.seal(fresh)) }.getOrNull()
            file.edit().clear().apply { if (shut != null) putString(KEY, shut) }.commit()
            key = SecretKeySpec(fresh, "AES")
        } else {
            key = SecretKeySpec(kept, "AES")
            for ((name, sealed) in file.all) if (name != KEY && sealed is String) opened(name, sealed)?.let { values[name] = it }
        }
    }

    // The name goes into the seal: a value can't be put in another's place.
    private fun sealed(name: String, value: Any): String {
        val plain = when (value) {
            is String -> "s$value"
            is Boolean -> "b$value"
            is Int -> "i$value"
            is Long -> "l$value"
            is Float -> "f$value"
            is Set<*> -> "S" + value.joinToString("") { "${(it as String).length}:$it" }
            else -> error("no preference")
        }
        val iv = ByteArray(IV).also(random::nextBytes)
        return encoded(iv + Cipher.getInstance(CIPHER).run { init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(128, iv)); updateAAD(name.toByteArray()); doFinal(plain.toByteArray()) })
    }

    private fun opened(name: String, text: String): Any? = runCatching {
        val bytes = decoded(text)
        val plain = String(Cipher.getInstance(CIPHER).run { init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, IV)); updateAAD(name.toByteArray()); doFinal(bytes, IV, bytes.size - IV) })
        val rest = plain.substring(1)
        when (plain[0]) {
            's' -> rest
            'b' -> rest.toBooleanStrict()
            'i' -> rest.toInt()
            'l' -> rest.toLong()
            'f' -> rest.toFloat()
            'S' -> buildSet { var at = 0; while (at < rest.length) { val colon = rest.indexOf(':', at); val end = colon + 1 + rest.substring(at, colon).toInt(); add(rest.substring(colon + 1, end)); at = end } }
            else -> null
        }
    }.getOrNull()

    @Suppress("UNCHECKED_CAST")
    private fun <T> read(name: String?, or: T): T = synchronized(values) { values[name] as T? ?: or }

    override fun getAll(): MutableMap<String, *> = synchronized(values) { HashMap(values) }
    override fun getString(key: String?, defValue: String?): String? = read(key, defValue)
    override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? = read<Set<String>?>(key, defValues)?.toMutableSet()
    override fun getInt(key: String?, defValue: Int): Int = read(key, defValue)
    override fun getLong(key: String?, defValue: Long): Long = read(key, defValue)
    override fun getFloat(key: String?, defValue: Float): Float = read(key, defValue)
    override fun getBoolean(key: String?, defValue: Boolean): Boolean = read(key, defValue)
    override fun contains(key: String?): Boolean = synchronized(values) { key in values }
    override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener) { synchronized(values) { listeners[l] = Unit } }
    override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener) { synchronized(values) { listeners.remove(l) } }

    override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
        private val changes = LinkedHashMap<String, Any?>()
        private var empties = false
        private fun put(key: String?, value: Any?) = apply { changes[key.orEmpty()] = value }
        override fun putString(key: String?, value: String?) = put(key, value)
        override fun putStringSet(key: String?, values: MutableSet<String>?) = put(key, values?.toSet())
        override fun putInt(key: String?, value: Int) = put(key, value)
        override fun putLong(key: String?, value: Long) = put(key, value)
        override fun putFloat(key: String?, value: Float) = put(key, value)
        override fun putBoolean(key: String?, value: Boolean) = put(key, value)
        override fun remove(key: String?) = put(key, null)
        override fun clear() = apply { empties = true }
        override fun commit(): Boolean = keep { it.commit() }
        override fun apply() { keep { it.apply(); true } }

        private fun keep(write: (SharedPreferences.Editor) -> Boolean): Boolean {
            val told: List<Pair<SharedPreferences.OnSharedPreferenceChangeListener, String>>
            val done: Boolean
            synchronized(values) {
                val out = file.edit()
                val changed = LinkedHashSet<String>()
                if (empties) { values.keys.forEach { out.remove(it); changed += it }; values.clear() }
                for ((name, value) in changes) {
                    if (value == null) { if (values.remove(name) != null) changed += name; out.remove(name) }
                    else if (values.put(name, value) != value || empties) { out.putString(name, sealed(name, value)); changed += name }
                }
                done = write(out)
                told = listeners.keys.toList().flatMap { l -> changed.map { l to it } }
            }
            told.forEach { (l, name) -> l.onSharedPreferenceChanged(this@Sealed, name) }
            return done
        }
    }

    companion object {
        internal const val CIPHER = "AES/GCM/NoPadding"
        internal const val IV = 12
        private const val KEY = "#key"
        private val random = SecureRandom()
        private fun encoded(b: ByteArray) = Base64.getEncoder().encodeToString(b)
        private fun decoded(s: String): ByteArray = Base64.getDecoder().decode(s)
    }
}

/** The account, its keys and the choices made on this phone. */
object Secrets : SecretStore {
    @Volatile private var kept: Sealed? = null
    override fun preferences(app: Application): SharedPreferences =
        kept ?: synchronized(this) { kept ?: Sealed(app.getSharedPreferences("harbor", Context.MODE_PRIVATE), PhoneKeystore()).also { kept = it } }
}
