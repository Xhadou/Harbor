package app.harbor.tv

import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/* What the vault tests stand on: preferences and the sync service, both in memory. */

/** Just enough SharedPreferences for the vault and TvSettings: strings, booleans, removal, all keys. */
internal class FakePrefs : SharedPreferences {
    val map = mutableMapOf<String, Any>()
    override fun getAll(): Map<String, *> = map.toMap()
    /** How often each was read. */
    val reads = java.util.concurrent.ConcurrentHashMap<String, Int>()
    override fun getString(key: String, defValue: String?): String? { reads.merge(key, 1, Int::plus); return map[key] as? String ?: defValue }
    override fun getStringSet(key: String, defValues: MutableSet<String>?) = defValues
    override fun getInt(key: String, defValue: Int) = defValue
    override fun getLong(key: String, defValue: Long) = map[key] as? Long ?: defValue
    override fun getFloat(key: String, defValue: Float) = map[key] as? Float ?: defValue
    override fun getBoolean(key: String, defValue: Boolean) = map[key] as? Boolean ?: defValue
    override fun contains(key: String) = key in map
    override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
    override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) {}
    override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
        val puts = mutableMapOf<String, Any?>()
        override fun putString(key: String, value: String?) = apply { puts[key] = value }
        override fun putStringSet(key: String, values: MutableSet<String>?) = this
        override fun putInt(key: String, value: Int) = this
        override fun putLong(key: String, value: Long) = apply { puts[key] = value }
        override fun putFloat(key: String, value: Float) = apply { puts[key] = value }
        override fun putBoolean(key: String, value: Boolean) = apply { puts[key] = value }
        override fun remove(key: String) = apply { puts[key] = null }
        override fun clear() = this
        override fun commit(): Boolean { apply(); return true }
        override fun apply() { puts.forEach { (k, v) -> if (v == null) map.remove(k) else map[k] = v } }
    }
}

/** The service in memory: one revision per document, a write on a stale one refused with the current. */
internal class FakeService : SyncDocs {
    val docs = mutableMapOf<String, Pair<Long, JsonElement>>()
    val writes = mutableListOf<String>()
    fun doc(key: String) = docs[key]?.let { (rev, v) -> buildJsonObject { put("key", key); put("rev", rev); put("value", v) } }
    override suspend fun state(): JsonArray = JsonArray(docs.keys.mapNotNull(::doc))
    override suspend fun push(key: String, baseRev: Long, value: JsonElement?): JsonObject? {
        val rev = docs[key]?.first ?: 0L
        if (rev != baseRev) return doc(key) ?: buildJsonObject { put("key", key); put("rev", 0); put("value", JsonNull) }
        writes += key
        if (value == null) docs.remove(key) else docs[key] = rev + 1 to value
        return null
    }
}
