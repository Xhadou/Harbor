package app.harbor.tv

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * The settings that belong to this device, kept here under the Mac's names and never sent: one
 * document for the profiles on the shared settings and one for each on its own, as the Mac keeps
 * them (settings/profile-store.ts). Fields this build doesn't know stay as they are.
 */
class DeviceSettings(private val prefs: SharedPreferences) {
    /** Bumped on every change, so what reads the settings redraws. */
    private var rev by mutableIntStateOf(0)

    /**
     * `owner`: a profile on settings of its own, null for the shared ones. One without a document
     * yet uses the shared one.
     */
    fun document(owner: String? = null): JsonObject {
        rev
        return owner?.let { stored(key(it)) } ?: stored(KEY) ?: JsonObject(emptyMap())
    }

    fun write(changes: Map<String, JsonElement?>, owner: String? = null) = put(owner, applied(document(owner), changes))

    /** A profile that leaves the shared settings goes on from them, or from those of `from`. */
    fun fork(owner: String, from: String? = null) = put(owner, document(from))

    fun forget(owner: String) {
        prefs.edit().remove(key(owner)).apply()
        rev++
    }

    private fun put(owner: String?, doc: JsonObject) {
        prefs.edit().putString(key(owner), doc.toString()).apply()
        rev++
    }

    private fun key(owner: String?) = if (owner == null) KEY else "$KEY.$owner"
    private fun stored(key: String): JsonObject? = prefs.getString(key, null)?.let { runCatching { Parser.parseToJsonElement(it) as? JsonObject }.getOrNull() }

    private companion object { const val KEY = "settings.thisDevice" }
}

/** Whose device settings `id` uses: its own, or null for the shared ones. */
internal fun deviceSettingsOwner(profiles: List<TvProfile>, id: String): String? =
    id.takeIf { profiles.firstOrNull { it.syncId == id }?.settingsLinked == false }

/**
 * One change made in Settings, put where the Mac keeps each of its fields. `tv`: this device's own
 * choices, which a change in Settings lets go of.
 */
class SettingsWriter internal constructor(
    private val vault: Vault,
    private val settings: () -> ProfileSettingsStore,
    private val device: DeviceSettings,
    private val tv: TvSettings? = null,
) {
    /**
     * Saves `changes` made in `id`'s Settings: this device's fields here, keys sealed in that
     * profile's own vault, and the rest in its settings document and in those of the profiles it
     * shares settings with, the streaming services in their own section. The other sections' fields
     * and an old build's are never touched here.
     * False when a part couldn't be saved for the profile that made it.
     */
    suspend fun write(changes: Map<String, JsonElement?>, id: String, among: List<TvProfile>): Boolean {
        val parts = changes.entries.groupBy({ SettingScope.of(it.key) }, { it.key to it.value }).mapValues { it.value.toMap() }
        parts[SettingScope.Device]?.let { device.write(it, deviceSettingsOwner(among, id)) }
        var ok = true
        for ((field, value) in parts[SettingScope.Sealed].orEmpty()) {
            val text = (value as? JsonPrimitive)?.contentOrNull
            ok = quietly { vault.writeSealedSetting(id, field, text) } && ok
        }
        val sharers = settingsSharers(among, id)
        (changes["streaming"] as? JsonObject)?.let { ticked ->
            val left = sharers.filterNot { to -> quietly { vault.writeServices(to, ticked) } }.filterNot { to -> quietly { vault.writeServices(to, ticked) } }
            ok = ok && id !in left
        }
        val plain = parts[SettingScope.Synced] ?: return ok
        sharers.forEach { to -> plain.keys.forEach { tv?.followProfile(to, it) } }
        val left = sharers.filterNot { settings().write(it, plain) }.filterNot { settings().write(it, plain) }
        return ok && id !in left
    }

    /**
     * After the roster says so: puts `id` on the shared settings or on its own; either way it starts
     * from the shared ones. False when they couldn't be written for it.
     */
    suspend fun link(id: String, on: Boolean, among: List<TvProfile>): Boolean {
        if (!on) device.fork(id)
        val from = among.firstOrNull { it.syncId != id && it.settingsLinked }?.syncId ?: return true
        val shared = settings().read(from) ?: return true
        return settings().write(id, shared)
    }

    /** `to`, on settings of its own by now, gets a copy of what `from` uses, and nothing of what it had. */
    suspend fun copy(from: String, to: String, among: List<TvProfile>): Boolean {
        device.fork(to, deviceSettingsOwner(among, from))
        // One without a document of its own uses the primary's.
        val theirs = settings().read(from) ?: among.firstOrNull { it.isPrimary }?.let { settings().read(it.syncId) } ?: return true
        val changes = HashMap<String, JsonElement?>()
        settings().read(to).orEmpty().keys.forEach { changes[it] = null }
        return settings().write(to, changes + theirs)
    }
}

/** `doc` with the streaming services the profile ticked, or the primary's until it has ticked its own; they lie beside the settings. */
internal fun Vault.withServices(syncId: String, primary: String?, doc: JsonObject): JsonObject =
    (services(syncId) ?: primary?.let(::services))?.let { JsonObject(doc + ("streaming" to it)) } ?: doc

/** Whether `write` went through; what stops it is not a failure of the write. */
internal suspend fun quietly(write: suspend () -> Boolean): Boolean = try {
    write()
} catch (e: kotlinx.coroutines.CancellationException) {
    throw e
} catch (e: Throwable) {
    android.util.Log.w("HarborTV", "not saved: ${(e as? HarborException)?.let { "${it.status} ${it.code}" } ?: e.javaClass.simpleName}")
    false
}
