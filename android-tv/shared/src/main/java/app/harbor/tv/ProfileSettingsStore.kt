package app.harbor.tv

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * A profile's synced settings: the Mac's `settings` document, read and written with the Mac's field
 * names, so a change on either reaches the other.
 */
interface ProfileSettingsStore {
    fun read(syncId: String): JsonObject?
    /** Applies [changes] (null removes a field) and saves; false if it couldn't be saved. */
    suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean
    /** [changes] were chosen for all of [ids] just now, before the first of them is written. */
    fun chosen(ids: List<String>, changes: Map<String, JsonElement?>) {}
    /** Saves what was [chosen], less the fields that were chosen again since. */
    suspend fun writeChosen(syncId: String, changes: Map<String, JsonElement?>): Boolean = write(syncId, changes)
}

/** Reads what the vault holds and writes nothing: until the TV writes the document itself. */
internal class ReadOnlyProfileSettings(private val vault: Vault) : ProfileSettingsStore {
    override fun read(syncId: String): JsonObject? = vault.settings(syncId)
    override suspend fun write(syncId: String, changes: Map<String, JsonElement?>): Boolean = false
}
